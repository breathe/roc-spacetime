# SpacetimeDB's released command line and standalone server. These are under the Business
# Source License: tools this project runs, never linked into it or into what it builds.
{ stdenv, fetchurl, lib, autoPatchelfHook }:
let
  version = "2.19.0";
  builds = {
    aarch64-darwin = {
      name = "aarch64-apple-darwin";
      hash = "sha256-pj7D4U52cb9bdkUMDHFLhd1T6DicsYhGy9hQllCMQR8=";
    };
    aarch64-linux = {
      name = "aarch64-unknown-linux-gnu";
      hash = "sha256-sdQcbPsPWPR9DwgGFfDr6naggmQehIBgZUEwV+Z4XGc=";
    };
    x86_64-linux = {
      name = "x86_64-unknown-linux-gnu";
      hash = "sha256-EdOXSlyVulR4j7kFqC3z06IQpVyeXH9sZETHVwB/y3c=";
    };
  };
  build = builds.${stdenv.hostPlatform.system};
in
stdenv.mkDerivation {
  pname = "spacetimedb";
  inherit version;
  src = fetchurl {
    url = "https://github.com/clockworklabs/SpacetimeDB/releases/download/v${version}/spacetime-${build.name}.tar.gz";
    inherit (build) hash;
  };
  sourceRoot = ".";
  nativeBuildInputs = lib.optional stdenv.hostPlatform.isLinux autoPatchelfHook;
  buildInputs = lib.optional stdenv.hostPlatform.isLinux stdenv.cc.cc.lib;
  dontStrip = true;
  installPhase = ''
    install -D -m755 -t $out/bin spacetimedb-cli spacetimedb-standalone
    # The name the documentation uses. The version manager that usually provides it
    # downloads other versions, which is what this pin is here to prevent.
    ln -s $out/bin/spacetimedb-cli $out/bin/spacetime
  '';
  meta = {
    description = "SpacetimeDB's command line and standalone server";
    homepage = "https://spacetimedb.com";
    license = lib.licenses.bsl11;
    mainProgram = "spacetime";
  };
}
