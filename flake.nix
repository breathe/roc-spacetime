{
  description = "A Roc platform for writing SpacetimeDB modules";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    provable.url = "github:breathe/provable";
    provable.inputs.nixpkgs.follows = "nixpkgs";
    rust-overlay.follows = "provable/rust-overlay";
  };

  outputs =
    {
      self,
      nixpkgs,
      provable,
      rust-overlay,
    }:
    let
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];
      forSystems =
        f:
        nixpkgs.lib.genAttrs systems (
          system:
          f (
            import nixpkgs {
              inherit system;
              # The server is source-available and not free. It is the only such package here,
              # and it is a tool: nothing built from this flake contains it.
              config.allowUnfreePredicate = package: nixpkgs.lib.getName package == "spacetimedb";
            }
          )
        );
      system = pkgs: pkgs.stdenv.hostPlatform.system;

      # The newest stable Rust the locked rust-overlay has, with the target modules run on.
      rust =
        pkgs:
        (rust-overlay.lib.mkRustBin { } pkgs).stable.latest.default.override {
          targets = [ "wasm32-unknown-unknown" ];
        };

      # What the checks run with. provable is not in it, so a new provable does not make
      # every check run again.
      toolchain =
        pkgs:
        pkgs.mkShell {
          packages = [
            (rust pkgs)
            pkgs.cargo-nextest
            pkgs.wasm-tools
            self.packages.${system pkgs}.roc
            self.packages.${system pkgs}.spacetimedb
          ];
          ROC_RUST_GLUE = "${self.packages.${system pkgs}.roc-rust-glue}/RustGlue.roc";
        };

      # Only what a check reads is in its key, so a change to this file's prose or to an
      # example's README runs nothing again.
      files =
        parts:
        nixpkgs.lib.fileset.toSource {
          root = ./.;
          fileset = nixpkgs.lib.fileset.unions parts;
        };
      rocSource = nixpkgs.lib.fileset.fileFilter (file: file.hasExt "roc") ./.;
    in
    {
      packages = forSystems (pkgs: {
        roc = pkgs.callPackage ./nix/roc.nix { };
        roc-rust-glue = pkgs.callPackage ./nix/roc_rust_glue.nix {
          inherit (self.packages.${system pkgs}) roc;
        };
        spacetimedb = pkgs.callPackage ./nix/spacetimedb.nix { };
        host = pkgs.callPackage ./nix/host.nix { rust = rust pkgs; };
      });

      devShells = forSystems (pkgs: {
        checks = toolchain pkgs;
        default = pkgs.mkShell {
          inputsFrom = [ (toolchain pkgs) ];
          packages = [
            provable.packages.${system pkgs}.provable
            # The SDK in this shell hides the one macOS's own git starts from.
            pkgs.git
          ];
        };
      });

      provable.checks = forSystems (
        pkgs:
        let
          shell = self.devShells.${system pkgs}.checks;
          bash = "${pkgs.bash}/bin/bash";
        in
        # `fmt`, `clippy`, `compile` and `tests.<binary>`: the host, on this machine.
        provable.lib.cargo {
          inherit pkgs shell;
          src = files [
            ./Cargo.toml
            ./Cargo.lock
            ./rustfmt.toml
            ./host
          ];
        }
        // {
          # The Rust side of the Roc types is what the pinned compiler says it is.
          glue = provable.lib.check {
            inherit shell;
            inputs = files [
              ./platform
              ./scripts/generate_glue.sh
              ./host/src/roc_platform_abi.rs
            ];
            generates = "GENERATED";
            command = [
              bash
              "-c"
              ''mkdir -p "$GENERATED/host/src" && bash scripts/generate_glue.sh "$GENERATED/host/src"''
            ];
          };
          # The platform's own expects, and the modules that must not compile.
          roc = provable.lib.check {
            inherit shell;
            inputs = files [
              rocSource
              ./scripts/check_roc.sh
            ];
            command = [
              bash
              "scripts/check_roc.sh"
            ];
          };
          # The examples, published to a SpacetimeDB started for it on this machine's loopback.
          modules = provable.lib.check {
            inherit shell;
            inputs = files [
              rocSource
              ./scripts/check_modules.sh
            ];
            env.HOST = self.packages.${system pkgs}.host;
            timeout = 300;
            command = [
              bash
              "scripts/check_modules.sh"
            ];
          };
        }
      );

      # What a commit must have passed, and on which systems: those it has been run on.
      provable.targets.main.checks.aarch64-darwin = [
        "clippy"
        "compile"
        "fmt"
        "glue"
        "modules"
        "roc"
        "tests"
      ];

      # In a session loaded with `provable shell-env`, each is a folder of the session's own.
      provable.homes = [
        "CARGO_HOME"
        "ROC_CACHE_DIR"
      ];

      # This project's name: what is signed of its targets says it.
      provable.project = "roc-spacetime";
    };
}
