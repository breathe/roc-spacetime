# Roc's own nightly binaries, by exact build. To move: change `date` and `commit` to the
# newest release of github.com/roc-lang/nightlies, each hash (and the one in
# roc_rust_glue.nix) to what Nix then reports, and run `scripts/generate_glue.sh`.
{ stdenvNoCC, fetchurl, lib }:
let
  date = "2026-12-23";
  commit = "679ee0b";
  builds = {
    aarch64-darwin = {
      name = "macos_apple_silicon";
      hash = "sha256-yN4thnVeARaRTIyvFzs/QRYxKtyF2A69vDcL5FswC3w=";
    };
    aarch64-linux = {
      name = "linux_arm64";
      hash = "sha256-iP6dfYRrScocsIioqtZzhhJu/iZhv0r636UtJfspuxE=";
    };
    x86_64-linux = {
      name = "linux_x86_64";
      hash = "sha256-bOAhUjD2xxV629woTdV0dlg9YxQZ3KgyM2vpmIvPX+0=";
    };
  };
  build = builds.${stdenvNoCC.hostPlatform.system};
in
stdenvNoCC.mkDerivation {
  pname = "roc";
  version = "nightly-${date}-${commit}";
  src = fetchurl {
    url = "https://github.com/roc-lang/nightlies/releases/download/nightly-${date}-${commit}/roc_nightly-${build.name}-${date}-${commit}.tar.gz";
    inherit (build) hash;
  };
  # The compiler finds `darwin/` beside itself, so the folder is kept whole.
  installPhase = ''
    mkdir -p $out/lib/roc $out/bin
    cp -r . $out/lib/roc/
    ln -s $out/lib/roc/roc $out/bin/roc
  '';
  dontFixup = true;
  passthru.build = "${date}-${commit}";
  meta = {
    description = "The Roc compiler";
    homepage = "https://roc-lang.org";
    license = lib.licenses.upl;
    mainProgram = "roc";
  };
}
