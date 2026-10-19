{ pkgs, ... }:
{
  imports = [ ./caddy ];

  boot.kernelPackages = pkgs.linuxPackages_latest;

  # 移行と動作確認が終わるまで、一括更新から除外。
  clan.core.deployment.requireExplicitUpdate = true;
  system.stateVersion = "25.11";
}
