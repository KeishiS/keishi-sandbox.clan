{
  # Ensure this is unique among all clans you want to use.
  meta.name = "keishi-sandbox";
  meta.domain = "clan";

  modules.nfs = ./clanServices/nfs;
  modules.kanidm = ./clanServices/kanidm;

  inventory.machines = {
    nixos-keishis-home = {
      tags = [ "auth-client" ];
      deploy.targetHost = "root@192.168.100.18";
    };

    nixos-keishis-lenovo = {
      tags = [ "auth-client" ];
      deploy.targetHost = "root@192.168.100.17";
    };

    nixos-keishis-calc-serv = {
      tags = [ "auth-server" ];
      # deploy.targetHost = "root@nixos-keishis-calc-serv.local";
      deploy.targetHost = "root@100.75.29.49";
    };

    nixos-keishis-n100 = {
      tags = [ ];
      deploy.targetHost = "root@192.168.100.31";
    };

    nixos-keishis-p14s = {
      tags = [ ];
      deploy.targetHost = "root@nixos-keishis-p14s.local";
    };
  };

  inventory.instances = {

    base = {
      module.name = "importer";
      roles.default.tags = [ "all" ];
      roles.default.extraModules = [ ./modules/base ];
    };

    avahi = {
      module.name = "importer";
      roles.default.tags = [ "all" ];
      roles.default.extraModules = [ ./modules/services/avahi.nix ];
    };

    nfs = {
      module = {
        name = "nfs";
        input = "self";
      };
      roles.server.machines.nixos-keishis-calc-serv = { };
      roles.server.settings = {
        address = "calc-serv.sandi05.com";
        allowedNetwork = "192.168.100.0/24";
        directories = [
          "/storage"
          "/users"
        ];
      };
      roles.client.tags = [ "auth-client" ];
    };

    # NFSの保存先とアプリ実行端末で、ファイル所有者のUID/GIDを揃える。
    vaultwarden-account = {
      module.name = "importer";
      roles.default = {
        extraModules = [ ./modules/service-accounts/vaultwarden.nix ];
        machines = {
          nixos-keishis-lenovo = { };
          nixos-keishis-calc-serv = { };
        };
      };
    };

    nextcloud-account = {
      module.name = "importer";
      roles.default = {
        extraModules = [ ./modules/service-accounts/nextcloud.nix ];
        machines.nixos-keishis-calc-serv = { };
      };
    };

    jellyfin-account = {
      module.name = "importer";
      roles.default = {
        extraModules = [ ./modules/service-accounts/jellyfin.nix ];
        machines.nixos-keishis-calc-serv = { };
      };
    };

    nextcloud-media-archive-account = {
      module.name = "importer";
      roles.default = {
        extraModules = [ ./modules/service-accounts/nextcloud-media-archive.nix ];
        machines.nixos-keishis-calc-serv = { };
      };
    };

    kanidm = {
      module = {
        name = "kanidm";
        input = "self";
      };

      roles.server = {
        tags = [ "auth-server" ];
        settings = {
          domain = "id.keishi-sandbox.mytunnel.org";
          address = "192.168.100.20";
          backendDomain = "id-backend.keishi-sandbox.mytunnel.org";
        };
        extraModules = [ ./modules/identity/kanidm ];
      };

      roles.client = {
        tags = [ "auth-client" ];
        settings = {
          allowedLoginGroups = [ "server-users" ];
          homeDirectory = "/users";
        };
        machines.nixos-keishis-calc-serv.settings = {
          createHome = true;
          hsmType = "tpm_if_possible";
        };
      };

      roles.proxy = {
        machines.nixos-keishis-lenovo = { };
        settings = {
          address = "192.168.100.17";
          allowedNetworks = [ "192.168.100.0/24" ];
        };
      };
    };

    # Docs: https://clan.lol/docs/services/official/sshd
    # SSH service for secure remote access to machines.
    # Generates persistent host keys and configures authorized keys.
    sshd = {

      roles.server.tags = [ "all" ];
      roles.server.settings = {
        authorizedKeys = {
          "yubikey" = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICLPYWxCTckCVdDiBpiKWE8omDndrvQhWkscX8uIyd1j";
        };
        certificate.enable = true;
      };

      # 全端末でClanのSSHホストCAを信頼
      roles.client.tags.all = { };
    };

    user-root = {
      module.name = "users";

      roles.default.tags = [ "all" ];
      roles.default.settings = {
        user = "root";
        prompt = true; # openssl rand -base64 128 | tr -dc 'A-Za-z0-9' | head -c 64; echo
      };
    };

    user-keishis = {
      module.name = "users";

      roles.default.tags = [ "all" ];
      roles.default.settings = {
        user = "keishis";
        prompt = true;
        share = true;

        groups = [
          "wheel"
          "networkmanager"
        ];

        openssh.authorizedKeys.keys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICLPYWxCTckCVdDiBpiKWE8omDndrvQhWkscX8uIyd1j"
        ];
      };
      roles.default.extraModules = [
        (
          {
            config,
            lib,
            pkgs,
            ...
          }:
          {
            programs.zsh.enable = true;
            users.users.keishis.shell = pkgs.zsh;
            users.users.keishis.extraGroups = lib.optional config.virtualisation.libvirtd.enable "libvirtd";
          }
        )
      ];
    };

    wifi = {
      module.name = "wifi";
      module.input = "clan-core";

      roles.default.tags = [ "all" ];
      roles.default.settings.networks = {
        home5g = {
          keyMgmt = "wpa-psk";
          autoConnect = true;
        };
        home6g = {
          keyMgmt = "sae";
          autoConnect = true;
        };
      };
    };

    # Docs: https://clan.lol/docs/unstable/services/official/p2p-ssh-iroh
    # Status experimental
    # Firewall-traversing SSH access via encrypted QUIC streams
    # p2p-ssh-iroh = {
    #   roles.server.tags = [ "nixos" ];
    # };
  };

  # Additional NixOS configuration can be added here.
  # machines/server/configuration.nix will be automatically imported.
  # See: https://clan.lol/docs/unstable/guides/inventory/autoincludes
  machines = {
    # test-machine = { config, ... }: {
    #   environment.systemPackages = [ pkgs.asciinema ];
    # };
  };
}
