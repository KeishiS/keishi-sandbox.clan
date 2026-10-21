{ pkgs, ... }:
{
  imports = [ ./caddy ];

  boot.kernelPackages = pkgs.linuxPackages_latest;

  system.stateVersion = "25.11";
}
