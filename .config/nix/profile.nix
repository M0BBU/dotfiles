# profile.nix
#
# Packages shared by every profile. You can optionally specify extra
# paths to create profiles. See flake.nix.

{ pkgs ? import <nixpkgs> { }
, name ? "user-env"
  # Directory of the flake this profile is installed from; `nix-rebuild` updates it.
, flakeDir ? "~/.config/nix"
, extraPaths ? [ ]
}: with pkgs;

buildEnv {
  name = "user-env-${name}";
  # To get all the symlink we need
  extraOutputsToInstall = [ "out" "man" "lib" ];
  paths = [
    tmux
    ripgrep
    nix-direnv
    direnv
    fzf
    git-spice
    gh
    zsh-autosuggestions

    # this will create a script that will rebuild and upgrade your setup. Is using shell script syntax
    (writeScriptBin "nix-rebuild" ''
      #!${stdenv.shell}
      cd ${flakeDir} || exit 1
      nix flake update
      nix profile upgrade ${name}
    '')

    (writeTextFile {
      name = "nixpkgs-version";
      destination = "/nixpkgs-version";
      text = lib.version;
    })
  ] ++ extraPaths;
}
