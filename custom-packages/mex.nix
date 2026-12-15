{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
}:

buildNpmPackage rec {
  pname = "mex";
  version = "0.8.5";

  src = fetchFromGitHub {
    owner = "mex-memory";
    repo = "mex";
    rev = "v${version}";
    hash = "sha256-pg6JnRiZIQFNXgXA+pQjMJfgYYjDgjCvt0lsuDJAu7Q=";
  };

  npmDepsHash = "sha256-Q1KvOJx6/etNWULLc/gWLzbusxs7cCS2PbDbtdFUlw0=";

  npmBuildScript = "build";

  dontNpmPrune = true;

  postInstall = ''
    mkdir -p "$out/lib/node_modules/mex-agent/templates"
    cp -r templates/* "$out/lib/node_modules/mex-agent/templates/"
    mkdir -p "$out/lib/node_modules/mex-agent/packages"
    cp -r packages/* "$out/lib/node_modules/mex-agent/packages/"
  '';

  meta = {
    description = "CLI engine for scaffold drift detection, pre-analysis, and targeted sync";
    homepage = "https://github.com/mex-memory/mex";
    license = lib.licenses.mit;
    mainProgram = "mex";
    platforms = lib.platforms.unix;
  };
}
