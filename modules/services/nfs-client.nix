{ lib, ... }:
{
  fileSystems = lib.genAttrs [ "/storage" "/users" ] (mountPoint: {
    device = "calc-serv.sandi05.com:${mountPoint}";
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
}
