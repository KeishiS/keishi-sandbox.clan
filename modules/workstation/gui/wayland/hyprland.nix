{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
{
  programs.hyprland.enable = true;
  programs.hyprland.withUWSM = true;
  programs.hyprland.portalPackage =
    inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;

  assertions = [
    {
      assertion = lib.versionAtLeast config.programs.hyprland.portalPackage.version "1.4.0";
      message = "xdg-desktop-portal-hyprlandには1.4.0以上を使用してください。";
    }
  ];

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
