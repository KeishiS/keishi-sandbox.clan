{
  config,
  lib,
  pkgs,
  ...
}:
let
  secrets = config.clan.core.vars.generators.wayvnc.files;
  hyprlandSession = pkgs.writeShellScript "wayvnc-hyprland-session" ''
    case ":''${XDG_CURRENT_DESKTOP-}:" in
      *:Hyprland:*) exit 0 ;;
      *) exit 1 ;;
    esac
  '';
in
{
  environment.systemPackages = [ pkgs.wayvnc ];

  clan.core.vars.generators.wayvnc = {
    files = lib.genAttrs [ "config" "tls-key.pem" "tls-cert.pem" ] (_: {
      owner = "keishis";
      mode = "0400";
    });
    runtimeInputs = [ pkgs.openssl ];
    script = ''
      umask 077
      openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:secp384r1 -sha384 \
        -days 3650 -noenc -keyout "$out/tls-key.pem" -out "$out/tls-cert.pem" \
        -subj /CN=localhost \
        -addext 'subjectAltName=DNS:localhost,IP:127.0.0.1' \
        -addext 'basicConstraints=critical,CA:FALSE' \
        -addext 'keyUsage=critical,digitalSignature' \
        -addext 'extendedKeyUsage=serverAuth'
      cat > "$out/config" <<'EOF'
      use_relative_paths=true
      enable_auth=true
      relax_encryption=false
      username=keishis
      private_key_file=tls-key.pem
      certificate_file=tls-cert.pem
      EOF
      printf 'password=' >> "$out/config"
      openssl rand -hex 24 >> "$out/config"
    '';
  };

  # UWSMがWaylandの環境変数を登録した後に起動し、ログアウト時に停止します。
  systemd.user.services.wayvnc = {
    description = "Share the home Hyprland desktop over an SSH tunnel";
    wantedBy = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    requisite = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    unitConfig = {
      ConditionUser = "keishis";
      ConditionEnvironment = "WAYLAND_DISPLAY";
    };
    serviceConfig = {
      ExecCondition = hyprlandSession;
      # QEMUのVNCが使用する5900番との競合を避けます。
      ExecStart = "${lib.getExe pkgs.wayvnc} --config=${secrets.config.path} 127.0.0.1:15900";
      Restart = "on-failure";
      RestartSec = 3;
      UMask = "0077";
      NoNewPrivileges = true;
    };
  };
}
