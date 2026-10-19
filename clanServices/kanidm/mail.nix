{ config, ... }:
{
  systemd.services.kanidm-mail-sender = {
    description = "Kanidm mail sender";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [
      "network-online.target"
      "kanidm.service"
    ];
    requires = [ "kanidm.service" ];
    serviceConfig = {
      ExecStart = "${config.services.kanidm.package}/bin/kanidm-mail-sender -c /etc/kanidm/config -m ${config.clan.core.vars.generators.kanidm.files.mail-sender-config.path}";
      User = "kanidm";
      Group = "kanidm";
      Restart = "on-failure";
      RestartSec = "10s";
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      RestrictAddressFamilies = [
        "AF_INET"
        "AF_INET6"
        "AF_UNIX"
      ];
    };
  };
}
