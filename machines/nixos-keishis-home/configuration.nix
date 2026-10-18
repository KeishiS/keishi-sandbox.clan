{ ... }:
{
  imports = [ ../../modules/base ];

  networking.networkmanager.enable = true;

  system.stateVersion = "26.05";
}
