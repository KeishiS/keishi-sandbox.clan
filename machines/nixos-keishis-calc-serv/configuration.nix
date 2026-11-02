{ config, pkgs, ... }:
let
  telemetryAddress =
    config.sops.placeholder."vars/observability-endpoint/address"
      or (throw "Execute `clan vars generate nixos-keishis-calc-serv --generator observability-endpoint`");
in
{
  imports = [
    ./storage.nix
    ./observability
    ../../modules/workstation/desktop
    ../../modules/services/private-hosts.nix
    ./agent-sandbox
  ];

  clan.core.vars.generators.observability-endpoint = {
    prompts.address = {
      description = "OTel送信先（ホスト名またはIPv4アドレス:ポート。http://とパスは含めない）";
      type = "hidden";
      persist = true;
    };
    files.address = {
      secret = true;
      owner = "root";
      group = "root";
      mode = "0400";
    };
  };

  sops.templates.agent-otel-codex = {
    owner = "root";
    group = "root";
    mode = "0644";
    content = ''
      [otel]
      environment = "calc-serv"
      log_user_prompt = true
      log_agent_responses = true

      [otel.exporter.otlp-http]
      endpoint = "http://${telemetryAddress}/insert/opentelemetry/v1/logs?_stream_fields=agent,host&extra_fields=agent=codex,host=calc-serv"
      protocol = "binary"
    '';
  };
  sops.templates.agent-otel-claude = {
    owner = "root";
    group = "root";
    mode = "0644";
    content = builtins.toJSON {
      env = {
        CLAUDE_CODE_ENABLE_TELEMETRY = "1";
        OTEL_LOGS_EXPORTER = "otlp";
        OTEL_METRICS_EXPORTER = "none";
        OTEL_TRACES_EXPORTER = "none";
        OTEL_EXPORTER_OTLP_LOGS_PROTOCOL = "http/protobuf";
        OTEL_EXPORTER_OTLP_LOGS_ENDPOINT = "http://${telemetryAddress}/insert/opentelemetry/v1/logs?_stream_fields=agent,host&extra_fields=agent=claude-code,host=calc-serv";
        OTEL_LOG_USER_PROMPTS = "1";
        OTEL_LOG_TOOL_DETAILS = "1";
        OTEL_LOG_ASSISTANT_RESPONSES = "1";
      };
    };
  };
  environment.etc = {
    "codex/config.toml".source = config.sops.templates.agent-otel-codex.path;
    "claude-code/managed-settings.json".source = config.sops.templates.agent-otel-claude.path;
  };

  boot.kernelPackages = pkgs.linuxPackages_latest;
  hardware.graphics.extraPackages = [ pkgs.rocmPackages.clr.icd ];

  environment.systemPackages = with pkgs; [
    clinfo
    pciutils
    rocmPackages.rocminfo
    rocmPackages.rocm-smi
  ];

  services.tailscale = {
    enable = true;
    openFirewall = true;
    extraSetFlags = [ "--accept-dns=false" ];
  };

  virtualisation.incus.enable = true;

  services.kanidm.unix.settings.kanidm.map_group = [
    {
      local = "incus";
      "with" = "server-users";
    }
  ];

  users.users.keishis = {
    uid = 1000;
    extraGroups = [
      "video"
      "render"
      "incus-admin"
    ];
  };

  # Incusで作成するllmbr0から、ホストへのDNS・DHCPを許可。
  networking.firewall.interfaces.llmbr0 = {
    allowedTCPPorts = [ 53 ];
    allowedUDPPorts = [
      53
      67
    ];
  };

  system.stateVersion = "26.05";
}
