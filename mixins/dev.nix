# Programming: Helix with the language servers for Rust and C, the Rust
# toolchain, a C toolchain, debuggers, and Claude Code.
#
#   hx                    Helix; `hx --health rust` / `hx --health c` show
#                         what it found
#   cargo, rustc          Rust (from nixpkgs: rustup's downloaded toolchains
#                         don't run here, there is no /lib64/ld-linux.so)
#   rust-analyzer         Rust's language server, which knows where the
#                         standard library's source is
#   cc, make, cmake       C (gcc); clangd and clang-format for Helix; bear
#                         makes compile_commands.json for clangd (`bear -- make`)
#   gdb, lldb-dap         debuggers (Helix's :debug-start uses lldb-dap)
#   claude                Claude Code -- which version is pinned in
#                         pins.json rather than taken from nixpkgs, which is
#                         always some releases behind; see lib/sources.nix
#   lazygit, python3, ruff, stylua, love   what dotfiles/helix's keys and
#                         formatters run
#
# Libraries for C or for Rust crates that link to C (openssl ...) aren't
# installed system-wide, as usual with Nix: use `nix-shell -p openssl
# pkg-config` for a shell that has them.
{ desktop-pkgs, ... }:

let
  p = desktop-pkgs;

  # rust-analyzer reads the standard library's source from RUST_SRC_PATH,
  # since nixpkgs' rustc has no rust-src component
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
    # for dotfiles/helix: C-g lazygit, C-p python, C-l love; formatters
    p.lazygit p.python3 p.ruff p.stylua p.love
  ];
}
