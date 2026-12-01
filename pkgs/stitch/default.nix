{
  rustPlatform,
  fetchFromGitHub,
  lib,
  ...
}:
rustPlatform.buildRustPackage {
  pname = "stitch";
  version = "0.3.0-unstable-2026-12-01";

  src = fetchFromGitHub {
    owner = "nelhage";
    repo = "stitch";
    rev = "55375f4f10292270436f10147c08d7a400fd1126";
    hash = "sha256-kQMhGsTWsy98mUZ3AoIUJfkFwo4yHv9+5t40GO75KMA=";
  };

  cargoHash = "sha256-T22CUxxUVyfFd1njM+ZfoAdoajz+cZMNpa4OhOlwAFk=";

  meta = {
    description = "Reliable ssh connections";
    homepage = "https://github.com/nelhage/stitch";
    mainProgram = "stitch";
    platforms = lib.platforms.unix;
  };
}
