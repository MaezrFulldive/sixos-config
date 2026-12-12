/* sixos-corner -- the top-left corner of a touchscreen, as a modifier key.
 *
 * The corner is an invisible layer-shell surface on the overlay layer.  It
 * binds wl_touch, so the compositor hands it the touch and the window below
 * never sees it; that is the whole reason it exists as a surface rather than
 * as another lisgd gesture.
 *
 *   tap it                      run a command (Hexecute, by default)
 *   hold it                     Super is held down for as long as you do,
 *                               so mango's own mousebind=SUPER,btn_left,
 *                               moveresize,curmove drags the window a
 *                               second finger is on
 *   hold it, drag two fingers   resize that window
 *   hold it, tap two fingers    copy the selection
 *   hold it, tap three fingers  paste
 *
 * With -p it also watches the touchpad, where holding the top-left corner
 * runs the same command a tap on the screen's corner does.  It has to be a
 * hold: a tap there is a tap anywhere else as far as libinput is concerned,
 * and would click wherever the pointer happens to be.
 *
 * Super is held through a virtual keyboard, the way an on-screen keyboard
 * holds Shift.  mango ORs the seat keyboard's modifiers into the ones it
 * matches mouse bindings against, except while the pointer is over a layer
 * surface -- the other finger is over a window, so it counts.  It also takes
 * a patch, in ./packages.nix: while Super is held mango drives the pointer
 * from touches even on windows that would otherwise take the touch
 * themselves, or the second finger goes to the program on anything Qt or
 * GTK and the window never moves.
 *
 * The other fingers cannot be counted through the surface (it only gets the
 * touches that land on it), so they are read from the touchscreen's event
 * device directly.  That needs read access to it: the _input group.
 *
 * Copying and pasting are shell commands, not keystrokes.  Partly because
 * Ctrl+C means different things in a terminal and everywhere else, and
 * partly because mango dies when a key with a modifier on it arrives from a
 * virtual keyboard and matches one of its bindings -- holding a modifier is
 * fine, pressing a plain key is fine, the two together are not.  The default
 * copy takes the primary selection, which is what every toolkit puts the
 * selected text in anyway, so there is nothing to press.
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <linux/input.h>
#include <poll.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/timerfd.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>

#include "virtual-keyboard-unstable-v1-client-protocol.h"
#include "wlr-layer-shell-unstable-v1-client-protocol.h"

/* the Super bit of a stock keymap, as an on-screen keyboard uses it */
#define MOD_SUPER 64

#define MAX_SLOTS 16

static struct wl_display *display;
static struct wl_compositor *compositor;
static struct wl_shm *shm;
static struct wl_seat *seat;
static struct wl_touch *touch;
static struct zwlr_layer_shell_v1 *layer_shell;
static struct zwp_virtual_keyboard_manager_v1 *vkbd_mgr;
static struct zwp_virtual_keyboard_v1 *vkbd;
static struct wl_surface *surface;
static struct zwlr_layer_surface_v1 *layer_surface;

/* settings */
static int corner_size = 44;  /* logical pixels, square, at the top left */
static int hold_ms = 180;     /* held this long before Super goes down */
static int tap_ms = 400;      /* fingers down and up again within this */
static const char *command = "sixos-gesture hexecute";
static const char *copy_command = "wl-paste --primary --no-newline | wl-copy";
static const char *paste_command = "wl-paste --no-newline | wtype -";
static const char *resize_command = "sixos-gesture resize";
static const char *pad_path;   /* the touchpad, watched only for its corner */
static int pad_hold_ms = 260;  /* longer than libinput's tap, so none is sent */
static int pad_corner_mm = 12; /* the corner, in millimetres of touchpad */
static const char *device_path;
static bool visible;          /* -v tints the corner, to find it */

/* the screen, in logical pixels, learnt from a throwaway layer surface */
static uint32_t screen_w, screen_h;
static bool probe_done;

