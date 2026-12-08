{
  description = "my-user-env";

  inputs = {
    nixpkgs.url = "nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };
        mkProfile = name: import ./profile.nix {
          inherit pkgs name;
          extraPaths = import ./profiles/${name}.nix pkgs;
        };
      in rec {
        packages.personal = mkProfile "personal";
        packages.work = mkProfile "work";
        packages.default = packages.personal;
      });
}
