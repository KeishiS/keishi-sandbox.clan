{ lib, ... }:
{
  _class = "clan.service";
  manifest.name = "kanidm";
  manifest.description = "Kanidmの認証サーバー・クライアント・HTTPS中継";
  manifest.categories = [ "System" ];
  manifest.readme = ''
    serverは認証サーバー、clientはOS認証、proxyはCaddyの中継を設定します。
    1インスタンスにserverとproxyをそれぞれ1台指定し、各端末では1インスタンスを利用します。
    公開ドメイン・サーバー接続先はserver、公開入口の接続先はproxyで指定します。
    ホーム作成は保存先端末のclient.createHomeで指定し、NFSは別途設定します。
    証明書は共通のDynu・ZeroSSL設定を利用します。Caddy全体の設定は端末側で管理します。
    グループ・OAuth2の定義はserverのextraModulesで追加します。
    秘密情報は従来のkanidm/*・acme-dynu/*・acme-zerossl/*を利用します。
  '';

  imports = [
    ./server.nix
    ./client.nix
    ./proxy.nix
  ];

  # 複数の役割を持つ端末でも、名前解決と共通パッケージは一度だけ設定。
  perMachine =
    { instances, ... }:
    let
      instanceList = lib.attrValues instances;
      instance =
        if builtins.length instanceList == 1 then
          builtins.head instanceList
        else
          throw "1台の端末に設定できるKanidmインスタンスは1つです。";
      endpoints = import ./endpoints.nix {
        inherit lib;
        inherit (instance) roles;
      };
    in
    {
      nixosModule =
        { pkgs, ... }:
        {
          services.kanidm.package = lib.mkDefault pkgs.kanidm_1_12;
          networking.hosts.${endpoints.proxy.address} = [ endpoints.server.domain ];
        };
    };
}
