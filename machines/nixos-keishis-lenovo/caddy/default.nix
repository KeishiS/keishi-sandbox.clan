{ config, ... }:
{
  imports = [ ./vaultwarden.nix ];

  clan.core.vars.generators.acme-dynu.prompts.api-key = {
    description = "Dynu DNS API Key";
    type = "hidden";
    persist = true;
  };

  clan.core.vars.generators.acme-zerossl.prompts.environment = {
    description = "ZeroSSL EAB credentials (LEGO_EAB_KID and LEGO_EAB_HMAC)";
    type = "multiline-hidden";
    persist = true;
  };

  # DNS-01認証なので、証明書の取得・更新に外部からのHTTP接続は不要。
  security.acme = {
    acceptTerms = true;
    defaults = {
      email = "nobuta05@gmail.com";
      server = "https://acme.zerossl.com/v2/DV90";
      extraLegoFlags = [ "--eab" ];
      environmentFile = config.clan.core.vars.generators.acme-zerossl.files.environment.path;
      dnsProvider = "dynu";
      dnsResolver = "1.1.1.1:53";
      credentialFiles.DYNU_API_KEY_FILE = config.clan.core.vars.generators.acme-dynu.files.api-key.path;
    };
  };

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
