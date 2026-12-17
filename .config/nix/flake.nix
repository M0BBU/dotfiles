{
  description = "my-user-env";

  inputs = {
    nixpkgs.url = "nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    direnv-instant.url = "github:Mic92/direnv-instant";
    direnv-instant.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { self, nixpkgs, flake-utils, direnv-instant }:
    {
      lib.mkProfile =
        { system, name, flakeDir ? "~/.config/nix", extraPaths ? (pkgs: [ ]) }:
        let
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };
        in import ./profile.nix {
          inherit pkgs name flakeDir;
          extraPaths = [ direnv-instant.packages.${system}.default ] ++ extraPaths pkgs;
        };
    }
    // flake-utils.lib.eachDefaultSystem (system: rec {
      packages.personal = self.lib.mkProfile {
        inherit system;
        name = "personal";
        extraPaths = import ./profiles/personal.nix;
      };
      packages.default = packages.personal;
    });
}
