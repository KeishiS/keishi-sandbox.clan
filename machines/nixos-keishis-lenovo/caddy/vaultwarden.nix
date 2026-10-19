{ config, ... }:
let
  domain = config.services.vaultwarden.domain;
in
{
  services.caddy.virtualHosts.${domain} = {
    # 証明書はdefault.nixの共通設定を使って取得。
    useACMEHost = domain;
    listenAddresses = [
      "192.168.100.17"
      "127.0.0.1"
    ];
    # SSOの認可コード等を含むURLをアクセスログへ残さない。
    logFormat = null;
    extraConfig = ''
      @outside not remote_ip 192.168.100.0/24 127.0.0.1
      respond @outside 403
      reverse_proxy 127.0.0.1:8000
    '';
  };

  # SSHのSOCKSプロキシがLenovo側で名前解決する場合にもLANへ接続。
  networking.hosts."192.168.100.17" = [ domain ];
}
