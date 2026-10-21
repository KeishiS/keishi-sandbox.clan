{ ... }:
{
  imports = [
    ../../modules/workstation/desktop
    ./remote-desktop.nix
  ];

  system.stateVersion = "26.05";
}
