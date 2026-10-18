{ pkgs, ... }:
{
  virtualisation.libvirtd = {
    enable = true;
    qemu = {
      runAsRoot = false;
      # 共有フォルダ用の virtiofsd を libvirt から検出できるように登録。
      vhostUserPackages = [ pkgs.virtiofsd ];
    };
  };
}
