{ pkgs, ... }:
{
  imports = [
    ./caddy
    ./vaultwarden
  ];

  # nixpkgs の最新カーネル系列を使用。
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # 既存のホームやファイルの所有者を維持。
  users.users.keishis.uid = 1000;

  system.stateVersion = "26.05";
}
