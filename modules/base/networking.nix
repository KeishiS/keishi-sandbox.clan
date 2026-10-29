{ config, lib, ... }:
{
  networking.networkmanager.enable = true;

  networking.nftables = {
    enable = true;
    flushRuleset = false;
  };

  # NixOSのファイアウォールとは別に、tailscaled自身のルールもnftablesで管理。
  systemd.services.tailscaled = lib.mkIf config.services.tailscale.enable {
    environment.TS_DEBUG_FIREWALL_MODE = "nftables";
  };

  services.openssh.settings = {
    PermitRootLogin = "prohibit-password";
    PubkeyAuthentication = true;
    PasswordAuthentication = false;
    KbdInteractiveAuthentication = false;
    # GPG-agent等の転送先に残ったUnixソケットを、待受開始前に削除
    StreamLocalBindUnlink = "yes";
  };

  services.fail2ban = {
    enable = true;
    ignoreIP = [
      "192.168.100.0/24"
      "240b:10:c040:9f00::/64"
      "100.69.86.116/32"
    ];
    bantime = "24h";
    maxretry = 5;
  };
}
