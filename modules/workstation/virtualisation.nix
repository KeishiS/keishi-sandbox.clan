{ pkgs, ... }:
{
  # USB 機器を SPICE 経由で VM に転送するためのヘルパー
  virtualisation.spiceUSBRedirection.enable = true;

  virtualisation.libvirtd = {
    enable = true;
    qemu = {
      runAsRoot = false;
      # 共有フォルダ用の virtiofsd を libvirt から検出できるように登録。
      vhostUserPackages = [ pkgs.virtiofsd ];
    };
  };
}
