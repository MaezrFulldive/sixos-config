# Programming: Helix, Rust, C, debuggers and Claude Code. For C libraries, use
# a shell: `nix-shell -p openssl pkg-config`.
{ desktop-pkgs, ... }:

let
  p = desktop-pkgs;
in
{
  sw.__input.paths.__append = [
    p.helix
    # Rust
    p.rustc p.cargo p.clippy p.rustfmt p.rust-analyzer
    p.taplo                     # Cargo.toml (Helix's TOML language server)
    # C (gcc is also the linker cargo uses)
    p.gcc p.gnumake p.cmake p.pkg-config
    p.clang-tools               # clangd, clang-format, clang-tidy
    p.bear
    # debuggers
    p.gdb p.lldb
    p.claude-code
    # used by dotfiles/helix
    p.lazygit p.python3 p.ruff p.stylua p.love
  ];

  # where rust-analyzer finds the standard library's source
  session-env.RUST_SRC_PATH.__assign = "${p.rustPlatform.rustLibSrc}";
}
