{ lib, ... }:
{
  roles.server = {
    description = "ディレクトリをNFSで公開する端末";
    interface.options = {
      address = lib.mkOption {
        type = lib.types.str;
        description = "クライアントから接続するサーバーのDNS名またはIPv4アドレス";
      };
      allowedNetwork = lib.mkOption {
        type = lib.types.str;
        description = "接続を許可するIPv4ネットワーク（CIDR）";
      };
      directories = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        description = "公開するディレクトリの絶対パス。クライアントでも同じパスにマウント";
      };
    };

    perInstance =
      { settings, ... }:
      {
        nixosModule = {
          services.nfs.server = {
            enable = true;
            exports = ''
              /export ${settings.allowedNetwork}(rw,fsid=0,crossmnt,sync,root_squash,no_subtree_check)
            ''
            + lib.concatMapStringsSep "\n" (
              directory: "/export${directory} ${settings.allowedNetwork}(rw,sync,root_squash,no_subtree_check)"
            ) settings.directories
            + "\n";
          };

          # 共有ディレクトリごとに、/export配下へのbind mountを定義。
          # 例: /users → fileSystems."/export/users"。元のデータをコピーせず公開用のパスに配置。
          # mapで各定義を作り、listToAttrsでfileSystemsの属性セットに変換。
          fileSystems = lib.listToAttrs (
            map (
              directory:
              lib.nameValuePair "/export${directory}" {
                device = directory;
                fsType = "none";
                options = [ "bind" ];
                depends = [ directory ];
              }
            ) settings.directories
          );

          # データ領域とbind mountが揃ってから公開。
          systemd.services.nfs-server.unitConfig.RequiresMountsFor =
            settings.directories ++ map (directory: "/export${directory}") settings.directories;

          networking.firewall.extraCommands = ''
            iptables -A nixos-fw -s ${settings.allowedNetwork} -p tcp --dport 2049 -j nixos-fw-accept
          '';
        };
      };
  };
}
