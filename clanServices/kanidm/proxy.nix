{ lib, ... }:
{
  roles.proxy = {
    description = "KanidmへのHTTPS接続をCaddyで中継する端末";
    interface.options = {
      address = lib.mkOption {
        type = lib.types.str;
        description = "利用者から接続するproxyのIPv4アドレス";
      };
      allowedNetworks = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        description = "公開URLへの接続を許可するIPv4ネットワーク（CIDR）";
      };
    };

    perInstance =
      { settings, roles, ... }:
      let
        endpoints = import ./endpoints.nix { inherit lib roles; };
        server = endpoints.server;
      in
      {
        nixosModule = {
          imports = [ ../../modules/services/acme-dynu.nix ];

          services.caddy.enable = true;
          services.caddy.virtualHosts.${server.domain} = {
            useACMEHost = server.domain;
            listenAddresses = [
              settings.address
              "127.0.0.1"
            ];
            logFormat = null;
            extraConfig = ''
              @outside not remote_ip ${lib.concatStringsSep " " settings.allowedNetworks} 127.0.0.1
              respond @outside 403
              reverse_proxy https://${server.address}:${toString server.port} {
                header_up Host {hostport}
                transport http {
                  tls_server_name ${server.backendDomain}
                }
              }
            '';
          };
        };
      };
  };
}
