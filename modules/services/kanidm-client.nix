{ pkgs, ... }:
{
  services.kanidm = {
    package = pkgs.kanidm_1_11;
    client = {
      enable = true;
      settings.uri = "https://id.sandi05.com";
    };
    unix = {
      enable = true;
      sshIntegration = true;
      settings = {
        kanidm.pam_allowed_login_groups = [ "server-users" ];

        # NFS側で用意した /users/<name> → /users/<uuid> を利用。
        home_prefix = "/users/";
        home_attr = "uuid";
        home_alias = "name";

        uid_attr_map = "name";
        gid_attr_map = "name";
      };
    };
  };

  # ホームと別名リンクの作成はNFSサーバー側に任せる。
  systemd.services.kanidm-unixd-tasks.enable = false;
}
