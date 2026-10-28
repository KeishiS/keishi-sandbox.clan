{
  config,
  lib,
  pkgs,
  ...
}:
let
  machineName = config.clan.core.settings.machine.name;
  placeholder =
    config.sops.placeholder."vars/private-hosts/entries"
      or (throw "Execute `clan vars generate ${machineName} --generator private-hosts`");
in
{
  clan.core.vars.generators.private-hosts = {
    share = false;
    prompts.entries = {
      description = "/etc/hostsに追加する行（IPアドレス ホスト名）";
      type = "multiline-hidden";
      persist = true;
    };
    files.entries = {
      secret = true;
      owner = "root";
      group = "root";
      mode = "0400";
    };
  };

  sops.templates.private-hosts = {
    owner = "root";
    group = "root";
    # 通常の名前解決に使うため、結合後のhostsは一般ユーザーにも公開。
    mode = "0644";
    # ストアには通常のhostsと置換用文字列だけを置き、復号時に追加行を埋め込む。
    file = pkgs.concatText "hosts-template" (
      config.networking.hostFiles
      ++ [
        (pkgs.writeText "private-hosts-placeholder" "\n${placeholder}\n")
      ]
    );
  };

  environment.etc.hosts.source = lib.mkForce config.sops.templates.private-hosts.path;
}
