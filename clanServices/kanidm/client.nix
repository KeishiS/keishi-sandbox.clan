{ lib, ... }:
{
  roles.client = {
    description = "KanidmのアカウントでOSへログインする端末";
    interface.options = {
      allowedLoginGroups = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        description = "OSへのログインを許可するKanidmのグループ";
      };
      homeDirectory = lib.mkOption {
        type = lib.types.str;
        default = "/users";
        description = "ホームディレクトリの親ディレクトリ";
      };
      createHome = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "この端末へのログイン時に、Kanidmユーザーのホームと別名リンクがなければ自動作成するか";
      };
      hsmType = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "端末固有の鍵保護方式。nullの場合はKanidmの既定値";
      };
    };

    perInstance =
      { settings, roles, ... }:
      let
        endpoints = import ./endpoints.nix { inherit lib roles; };
        homeDirectory = lib.removeSuffix "/" settings.homeDirectory;
      in
      {
        nixosModule = {
          services.kanidm = {
            client = {
              enable = true;
              settings.uri = "https://${endpoints.server.domain}";
            };
            unix = {
              enable = true;
              sshIntegration = true;
              settings = {
                kanidm.pam_allowed_login_groups = settings.allowedLoginGroups;
                home_prefix = "${homeDirectory}/";
                home_attr = "uuid";
                home_alias = "name";
                uid_attr_map = "name";
                gid_attr_map = "name";
              }
              # この端末でホームを作成する場合のみ、作成先を追加。
              // lib.optionalAttrs settings.createHome {
                home_mount_prefix = homeDirectory;
              }
              # 鍵保護方式を明示した場合のみ追加。未指定ならKanidmの既定値を使用。
              // lib.optionalAttrs (settings.hsmType != null) {
                hsm_type = settings.hsmType;
              };
            };
          };

          # 認証サーバーの配置とは独立して、ホームの作成先を指定。
          systemd.services.kanidm-unixd-tasks = {
            enable = settings.createHome;
          }
          # ホーム作成時のみ、保存先のマウントを待ち、サービス内からアクセス可能にする。
          // lib.optionalAttrs settings.createHome {
            unitConfig.RequiresMountsFor = [ homeDirectory ];
            serviceConfig.BindPaths = [ homeDirectory ];
          };
        };
      };
  };
}
