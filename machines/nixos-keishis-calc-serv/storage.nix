{ pkgs, ... }:
{
  # scrub: チェックサムでデータ破損を検査し、正常な複製があれば修復。
  services.btrfs.autoScrub = {
    enable = true;
    fileSystems = [ "/storage" ];
    interval = "monthly";
  };
  environment.systemPackages = with pkgs; [
    btrfs-progs
    nfs-utils
    smartmontools
  ];
}
