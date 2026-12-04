{ config, pkgs, ... }:
let
  site = pkgs.runCommand "sandi05-status-page" { } ''
    mkdir -p "$out"
    cp ${./index.html} "$out/index.html"
  '';
in
{
  clan.core.vars.generators.acme-cloudflare = {
    prompts.environment = {
      description = "Cloudflare DNS credentials for sandi05.com (environment file)";
      type = "multiline-hidden";
      persist = true;
    };
    files.environment = {
      owner = "acme";
      mode = "0400";
    };
  };

  security.acme = {
    acceptTerms = true;
    defaults.email = "nobuta05@gmail.com";
    certs."sandi05.com" = {
      domain = "sandi05.com";
      dnsProvider = "cloudflare";
      environmentFile = config.clan.core.vars.generators.acme-cloudflare.files.environment.path;
      dnsAuthoritativePropagationCheck = true;
    };
  };

  services.caddy = {
    enable = true;
    openFirewall = false;
    globalConfig = ''
      # 証明書はsecurity.acme、HTTPからの転送は下記で管理。
      auto_https off
      servers {
        protocols h1 h2
        strict_sni_host on
      }
    '';
    virtualHosts = {
      ":80" = {
        extraConfig = ''
          @public host sandi05.com
          handle @public {
            redir https://sandi05.com{uri} 301
          }
          handle {
            respond 404
          }
        '';
      };
      "sandi05.com" = {
        useACMEHost = "sandi05.com";
        extraConfig = ''
          root * ${site}
          file_server
        '';
      };
    };
  };

  networking.firewall.allowedTCPPorts = [
    80
    443
  ];
}
