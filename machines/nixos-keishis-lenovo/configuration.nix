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

  # サービスの移行が終わるまでは、端末名を省略した一括更新から除外。
  clan.core.deployment.requireExplicitUpdate = true;

  # 旧環境と同じ値を維持。
  system.stateVersion = "26.05";
}
