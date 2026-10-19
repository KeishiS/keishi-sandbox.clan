{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  vaultwardenPackage =
    inputs.nixpkgs-vaultwarden.legacyPackages.${pkgs.stdenv.hostPlatform.system}.vaultwarden;
in
{
  clan.core.vars.generators.vaultwarden.prompts.environment = {
    description = "Vaultwardenの秘密情報を含む環境変数ファイル（旧vwEnv）";
    type = "multiline-hidden";
    persist = true;
  };

  services.vaultwarden = {
    enable = true;
    package = vaultwardenPackage;
    webVaultPackage = vaultwardenPackage.webvault;
    domain = "key.keishi-sandbox.mytunnel.org";
    environmentFile = config.clan.core.vars.generators.vaultwarden.files.environment.path;
    backupDir = "/storage/vaultwarden/backup";
    config = {
      # Caddyからのみ接続。旧n100のプロキシから8000番へは接続させない。
      ROCKET_ADDRESS = "127.0.0.1";
      ROCKET_PORT = 8000;
      IP_HEADER = "X-Forwarded-For";

      SIGNUPS_ALLOWED = false;
      INVITATIONS_ALLOWED = true;
      SIGNUPS_VERIFY = true;

      SSO_ENABLED = true;
      SSO_ONLY = false;
      SSO_SIGNUPS_MATCH_EMAIL = true;
      SSO_AUTHORITY = "https://id.sandi05.com/oauth2/openid/vaultwarden";
      SSO_SCOPES = "email profile";
      SSO_PKCE = true;
      SSO_CLIENT_ID = "vaultwarden";

      PUSH_ENABLED = true;
      SMTP_HOST = "smtp.resend.com";
      SMTP_PORT = 465;
      SMTP_SECURITY = "force_tls";
      SMTP_USERNAME = "resend";
      SMTP_FROM = "noreply@mail.sandi05.com";
      SMTP_FROM_NAME = "vaultwarden";
    };
  };

  assertions = [
    {
      assertion = lib.versionAtLeast vaultwardenPackage.version "1.37.4";
      message = "Vaultwardenには1.37.4以降のセキュリティ修正版を使用してください。";
    }
  ];

  # 既存データとNFS上のバックアップの所有者を維持。
  users.users.vaultwarden.uid = 951;
  users.groups.vaultwarden.gid = 951;

  # 起動時は実行せず、標準の毎日23時のタイマーで実行。
  # NFSを確実にマウントしてから書き込み、ローカルへの誤保存を防ぐ。
  systemd.services.backup-vaultwarden = {
    wantedBy = lib.mkForce [ ];
    unitConfig = {
      RequiresMountsFor = [ config.services.vaultwarden.backupDir ];
      ConditionPathExists = "/var/lib/vaultwarden/db.sqlite3";
    };
  };
}
