# The beads CLI (`bd`), held at 1.0.3: an update would migrate the existing databases.
# Pinned here instead of a flake input, so `nix flake update` never touches it.
{ stdenv }:
(builtins.getFlake "github:NixOS/nixpkgs/3109eaae18e09d0b8aef23dc2579e7d94b8d4b4e")
.legacyPackages.${stdenv.hostPlatform.system}.beads
