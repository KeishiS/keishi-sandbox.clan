{
  config,
  lib,
  pkgs,
  ...
}:
let
  generators = config.clan.core.vars.generators;
  secretPath = name: generators."observability-${name}".files.secret.path;
  victoriaLogsPort = 9428;
  grafanaPort = 3000;
  ingestUser = "ingest";
  grafanaSecret = {
    owner = "grafana";
    group = "grafana";
    mode = "0400";
  };
  secretGenerator = restartUnits: {
    runtimeInputs = [ pkgs.openssl ];
    files.secret = grafanaSecret // {
      inherit restartUnits;
    };
    script = ''
      set -euo pipefail
      openssl rand -hex 32 > "$out/secret"
    '';
  };

  dashboards = pkgs.linkFarm "grafana-dashboards" [
    {
      name = "agent-activity.json";
      path = pkgs.writeText "agent-activity.json" (
        builtins.toJSON (import ./dashboard.nix { inherit lib; })
      );
    }
  ];
in
{
  # 送信用パスワードの更新時に、Grafanaの永続暗号鍵を再生成しない。
  clan.core.vars.generators = {
    observability-admin-password = secretGenerator [ "grafana.service" ];
    observability-secret-key = secretGenerator [ "grafana.service" ];
    observability-ingest-password = secretGenerator [
      "grafana.service"
      "victorialogs.service"
    ];
  };

  # どちらもワイルドカードで待ち受け、到達範囲はtailscale0だけを開けるファイアウォールで制限する。
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
    victoriaLogsPort
    grafanaPort
  ];

  services.victorialogs = {
    enable = true;
    listenAddress = ":${toString victoriaLogsPort}";
    basicAuthUsername = ingestUser;
    basicAuthPasswordFile = secretPath "ingest-password";
    extraOptions = lib.mkDefault [
      "-retentionPeriod=90d"
      # 本文のないOTLPレコードに定型文を入れない。
      "-defaultMsgValue="
    ];
  };

  services.grafana = {
    enable = true;
    declarativePlugins = [ pkgs.grafanaPlugins.victoriametrics-logs-datasource ];
    settings = {
      server = {
        http_addr = "0.0.0.0";
        http_port = grafanaPort;
      };
      security = {
        admin_password = "$__file{${secretPath "admin-password"}}";
        secret_key = "$__file{${secretPath "secret-key"}}";
      };
      analytics = {
        reporting_enabled = false;
        check_for_updates = false;
        check_for_plugin_updates = false;
      };
    };
    provision = {
      enable = true;
      datasources.settings.datasources = [
        {
          name = "VictoriaLogs";
          uid = "victorialogs";
          type = "victoriametrics-logs-datasource";
          access = "proxy";
          url = "http://127.0.0.1:${toString victoriaLogsPort}";
          isDefault = true;
          editable = false;
          basicAuth = true;
          basicAuthUser = ingestUser;
          secureJsonData.basicAuthPassword = "$__file{${secretPath "ingest-password"}}";
        }
      ];
      dashboards.settings.providers = [
        {
          name = "repository";
          options.path = dashboards;
        }
      ];
    };
  };
}