/* touchscreen state */
struct slot {
	int32_t id; /* -1 when the slot holds no finger */
	int32_t x, y;
	int32_t ix, iy; /* where it first landed, to tell a drag from a tap */
	bool placed;    /* a position has been seen, so `corner` means something */
	bool corner;
};
static struct slot slots[MAX_SLOTS];
static int cur_slot;
static struct input_absinfo abs_x, abs_y;

static struct slot pad_slots[MAX_SLOTS];
static int pad_cur_slot;
static struct input_absinfo pad_abs_x, pad_abs_y;
static bool pad_corner_down, pad_fired;
static int pad_timer_fd = -1;

/* gesture state */
static bool corner_down;
static uint64_t corner_down_at;
static bool super_held;
static int others_peak;
static uint64_t others_first_at;
static bool resizing;
static int timer_fd = -1;
static bool running = true;

static uint64_t
now_ms(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (uint64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static void
die(const char *msg)
{
	fprintf(stderr, "sixos-corner: %s\n", msg);
	exit(1);
}

/* ------------------------------------------------------------------ keys */

static void
vk_key(uint32_t key, bool pressed)
{
	zwp_virtual_keyboard_v1_key(vkbd, (uint32_t)now_ms(), key,
	                            pressed ? WL_KEYBOARD_KEY_STATE_PRESSED
	                                    : WL_KEYBOARD_KEY_STATE_RELEASED);
}

static void
vk_mods(uint32_t mods)
{
	zwp_virtual_keyboard_v1_modifiers(vkbd, mods, 0, 0, 0);
}

static void
set_super(bool on)
{
	if (on == super_held)
		return;
	super_held = on;
	if (on) {
		vk_key(KEY_LEFTMETA, true);
		vk_mods(MOD_SUPER);
	} else {
		vk_mods(0);
		vk_key(KEY_LEFTMETA, false);
	}
	wl_display_flush(display);
}

static void
run(const char *cmd)
{
	if (!cmd || !*cmd)
		return;
	pid_t p = fork();
	if (p == 0) {
		setsid();
		execl("/bin/sh", "sh", "-c", cmd, (char *)NULL);
		_exit(127);
	}
}

/* --------------------------------------------------------------- keymap */

static void
upload_keymap(void)
{
	struct xkb_context *ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
	if (!ctx)
		die("no xkb context");
	struct xkb_keymap *km =
	    xkb_keymap_new_from_names(ctx, NULL, XKB_KEYMAP_COMPILE_NO_FLAGS);
	if (!km)
		die("no xkb keymap");
	char *str = xkb_keymap_get_as_string(km, XKB_KEYMAP_FORMAT_TEXT_V1);
	if (!str)
		die("cannot write the keymap out");
	size_t len = strlen(str) + 1;

	int fd = memfd_create("sixos-corner-keymap", MFD_CLOEXEC);
	if (fd < 0 || ftruncate(fd, len) < 0)
		die("no keymap fd");
	void *p = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (p == MAP_FAILED)
		die("cannot map the keymap");
	memcpy(p, str, len);
	munmap(p, len);

	zwp_virtual_keyboard_v1_keymap(vkbd, WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1,
	                               fd, len);
	close(fd);
	free(str);
	xkb_keymap_unref(km);
	xkb_context_unref(ctx);
}

/* -------------------------------------------------------------- surface */

static void
probe_configure(void *data, struct zwlr_layer_surface_v1 *s, uint32_t serial,
                uint32_t w, uint32_t h)
{
	screen_w = w;
	screen_h = h;
	probe_done = true;
	zwlr_layer_surface_v1_ack_configure(s, serial);
}

static void
probe_closed(void *data, struct zwlr_layer_surface_v1 *s)
{
}

static const struct zwlr_layer_surface_v1_listener probe_listener = {
	.configure = probe_configure,
	.closed = probe_closed,
};

/* The screen's size in logical pixels, so a touch position can be told to be
 * in the corner or not.  Anchored to all four edges, never given a buffer,
 * thrown away once it has been configured. */
static void
measure_screen(void)
{
	struct wl_surface *s = wl_compositor_create_surface(compositor);
	struct zwlr_layer_surface_v1 *ls = zwlr_layer_shell_v1_get_layer_surface(
	    layer_shell, s, NULL, ZWLR_LAYER_SHELL_V1_LAYER_BACKGROUND,
	    "sixos-corner-probe");
	zwlr_layer_surface_v1_set_anchor(ls,
	                                 ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP |
	                                     ZWLR_LAYER_SURFACE_V1_ANCHOR_BOTTOM |
	                                     ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT |
	                                     ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT);
	zwlr_layer_surface_v1_add_listener(ls, &probe_listener, NULL);
	wl_surface_commit(s);
	wl_display_roundtrip(display);
	zwlr_layer_surface_v1_destroy(ls);
	wl_surface_destroy(s);
	wl_display_roundtrip(display);
	if (!probe_done || !screen_w || !screen_h)
		die("the compositor never said how big the screen is");
}

static void
corner_configure(void *data, struct zwlr_layer_surface_v1 *s, uint32_t serial,
                 uint32_t w, uint32_t h)
{
	zwlr_layer_surface_v1_ack_configure(s, serial);
}

static void
corner_closed(void *data, struct zwlr_layer_surface_v1 *s)
{
	running = false;
}

static const struct zwlr_layer_surface_v1_listener corner_listener = {
	.configure = corner_configure,
	.closed = corner_closed,
};

/* A square of fully transparent pixels: it has to have a buffer to be shown
 * at all, and its size is what decides how much of the screen takes the
 * touch. */
static void
attach_buffer(void)
{
	int stride = corner_size * 4;
	int size = stride * corner_size;
	int fd = memfd_create("sixos-corner-buf", MFD_CLOEXEC);
	if (fd < 0 || ftruncate(fd, size) < 0)
		die("no buffer fd");
	void *p = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (p == MAP_FAILED)
		die("cannot map the buffer");
	if (visible) {
		uint32_t *px = p;
		for (int i = 0; i < corner_size * corner_size; i++)
			px[i] = 0x40404040u; /* premultiplied, so a quarter-white */
	} else {
		memset(p, 0, size);
	}
	struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, size);
	struct wl_buffer *buf =
	    wl_shm_pool_create_buffer(pool, 0, corner_size, corner_size, stride,
	                              WL_SHM_FORMAT_ARGB8888);
	wl_shm_pool_destroy(pool);
	close(fd);
	wl_surface_attach(surface, buf, 0, 0);
	wl_surface_damage_buffer(surface, 0, 0, corner_size, corner_size);
	wl_surface_commit(surface);
}

/* ---------------------------------------------------------------- touch */

/* Nothing is done with these; wl_touch only has to exist, so that the
 * compositor counts the surface as one that takes touch and stops sending
 * the corner's touches to the window underneath. */
static void t_down(void *d, struct wl_touch *t, uint32_t serial, uint32_t time,
                   struct wl_surface *s, int32_t id, wl_fixed_t x, wl_fixed_t y)
{
}
static void t_up(void *d, struct wl_touch *t, uint32_t serial, uint32_t time,
                 int32_t id)
{
}
static void t_motion(void *d, struct wl_touch *t, uint32_t time, int32_t id,
                     wl_fixed_t x, wl_fixed_t y)
{
}
static void t_frame(void *d, struct wl_touch *t) {}
static void t_cancel(void *d, struct wl_touch *t) {}
static void t_shape(void *d, struct wl_touch *t, int32_t id, wl_fixed_t major,
                    wl_fixed_t minor)
{
}
static void t_orientation(void *d, struct wl_touch *t, int32_t id,
                          wl_fixed_t orientation)
{
}

static const struct wl_touch_listener touch_listener = {
	.down = t_down,         .up = t_up,
	.motion = t_motion,     .frame = t_frame,
	.cancel = t_cancel,     .shape = t_shape,
	.orientation = t_orientation,
};

static void
seat_caps(void *data, struct wl_seat *s, uint32_t caps)
{
	if ((caps & WL_SEAT_CAPABILITY_TOUCH) && !touch) {
		touch = wl_seat_get_touch(s);
		wl_touch_add_listener(touch, &touch_listener, NULL);
	}
}

static void
seat_name(void *data, struct wl_seat *s, const char *name)
{
}

static const struct wl_seat_listener seat_listener = {
	.capabilities = seat_caps,
	.name = seat_name,
};

/* ------------------------------------------------------------- registry */

static void
reg_global(void *data, struct wl_registry *reg, uint32_t name,
           const char *iface, uint32_t version)
{
	if (!strcmp(iface, wl_compositor_interface.name))
		compositor = wl_registry_bind(reg, name, &wl_compositor_interface, 4);
	else if (!strcmp(iface, wl_shm_interface.name))
		shm = wl_registry_bind(reg, name, &wl_shm_interface, 1);
	else if (!strcmp(iface, wl_seat_interface.name)) {
		seat = wl_registry_bind(reg, name, &wl_seat_interface, 5);
		wl_seat_add_listener(seat, &seat_listener, NULL);
	} else if (!strcmp(iface, zwlr_layer_shell_v1_interface.name))
		layer_shell =
		    wl_registry_bind(reg, name, &zwlr_layer_shell_v1_interface, 1);
	else if (!strcmp(iface, zwp_virtual_keyboard_manager_v1_interface.name))
		vkbd_mgr = wl_registry_bind(
		    reg, name, &zwp_virtual_keyboard_manager_v1_interface, 1);
}

static void
reg_remove(void *data, struct wl_registry *reg, uint32_t name)
{
}

static const struct wl_registry_listener registry_listener = {
	.global = reg_global,
	.global_remove = reg_remove,
};

/* ---------------------------------------------------------------- evdev */

static bool
in_corner(int32_t x, int32_t y)
{
	if (abs_x.maximum <= abs_x.minimum || abs_y.maximum <= abs_y.minimum)
		return false;
	double fx = (double)(x - abs_x.minimum) / (abs_x.maximum - abs_x.minimum);
	double fy = (double)(y - abs_y.minimum) / (abs_y.maximum - abs_y.minimum);
	return fx * screen_w < corner_size && fy * screen_h < corner_size;
}

static void
arm(int fd, int ms)
{
	struct itimerspec its;
	memset(&its, 0, sizeof(its));
	its.it_value.tv_sec = ms / 1000;
	its.it_value.tv_nsec = (long)(ms % 1000) * 1000000L;
	timerfd_settime(fd, 0, &its, NULL);
}

static void
disarm(int fd)
{
	struct itimerspec its;
	memset(&its, 0, sizeof(its));
	timerfd_settime(fd, 0, &its, NULL);
}

/* the top-left corner of the touchpad, in its own units */
static bool
pad_in_corner(int32_t x, int32_t y)
{
	int32_t dx, dy;
	if (pad_abs_x.resolution > 0)
		dx = pad_abs_x.minimum + pad_corner_mm * pad_abs_x.resolution;
	else
		dx = pad_abs_x.minimum + (pad_abs_x.maximum - pad_abs_x.minimum) / 5;
	if (pad_abs_y.resolution > 0)
		dy = pad_abs_y.minimum + pad_corner_mm * pad_abs_y.resolution;
	else
		dy = pad_abs_y.minimum + (pad_abs_y.maximum - pad_abs_y.minimum) / 4;
	return x <= dx && y <= dy;
}

/* One finger, resting still in the corner.  Any second finger and it is an
 * ordinary touch -- a four-finger swipe may well begin there -- and a finger
 * that wanders out of the corner, or just wanders, is going somewhere else.
 * Being this strict is what keeps a hand resting on the pad quiet. */
static void
pad_settle(void)
{
	bool holding = false;
	int active = 0;
	int32_t slack_x = pad_abs_x.resolution > 0 ? 3 * pad_abs_x.resolution : 60;
	int32_t slack_y = pad_abs_y.resolution > 0 ? 3 * pad_abs_y.resolution : 60;

	for (int i = 0; i < MAX_SLOTS; i++) {
		if (pad_slots[i].id < 0)
			continue;
		active++;
		if (!pad_slots[i].placed) {
			pad_slots[i].ix = pad_slots[i].x;
			pad_slots[i].iy = pad_slots[i].y;
			pad_slots[i].placed = true;
		}
		if (pad_in_corner(pad_slots[i].x, pad_slots[i].y) &&
		    abs(pad_slots[i].x - pad_slots[i].ix) <= slack_x &&
		    abs(pad_slots[i].y - pad_slots[i].iy) <= slack_y)
			holding = true;
	}

	if (holding && active == 1 && !pad_corner_down) {
		pad_corner_down = true;
		pad_fired = false;
		arm(pad_timer_fd, pad_hold_ms);
	} else if ((!holding || active != 1) && pad_corner_down) {
		pad_corner_down = false;
		disarm(pad_timer_fd);
	}
}

/* Called once per SYN_REPORT, with the fingers as they now are. */
static void
settle(void)
{
	bool corner_now = false;
	bool others_moved = false;
	int others = 0;
	uint64_t now = now_ms();

	for (int i = 0; i < MAX_SLOTS; i++) {
		if (slots[i].id < 0)
			continue;
		if (!slots[i].placed) {
			slots[i].corner = in_corner(slots[i].x, slots[i].y);
			slots[i].ix = slots[i].x;
			slots[i].iy = slots[i].y;
			slots[i].placed = true;
		}
		if (slots[i].corner) {
			corner_now = true;
			continue;
		}
		others++;
		/* a drag, not a tap, once it has gone about a thirtieth of the
		 * screen -- which a tap never does */
		if (abs(slots[i].x - slots[i].ix) > (abs_x.maximum - abs_x.minimum) / 32 ||
		    abs(slots[i].y - slots[i].iy) > (abs_y.maximum - abs_y.minimum) / 32)
			others_moved = true;
	}

	if (corner_now && !corner_down) {
		corner_down = true;
		corner_down_at = now;
		others_peak = 0;
		others_first_at = 0;
		arm(timer_fd, hold_ms);
	} else if (!corner_now && corner_down) {
		disarm(timer_fd);
		bool tapped = !super_held && others_peak == 0 &&
		              now - corner_down_at < (uint64_t)hold_ms;
		set_super(false);
		corner_down = false;
		others_peak = 0;
		others_first_at = 0;
		resizing = false;
		if (tapped)
			run(command);
		return;
	}

	if (!corner_down)
		return;

	if (others > 0) {
		if (others_first_at == 0)
			others_first_at = now;
		if (others > others_peak)
			others_peak = others;
		/* Two fingers that have moved: a resize.  One finger is already
		 * dragging the window, through mango's own SUPER+btn_left, so only
		 * the second one needs saying.  Waiting for them to move rather
		 * than for a timeout is what keeps a two-finger tap a copy. */
		if (others == 2 && others_peak == 2 && others_moved && !resizing) {
			resizing = true;
			run(resize_command);
		}
	} else if (others_first_at != 0) {
		/* every other finger is up again: a tap if it was brief and still,
		 * and otherwise a drag, which has been dealt with already */
		if (!resizing && now - others_first_at <= (uint64_t)tap_ms) {
			if (others_peak == 2)
				run(copy_command);
			else if (others_peak == 3)
				run(paste_command);
		}
		others_first_at = 0;
		others_peak = 0;
		resizing = false;
	}
}

static void
read_dev(int fd, struct slot *sl, int *cur, void (*settled)(void))
{
	struct input_event ev[64];
	ssize_t n = read(fd, ev, sizeof(ev));
	if (n < (ssize_t)sizeof(ev[0]))
		return;
	for (size_t i = 0; i < n / sizeof(ev[0]); i++) {
		switch (ev[i].type) {
		case EV_ABS:
			switch (ev[i].code) {
			case ABS_MT_SLOT:
				*cur = ev[i].value;
				if (*cur < 0 || *cur >= MAX_SLOTS)
					*cur = 0;
				break;
			case ABS_MT_TRACKING_ID:
				sl[*cur].id = ev[i].value;
				if (ev[i].value < 0) {
					sl[*cur].placed = false;
					sl[*cur].corner = false;
				}
				break;
			case ABS_MT_POSITION_X:
				sl[*cur].x = ev[i].value;
				break;
			case ABS_MT_POSITION_Y:
				sl[*cur].y = ev[i].value;
				break;
			}
			break;
		case EV_SYN:
			if (ev[i].code == SYN_REPORT)
				settled();
			break;
		}
	}
}

/* ----------------------------------------------------------------- main */

static void
on_signal(int sig)
{
	running = false;
}

static void
usage(void)
{
	fprintf(stderr,
	        "usage: sixos-corner -d /dev/input/eventN [-s size] "
	        "[-H hold-ms] [-t tap-ms] [-c command] [-C copy] [-P paste] "
	        "[-R resize] [-v]\n"
	        "       [-p /dev/input/eventN] [-D pad-hold-ms] [-m pad-corner-mm]"
	        "\n");
	exit(2);
}

int
main(int argc, char **argv)
{
	for (int i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "-d") && i + 1 < argc)
			device_path = argv[++i];
		else if (!strcmp(argv[i], "-s") && i + 1 < argc)
			corner_size = atoi(argv[++i]);
		else if (!strcmp(argv[i], "-H") && i + 1 < argc)
			hold_ms = atoi(argv[++i]);
		else if (!strcmp(argv[i], "-t") && i + 1 < argc)
			tap_ms = atoi(argv[++i]);
		else if (!strcmp(argv[i], "-c") && i + 1 < argc)
			command = argv[++i];
		else if (!strcmp(argv[i], "-p") && i + 1 < argc)
			pad_path = argv[++i];
		else if (!strcmp(argv[i], "-D") && i + 1 < argc)
			pad_hold_ms = atoi(argv[++i]);
		else if (!strcmp(argv[i], "-m") && i + 1 < argc)
			pad_corner_mm = atoi(argv[++i]);
		else if (!strcmp(argv[i], "-R") && i + 1 < argc)
			resize_command = argv[++i];
		else if (!strcmp(argv[i], "-C") && i + 1 < argc)
			copy_command = argv[++i];
		else if (!strcmp(argv[i], "-P") && i + 1 < argc)
			paste_command = argv[++i];
		else if (!strcmp(argv[i], "-v"))
			visible = true;
		else
			usage();
	}
	if (!device_path || corner_size < 1)
		usage();

	for (int i = 0; i < MAX_SLOTS; i++)
		slots[i].id = pad_slots[i].id = -1;

	int dev = open(device_path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
	if (dev < 0)
		die("cannot read the touchscreen (is the user in the _input group?)");
	if (ioctl(dev, EVIOCGABS(ABS_MT_POSITION_X), &abs_x) < 0 ||
	    ioctl(dev, EVIOCGABS(ABS_MT_POSITION_Y), &abs_y) < 0)
		die("the device does not report multitouch positions");

	display = wl_display_connect(NULL);
	if (!display)
		die("no Wayland display");
	struct wl_registry *reg = wl_display_get_registry(display);
	wl_registry_add_listener(reg, &registry_listener, NULL);
	wl_display_roundtrip(display);
	wl_display_roundtrip(display); /* again, for the seat's capabilities */

	if (!compositor || !shm || !layer_shell || !seat)
		die("the compositor is missing wl_shm or the layer shell");
	if (!vkbd_mgr)
		die("the compositor has no virtual keyboard");
	if (!touch)
		die("the seat has no touch device");

	vkbd = zwp_virtual_keyboard_manager_v1_create_virtual_keyboard(vkbd_mgr,
	                                                               seat);
	upload_keymap();

	measure_screen();

	surface = wl_compositor_create_surface(compositor);
	layer_surface = zwlr_layer_shell_v1_get_layer_surface(
	    layer_shell, surface, NULL, ZWLR_LAYER_SHELL_V1_LAYER_OVERLAY,
	    "sixos-corner");
	zwlr_layer_surface_v1_set_size(layer_surface, corner_size, corner_size);
	zwlr_layer_surface_v1_set_anchor(layer_surface,
	                                 ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP |
	                                     ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT);
	zwlr_layer_surface_v1_set_exclusive_zone(layer_surface, -1);
	zwlr_layer_surface_v1_set_keyboard_interactivity(layer_surface, 0);
	zwlr_layer_surface_v1_add_listener(layer_surface, &corner_listener, NULL);
	wl_surface_commit(surface);
	wl_display_roundtrip(display);
	attach_buffer();
	wl_display_roundtrip(display);

	timer_fd = timerfd_create(CLOCK_MONOTONIC, TFD_CLOEXEC | TFD_NONBLOCK);
	pad_timer_fd = timerfd_create(CLOCK_MONOTONIC, TFD_CLOEXEC | TFD_NONBLOCK);
	if (timer_fd < 0 || pad_timer_fd < 0)
		die("no timer");

	/* The touchpad is optional: without it the corner of the screen still
	 * works, and a touchpad that cannot be read is not worth stopping for. */
	int pad = -1;
	if (pad_path) {
		pad = open(pad_path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
		if (pad >= 0 &&
		    (ioctl(pad, EVIOCGABS(ABS_MT_POSITION_X), &pad_abs_x) < 0 ||
		     ioctl(pad, EVIOCGABS(ABS_MT_POSITION_Y), &pad_abs_y) < 0)) {
			close(pad);
			pad = -1;
		}
		if (pad < 0)
			fprintf(stderr, "sixos-corner: cannot read %s, ignoring it\n",
			        pad_path);
	}

	signal(SIGINT, on_signal);
	signal(SIGTERM, on_signal);
	signal(SIGCHLD, SIG_IGN); /* no zombies from the tap command */

	struct pollfd fds[5] = {
		{ .fd = wl_display_get_fd(display), .events = POLLIN },
		{ .fd = dev, .events = POLLIN },
		{ .fd = timer_fd, .events = POLLIN },
		{ .fd = pad, .events = POLLIN },
		{ .fd = pad_timer_fd, .events = POLLIN },
	};

	while (running) {
		wl_display_flush(display);
		if (poll(fds, 5, -1) < 0) {
			if (errno == EINTR)
				continue;
			break;
		}
		if (fds[0].revents & POLLIN) {
			if (wl_display_dispatch(display) < 0)
				break;
		}
		if (fds[1].revents & POLLIN)
			read_dev(dev, slots, &cur_slot, settle);
		if (fds[2].revents & POLLIN) {
			uint64_t ticks;
			if (read(timer_fd, &ticks, sizeof(ticks)) == sizeof(ticks) &&
			    corner_down)
				set_super(true);
		}
		if (fds[3].revents & POLLIN)
			read_dev(pad, pad_slots, &pad_cur_slot, pad_settle);
		if (fds[4].revents & POLLIN) {
			uint64_t ticks;
			if (read(pad_timer_fd, &ticks, sizeof(ticks)) == sizeof(ticks) &&
			    pad_corner_down && !pad_fired) {
				pad_fired = true;
				run(command);
			}
		}
	}

	/* never leave Super stuck down */
	set_super(false);
	wl_display_flush(display);
	wl_display_roundtrip(display);
	return 0;
}
