# Programming: Helix, Rust, C, debuggers and Claude Code. For C libraries, use
# a shell: `nix-shell -p openssl pkg-config`.
{ desktop-pkgs, ... }:

let
  p = desktop-pkgs;

  # tell rust-analyzer where the standard library's source is
  rust-analyzer = p.symlinkJoin {
    name = "rust-analyzer-with-src";
    paths = [ p.rust-analyzer ];
    nativeBuildInputs = [ p.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/rust-analyzer \
        --set-default RUST_SRC_PATH ${p.rustPlatform.rustLibSrc}
    '';
  };
in
{
  sw.__input.paths.__append = [
    p.helix
    # Rust
    p.rustc p.cargo p.clippy p.rustfmt rust-analyzer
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
}
