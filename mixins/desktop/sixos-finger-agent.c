/* Lets KeePassXC ask for your finger.
 *
 * KeePassXC asks polkit whether you may unlock the database again, and polkit
 * asks an agent to check that it's you. The usual agents register for a
 * logind session, which we don't have. This one registers for one process:
 * its parent, which sixos-secrets turns into KeePassXC (./session.nix).
 *
 * It never sees a password. polkit's setuid helper does the check, following
 * /etc/pam.d/polkit-1 (../fingerprint.nix); this only shows what it says.
 */
#define POLKIT_AGENT_I_KNOW_API_IS_SUBJECT_TO_CHANGE
#include <polkitagent/polkitagent.h>
#include <libnotify/notify.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/prctl.h>
#include <unistd.h>

typedef struct { PolkitAgentListener parent; } FingerAgent;
typedef struct { PolkitAgentListenerClass parent_class; } FingerAgentClass;
G_DEFINE_TYPE(FingerAgent, finger_agent, POLKIT_AGENT_TYPE_LISTENER)

/* one question from polkit */
typedef struct {
	PolkitAgentSession *session;
	NotifyNotification *note;
	GCancellable *cancellable;
	gulong cancel_id;
} Check;

static void say(Check *c, const char *text)
{
	notify_notification_update(c->note, "KeePassXC", text, "keepassxc");
	notify_notification_show(c->note, NULL);
}

static void on_text(PolkitAgentSession *s, const char *text, gpointer task)
{
	say(g_task_get_task_data(task), text);
}

/* PAM wants something typed. Ours never does, so give up. */
static void on_request(PolkitAgentSession *s, const char *prompt,
		gboolean echo, gpointer task)
{
	polkit_agent_session_cancel(s);
}

static void on_cancelled(GCancellable *cancellable, gpointer check)
{
	polkit_agent_session_cancel(((Check *)check)->session);
}

static gboolean free_check(gpointer data)
{
	Check *c = data;
	if (c->cancel_id)
		g_signal_handler_disconnect(c->cancellable, c->cancel_id);
	g_clear_object(&c->cancellable);
	g_object_unref(c->session);
	g_object_unref(c->note);
	g_free(c);
	return G_SOURCE_REMOVE;
}

static void on_completed(PolkitAgentSession *s, gboolean ok, gpointer data)
{
	GTask *task = data;
	Check *c = g_task_get_task_data(task);

	if (ok)
		notify_notification_close(c->note, NULL);
	else
		say(c, "Finger not recognized");
	g_signal_handlers_disconnect_by_data(s, task);
	g_task_return_boolean(task, TRUE);
	g_object_unref(task);
	/* not here: we may be inside the session's or the cancellable's signal */
	g_idle_add(free_check, c);
}

static void initiate(PolkitAgentListener *listener, const char *action_id,
		const char *message, const char *icon_name, PolkitDetails *details,
		const char *cookie, GList *identities, GCancellable *cancellable,
		GAsyncReadyCallback callback, gpointer user_data)
{
	GTask *task = g_task_new(listener, NULL, callback, user_data);
	PolkitIdentity *me = NULL;

	for (GList *l = identities; l; l = l->next)
		if (POLKIT_IS_UNIX_USER(l->data) &&
		    polkit_unix_user_get_uid(l->data) == (gint)getuid())
			me = l->data;
	if (!me) {
		g_task_return_new_error(task, POLKIT_ERROR, POLKIT_ERROR_FAILED,
				"only for checking yourself");
		g_object_unref(task);
		return;
	}

	Check *c = g_new0(Check, 1);
	c->session = polkit_agent_session_new(me, cookie);
	c->note = notify_notification_new("KeePassXC", NULL, "keepassxc");
	g_task_set_task_data(task, c, NULL);

	g_signal_connect(c->session, "show-info", G_CALLBACK(on_text), task);
	g_signal_connect(c->session, "show-error", G_CALLBACK(on_text), task);
	g_signal_connect(c->session, "request", G_CALLBACK(on_request), task);
	g_signal_connect(c->session, "completed", G_CALLBACK(on_completed), task);
	if (cancellable) {
		c->cancellable = g_object_ref(cancellable);
		c->cancel_id = g_signal_connect(cancellable, "cancelled",
				G_CALLBACK(on_cancelled), c);
	}
	polkit_agent_session_initiate(c->session);
}

static gboolean initiate_finish(PolkitAgentListener *listener,
		GAsyncResult *result, GError **error)
{
	return g_task_propagate_boolean(G_TASK(result), error);
}

static void finger_agent_init(FingerAgent *self) { }

static void finger_agent_class_init(FingerAgentClass *class)
{
	class->parent_class.initiate_authentication = initiate;
	class->parent_class.initiate_authentication_finish = initiate_finish;
}

int main(void)
{
	GError *error = NULL;
	pid_t parent = getppid();

	/* go away together with KeePassXC */
	prctl(PR_SET_PDEATHSIG, SIGTERM);
	if (getppid() != parent)
		return 0;

	notify_init("KeePassXC");
	PolkitSubject *subject =
		polkit_unix_process_new_for_owner(parent, 0, getuid());
	PolkitAgentListener *agent = g_object_new(finger_agent_get_type(), NULL);
	if (!polkit_agent_listener_register(agent, POLKIT_AGENT_REGISTER_FLAGS_NONE,
				subject, NULL, NULL, &error)) {
		g_printerr("sixos-finger-agent: %s\n", error->message);
		return 1;
	}
	g_main_loop_run(g_main_loop_new(NULL, FALSE));
	return 0;
}
