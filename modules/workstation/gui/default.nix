{
  config,
  lib,
  pkgs,
  ...
}:
let
  # 通常の Hyprland セッションを除き、UWSM 経由と i3 だけを表示。
  sessions = pkgs.runCommand "login-sessions" { } ''
    mkdir -p $out/wayland $out/x11
    ln -s ${config.services.displayManager.sessionData.desktops}/share/wayland-sessions/hyprland-uwsm.desktop $out/wayland/
    ln -s ${config.services.displayManager.sessionData.desktops}/share/xsessions/none+i3.desktop $out/x11/
  '';

  startXSession = pkgs.writeShellScript "start-xsession" ''
    export XDG_SESSION_TYPE=x11
    export XDG_CURRENT_DESKTOP=i3
    # Xorg の引数と現在の端末の選択は、NixOS の startx に任せます。
    exec ${pkgs.xinit}/bin/startx ${config.services.displayManager.sessionData.wrapper} "$@"
  '';
in
{
  imports = [
    ./wayland/hyprland.nix
    ./x11/i3.nix
  ];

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

  # 1Password 本体と、ブラウザ連携に必要な権限付きヘルパー。
  programs._1password-gui.enable = true;
  nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "1password";

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  services.greetd = {
    enable = true;
    settings = {
      default_session = {
        # F3 でセッションを選択。未選択の場合は Hyprland を使用。
        command =
          let
            sessionCommand = lib.escapeShellArgs [
              (lib.getExe config.programs.uwsm.package)
              "start"
              "-e"
              "-D"
              "Hyprland"
              "hyprland.desktop"
            ];
          in
          lib.escapeShellArgs [
            (lib.getExe pkgs.tuigreet)
            "--time"
            "--asterisks"
            "--remember"
            "--remember-user-session"

            "--cmd" sessionCommand

            "--sessions" "${sessions}/wayland"
            "--xsessions" "${sessions}/x11"
            "--xsession-wrapper" "${startXSession}"
          ];
        # command = lib.mkDefault ''
        #   ${pkgs.tuigreet}/bin/tuigreet \
        #     --time \
        #     --asterisks \
        #     --remember \
        #     --remember-user-session \
        #     --cmd '${lib.getExe config.programs.uwsm.package} start -e -D Hyprland hyprland.desktop' \
        #     --sessions ${sessions}/wayland \
        #     --xsessions ${sessions}/x11 \
        #     --xsession-wrapper ${startXSession}
        # '';
      };
    };
  };
  security.pam.services.greetd.enableGnomeKeyring = true;

  environment.systemPackages = with pkgs; [
    wl-clipboard
    grim
    slurp
    wdisplays
    brightnessctl
  ];
}
