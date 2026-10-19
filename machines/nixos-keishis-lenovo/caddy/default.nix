{
  imports = [
    ../../../modules/services/acme-dynu.nix
    ./vaultwarden.nix
  ];

  services.caddy = {
    enable = true;
    openFirewall = false;
    globalConfig = ''
      auto_https disable_redirects
      servers {
        protocols h1 h2
      }
    '';
  };

  # IPv4 LANからのHTTPSのみ許可。SSH転送はループバック経由で利用。
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -s 192.168.100.0/24 -p tcp --dport 443 -j nixos-fw-accept
  '';
}
