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

  # LAN内からのHTTPSのみ許可
  networking.firewall.extraInputRules = ''
    ip saddr 192.168.100.0/24 tcp dport 443 accept
  '';
}
