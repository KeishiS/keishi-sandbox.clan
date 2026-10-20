{ lib, pkgs, ... }:
{
  nix.package = pkgs.lixPackageSets.stable.lix;

  nix.settings = {
    max-jobs = lib.mkDefault "auto";
    cores = lib.mkDefault 0;
    auto-optimise-store = true;

    experimental-features = [
      "nix-command"
      "flakes"
    ];

    substituters = [ "https://keishis.cachix.org" ];
    trusted-public-keys = [
      "keishis.cachix.org-1:j3UwGrrgTifYMa9Uo6fyDU8GEJBcorOzrHdkXBXruK4="
    ];
  };

  nix.gc = {
    dates = "daily";
    options = lib.mkDefault "--delete-older-than 3d";
    automatic = true;
  };

  programs.nix-ld.enable = true;
  # nixpkgs.config.allowUnfree = true;
}
