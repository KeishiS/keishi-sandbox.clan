{ lib, ... }:
{
  roles.client = {
    description = "公開されたディレクトリをアクセス時にマウントする端末";
    perInstance =
      { roles, ... }:
      let
        servers = lib.attrValues roles.server.machines;
        server =
          if builtins.length servers == 1 then
            (builtins.head servers).settings
          else
            throw "NFSインスタンスにはserverを1台指定してください。";
      in
      {
        nixosModule.fileSystems = lib.genAttrs server.directories (directory: {
          device = "${server.address}:${directory}";
          fsType = "nfs";
          options = [
            "vers=4.2"
            "hard"
            "nofail"
            "x-systemd.automount"
            "x-systemd.idle-timeout=5min"
            "x-systemd.mount-timeout=30s"
          ];
        });
      };
  };
}
