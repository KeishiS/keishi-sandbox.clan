{ lib, ... }:
{
  roles.server = {
    description = "Kanidmの認証データを保持する端末";
    interface.options = {
      domain = lib.mkOption {
        type = lib.types.str;
        description = "利用者が接続する公開ドメイン";
      };
      address = lib.mkOption {
        type = lib.types.str;
        description = "proxyから接続するサーバーのIPv4アドレス";
      };
      backendDomain = lib.mkOption {
        type = lib.types.str;
        description = "中継用TLS証明書のドメイン";
      };
      port = lib.mkOption {
        type = lib.types.port;
        default = 8443;
        description = "KanidmのTLS待受ポート";
      };
    };

    perInstance =
      { settings, roles, ... }:
      let
        endpoints = import ./endpoints.nix { inherit lib roles; };
      in
      {
        nixosModule =
          { config, pkgs, ... }:
          let
            certificate = config.security.acme.certs.${settings.backendDomain};
            secrets = config.clan.core.vars.generators.kanidm.files;
          in
          {
            imports = [
              ../../modules/services/acme-dynu.nix
              ./secrets.nix
              ./mail.nix
            ];

            services.kanidm = {
              package = pkgs.kanidmWithSecretProvisioning_1_11;
              client = {
                enable = true;
                settings.uri = "https://${settings.domain}";
              };
              server = {
                enable = true;
                settings = {
                  domain = settings.domain;
                  origin = "https://${settings.domain}";
                  bindaddress = "0.0.0.0:${toString settings.port}";
                  ldapbindaddress = null;
                  tls_chain = "${certificate.directory}/fullchain.pem";
                  tls_key = "${certificate.directory}/key.pem";
                };
              };
              provision = {
                enable = true;
                # 起動時はproxyを経由せず、証明書を検証して自身へ接続。
                instanceUrl = "https://${settings.backendDomain}:${toString settings.port}";
                acceptInvalidCerts = false;
                autoRemove = false;
                adminPasswordFile = secrets.admin-password.path;
                idmAdminPasswordFile = secrets.idm-admin-password.path;
              };
            };

            security.acme.certs.${settings.backendDomain} = {
              group = "kanidm";
              reloadServices = [ "kanidm.service" ];
            };
            systemd.services.kanidm = {
              after = [ "acme-${settings.backendDomain}.service" ];
              requires = [ "acme-${settings.backendDomain}.service" ];
            };

            networking.hosts."127.0.0.1" = [ settings.backendDomain ];
            networking.firewall.extraCommands = ''
              iptables -A nixos-fw -s ${endpoints.proxy.address}/32 -p tcp --dport ${toString settings.port} -j nixos-fw-accept
            '';
          };
      };
  };
}
