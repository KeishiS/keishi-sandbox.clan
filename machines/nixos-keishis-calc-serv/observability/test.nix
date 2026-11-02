{ pkgs }:
pkgs.testers.runNixOSTest {
  name = "observability";

  nodes = {
    server =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      {
        imports = [ ./default.nix ];
        # Clanを実行せず、生成済みファイルの場所だけを試験用に与える。
        options.clan.core.vars.generators = lib.mkOption {
          type = lib.types.attrsOf lib.types.anything;
        };
        config = {
          clan.core.vars.generators =
            lib.genAttrs
              [
                "observability-admin-password"
                "observability-secret-key"
                "observability-ingest-password"
              ]
              (name: {
                files.secret.path = "/run/${name}";
              });
          systemd.services.test-credentials = {
            before = [
              "grafana.service"
              "victorialogs.service"
            ];
            requiredBy = [
              "grafana.service"
              "victorialogs.service"
            ];
            serviceConfig.Type = "oneshot";
            script =
              lib.concatMapStringsSep "\n"
                (
                  name:
                  let
                    file = config.clan.core.vars.generators.${name}.files.secret;
                  in
                  ''
                    install -m ${file.mode} -o ${file.owner} -g ${file.group} \
                      ${pkgs.writeText "test-password" "test-only-${name}"} ${file.path}
                  ''
                )
                [
                  "observability-admin-password"
                  "observability-secret-key"
                  "observability-ingest-password"
                ];
          };
          networking.nftables.enable = true;
          virtualisation.vlans = [
            1
            2
          ];
          virtualisation.memorySize = 3072;
          fonts.packages = [ pkgs.noto-fonts-cjk-sans ];
          environment.systemPackages = [
            pkgs.curl
            (pkgs.python3.withPackages (p: [ p.playwright ]))
            pkgs.chromium
          ];
        };
      };
    client = { pkgs, ... }: {
      virtualisation.vlans = [
        1
        2
      ];
      environment.systemPackages = [ pkgs.curl ];
    };
  };

  testScript = ''
    start_all()
    server.wait_for_unit("grafana.service")
    server.wait_for_unit("victorialogs.service")
    server.wait_for_open_port(3000)
    server.wait_for_open_port(9428)
    client.wait_for_unit("network.target")

    with subtest("LAN is blocked; permitted interface accepts HTTP"):
        lan_address = server.succeed("ip -4 -o addr show eth1 | awk '{print $4}' | cut -d/ -f1").strip()
        for port in [3000, 9428]:
            client.fail(f"curl --connect-timeout 2 --max-time 3 http://{lan_address}:{port}/")
        # VPN自体を再現する試験ではない。独立した第2ネットワークをtailscale0に改名する。
        server.succeed("ip link set eth2 down; ip link set eth2 name tailscale0; ip link set tailscale0 up")
        address = server.succeed("ip -4 -o addr show tailscale0 | awk '{print $4}' | cut -d/ -f1").strip()
        for port in [3000, 9428]:
            client.succeed(f"curl --connect-timeout 2 --max-time 3 http://{address}:{port}/")
        for port in [3000, 9428]:
            client.fail(f"curl --connect-timeout 2 --max-time 3 http://{lan_address}:{port}/")

    with subtest("OTLP, classification, identifiers, authentication, and Grafana queries"):
        server.succeed("python3 ${./tests/integration.py}")

    with subtest("Browser tables, colors, and variable interpolation"):
        try:
            server.succeed("python3 ${./tests/browser.py}")
        finally:
            if server.execute("test -f /tmp/agent-activity.png")[0] == 0:
                server.copy_from_vm("/tmp/agent-activity.png")
            if server.execute("test -f /tmp/daily-tokens.png")[0] == 0:
                server.copy_from_vm("/tmp/daily-tokens.png")
            if server.execute("test -f /tmp/explore-detail.png")[0] == 0:
                server.copy_from_vm("/tmp/explore-detail.png")

    with subtest("Provisioning and logs survive restart without duplicate dashboards"):
        server.succeed("systemctl restart victorialogs grafana")
        server.wait_for_open_port(3000)
        server.wait_for_open_port(9428)
        server.succeed("python3 ${./tests/integration.py} --verify-existing")
  '';
}
