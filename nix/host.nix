# The platform's host as the archive `roc build` links into every module.
{ lib, makeRustPlatform, rust }:
(makeRustPlatform {
  cargo = rust;
  rustc = rust;
}).buildRustPackage
  {
    pname = "roc-spacetime-host";
    version = "0.1.0";
    src = lib.fileset.toSource {
      root = ../.;
      fileset = lib.fileset.unions [
        ../Cargo.toml
        ../Cargo.lock
        ../host
      ];
    };
    cargoLock.lockFile = ../Cargo.lock;
    # The half of the host that exists only on WebAssembly is linted here, where it is built.
    buildPhase = ''
      cargo clippy --offline --release --target wasm32-unknown-unknown -- -D warnings
      cargo build --offline --release --target wasm32-unknown-unknown
    '';
    installPhase = ''
      install -D -m644 -t $out/lib target/wasm32-unknown-unknown/release/libhost.a
    '';
    # Its tests are the check `tests`; and nothing that strips native code knows this one.
    doCheck = false;
    dontFixup = true;
  }
