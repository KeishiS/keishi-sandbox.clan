{ pkgs, ... }:
{
  time.timeZone = "Asia/Tokyo";

  console = {
    earlySetup = true;
    keyMap = "jp106";
    packages = with pkgs; [ spleen ];
    font = "${pkgs.spleen}/share/consolefonts/spleen-16x32.psfu";
  };

  services.xserver.xkb = {
    layout = "jp";
    model = "jp106";
  };

  i18n = {
    defaultLocale = "en_US.UTF-8";
    supportedLocales = [
      "en_US.UTF-8/UTF-8"
      "ja_JP.UTF-8/UTF-8"
    ];
  };
}
