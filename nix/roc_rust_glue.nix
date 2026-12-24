# The program that writes the Rust side of a platform's types, from the source of the same
# nightly as nix/roc.nix: the two describe one memory layout.
{ runCommand, fetchurl, roc }:
let
  build = roc.passthru.build;
  source = fetchurl {
    url = "https://github.com/roc-lang/nightlies/releases/download/nightly-${build}/roc_nightly-source-${build}.tar.gz";
    hash = "sha256-CfjZ3/FGaKfml6rt9Eki73GSwCDaCay00U0dkjzgSv0=";
  };
in
runCommand "roc-rust-glue-${build}" { } ''
  mkdir -p $out
  tar -xzf ${source} --strip-components=4 -C $out \
    roc_nightly-source-${build}/src/glue/src/RustGlue.roc
''
