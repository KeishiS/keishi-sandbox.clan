{
  # Ensure this is unique among all clans you want to use.
  meta.name = "keishi-sandbox";
  meta.domain = "clan";

  inventory.machines = {
    nixos-keishis-home = {
      tags = [ "auth-client" ];
      deploy.targetHost = "root@192.168.100.18";
    };

    nixos-keishis-lenovo = {
      tags = [ "auth-client" ];
      deploy.targetHost = "nixos-keishis-lenovo";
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

    nfs-client = {
      module.name = "importer";
      roles.default.tags = [ "auth-client" ];
      roles.default.extraModules = [ ./modules/services/nfs-client.nix ];
    };

    kanidm-client = {
      module.name = "importer";
      roles.default.tags = [ "auth-client" ];
      roles.default.extraModules = [ ./modules/services/kanidm-client.nix ];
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
