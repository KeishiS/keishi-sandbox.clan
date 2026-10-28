{ pkgs, ... }:
{
  imports = [
    ./storage.nix
    ../../modules/workstation/desktop
    ../../modules/services/private-hosts.nix
    ./agent-sandbox
  ];

  boot.kernelPackages = pkgs.linuxPackages_latest;
  hardware.graphics.extraPackages = [ pkgs.rocmPackages.clr.icd ];

  environment.systemPackages = with pkgs; [
    clinfo
    pciutils
    rocmPackages.rocminfo
    rocmPackages.rocm-smi
  ];

  services.tailscale = {
    enable = true;
    openFirewall = true;
    extraSetFlags = [ "--accept-dns=false" ];
  };

  users.users.keishis = {
    uid = 1000;
    extraGroups = [
      "video"
      "render"
    ];
  };

  system.stateVersion = "26.05";
}
