{
  clan.core.vars.generators.kanidm = {
    prompts = {
      admin-password = {
        type = "hidden";
        persist = true;
      };
      idm-admin-password = {
        type = "hidden";
        persist = true;
      };
      mail-sender-config = {
        description = "Kanidm mail sender configuration (TOML)";
        type = "multiline-hidden";
        persist = true;
      };
    };
    files = {
      admin-password = {
        owner = "kanidm";
        group = "kanidm";
        mode = "0400";
      };
      idm-admin-password = {
        owner = "kanidm";
        group = "kanidm";
        mode = "0400";
      };
      mail-sender-config = {
        owner = "kanidm";
        group = "kanidm";
        mode = "0400";
      };
    };
  };
}
