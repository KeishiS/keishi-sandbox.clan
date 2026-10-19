{ config, ... }:
{
  clan.core.vars.generators.acme-dynu = {
    share = true;
    prompts.api-key = {
      description = "Dynu DNS API Key";
      type = "hidden";
      persist = true;
    };
  };
  clan.core.vars.generators.acme-zerossl = {
    share = true;
    prompts.environment = {
      description = "ZeroSSL EAB credentials (LEGO_EAB_KID and LEGO_EAB_HMAC)";
      type = "multiline-hidden";
      persist = true;
    };
  };

  # DNS-01認証なので、証明書の取得・更新に外部からのHTTP接続は不要。
  security.acme = {
    acceptTerms = true;
    defaults = {
      email = "nobuta05@gmail.com";
      server = "https://acme.zerossl.com/v2/DV90";
      extraLegoFlags = [ "--eab" ];
      environmentFile = config.clan.core.vars.generators.acme-zerossl.files.environment.path;
      dnsProvider = "dynu";
      dnsResolver = "1.1.1.1:53";
      credentialFiles.DYNU_API_KEY_FILE = config.clan.core.vars.generators.acme-dynu.files.api-key.path;
    };
  };
}
