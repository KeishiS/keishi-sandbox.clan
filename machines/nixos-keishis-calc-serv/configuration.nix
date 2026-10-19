{ pkgs, ... }:
{
  imports = [
    ./storage.nix
    ../../modules/workstation/desktop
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

  # 段階移行中は端末名を省略した一括更新から除外。
  clan.core.deployment.requireExplicitUpdate = true;
  system.stateVersion = "26.05";
}
