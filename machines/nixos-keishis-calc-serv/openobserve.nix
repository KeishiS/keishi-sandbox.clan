{
  config,
  lib,
  pkgs,
  ...
}:
{
  clan.core.vars.generators.openobserve = {
    prompts.environment = {
      description = "OpenObserveの初期管理者設定（ZO_ROOT_USER_EMAILとZO_ROOT_USER_PASSWORD）";
      type = "multiline-hidden";
      persist = true;
    };
    files.environment = {
      owner = "root";
      group = "root";
      mode = "0400";
      restartUnits = [ "openobserve.service" ];
    };
  };

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 5080 ];

  systemd.services.openobserve = {
    description = "OpenObserve for telemetries";
    wantedBy = [ "multi-user.target" ];
    wants = [
      "network-online.target"
      "tailscaled.service"
    ];
    after = [
      "network-online.target"
      "tailscaled.service"
    ];
    unitConfig.StartLimitIntervalSec = 0;

    environment = {
      ZO_LOCAL_MODE = "true";
      ZO_LOCAL_MODE_STORAGE = "disk";
      ZO_DATA_DIR = "/var/lib/openobserve/";
      ZO_HTTP_PORT = "5080";
      ZO_HTTP_IPV6_ENABLED = "false";
      ZO_GRPC_ADDR = "127.0.0.1";
      ZO_COMPACT_DATA_RETENTION_DAYS = lib.mkDefault "90";
      ZO_TELEMETRY = "false";
    };

    script = ''
      set -euo pipefail
      ZO_HTTP_ADDR="$(${lib.getExe pkgs.tailscale} ip -4)"
      test -n "$ZO_HTTP_ADDR"
      export ZO_HTTP_ADDR
      exec ${lib.getExe pkgs.openobserve}
    '';

    serviceConfig = {
      DynamicUser = true;
      StateDirectory = "openobserve";
      StateDirectoryMode = "0700";
      WorkingDirectory = "/var/lib/openobserve";
      EnvironmentFile = config.clan.core.vars.generators.openobserve.files.environment.path;
      Restart = "on-failure";
      RestartSec = "10s";
      TimeoutStopSec = "120s";
      UMask = "0077";
      NoNewPrivileges = true;
      PrivateTmp = true;
      PrivateDevices = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      RestrictSUIDSGID = true;
      RestrictAddressFamilies = [
        "AF_UNIX"
        "AF_INET"
        "AF_INET6"
      ];
    };
  };
}
