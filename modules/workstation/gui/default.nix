{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [ ./wayland/hyprland.nix ];

  fonts = {
    fontDir.enable = true;
    enableDefaultPackages = true;
    packages = with pkgs; [
      fira-code
      fira-code-symbols
      jetbrains-mono
      julia-mono
      noto-fonts
      noto-fonts-cjk-sans-static
      noto-fonts-cjk-serif-static
      noto-fonts-color-emoji
      source-han-code-jp
      ipaexfont
      monaspace
      moralerspace-hw
      nerd-fonts.fira-code
      nerd-fonts.jetbrains-mono
      nerd-fonts.monaspace
      nerd-fonts.noto

      vollkorn # for basic-report in typst
    ];
  };

  services.gnome.gnome-keyring.enable = true;

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;

    wireplumber.enable = true;
  };

  services.greetd = {
    enable = true;
    settings = {
      default_session = {
        command = lib.mkDefault ''
          ${pkgs.tuigreet}/bin/tuigreet \
            --time \
            --asterisks \
            --remember-session \
            --sessions ${config.services.displayManager.sessionData.desktops}/share/wayland-sessions \
            --xsessions ${config.services.displayManager.sessionData.desktops}/share/xsessions
        '';
      };
    };
  };
  security.pam.services.greetd.enableGnomeKeyring = true;

  environment.systemPackages = with pkgs; [
    swaynotificationcenter
    wofi
    wl-clipboard
    grim
    slurp
    wdisplays
    brightnessctl
    networkmanagerapplet
  ];
  programs.waybar.enable = true;
  programs.xwayland.enable = true;
}
