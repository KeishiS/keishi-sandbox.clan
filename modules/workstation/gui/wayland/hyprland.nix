{
  programs.hyprland.enable = true;
  programs.hyprland.withUWSM = true;

  # Hyprlock 本体と Hypridle は Home Manager で管理し、認証だけを NixOS で設定。
  security.pam.services.hyprlock = { };

  xdg.portal.config.hyprland = {
    default = [
      "hyprland"
      "gtk"
    ];
    "org.freedesktop.impl.portal.FileChooser" = [ "gtk" ];
    "org.freedesktop.impl.portal.ScreenCast" = [ "hyprland" ];
    "org.freedesktop.impl.portal.Screenshot" = [ "hyprland" ];
  };
}
