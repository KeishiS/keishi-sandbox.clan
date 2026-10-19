{ config, ... }:
let
  secrets = config.clan.core.vars.generators.kanidm.files;
in
{
  # アプリ固有の秘密情報。従来の登録先kanidm/*を維持。
  clan.core.vars.generators.kanidm = {
    prompts = {
      marginalis-client-secret = {
        type = "hidden";
        persist = true;
      };
      renkan-client-secret = {
        type = "hidden";
        persist = true;
      };
    };
    files = {
      marginalis-client-secret = {
        owner = "kanidm";
        group = "kanidm";
        mode = "0400";
      };
      renkan-client-secret = {
        owner = "kanidm";
        group = "kanidm";
        mode = "0400";
      };
    };
  };

  services.kanidm.provision = {
    extraJsonFile = ./groups.json;
    groups = {
      server-users.overwriteMembers = false;
      idm_people_self_mail_write = {
        members = [ "server-users" ];
        overwriteMembers = false;
      };
    };
    systems.oauth2 = {
      vaultwarden = {
        displayName = "Vaultwarden";
        originUrl = "https://key.keishi-sandbox.mytunnel.org/identity/connect/oidc-signin";
        originLanding = "https://key.keishi-sandbox.mytunnel.org/#/sso";
        preferShortUsername = true;
        scopeMaps.server-users = [
          "openid"
          "email"
          "profile"
        ];
      };
      nextcloud = {
        displayName = "Nextcloud";
        originUrl = "https://storage.sandi05.com/apps/user_oidc/code";
        originLanding = "https://storage.sandi05.com";
        preferShortUsername = true;
        scopeMaps.server-users = [
          "openid"
          "email"
          "profile"
          "groups_name"
        ];
      };
      marginalis = {
        displayName = "Marginalis";
        originUrl = "https://marginalis.sandi05.com/auth/oidc/callback";
        originLanding = "https://marginalis.sandi05.com";
        basicSecretFile = secrets.marginalis-client-secret.path;
        preferShortUsername = true;
        scopeMaps.server-users = [
          "openid"
          "profile"
          "email"
          "groups_name"
        ];
      };
      renkan = {
        displayName = "Renkan";
        originUrl = "https://renkan.sandi05.com/auth/oidc/callback";
        originLanding = "https://renkan.sandi05.com/";
        basicSecretFile = secrets.renkan-client-secret.path;
        preferShortUsername = true;
        scopeMaps.server-users = [
          "openid"
          "profile"
          "email"
          "groups_name"
        ];
        claimMaps.groups = {
          joinType = "array";
          valuesByGroup.server-users = [ "server-users" ];
        };
      };
    };
  };
}
