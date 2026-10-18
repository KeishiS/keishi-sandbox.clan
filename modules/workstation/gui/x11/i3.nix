{ pkgs, ... }:
{
  services.xserver = {
    enable = true;
    # greetd から、ログインしたユーザの権限で Xorg を起動。
    displayManager.startx.enable = true;
    windowManager.i3 = {
      enable = true;
      # バーとランチャーは Home Manager で管理。
      extraPackages = [ ];
    };
  };

  programs.i3lock.enable = true;
  xdg.portal.config.i3.default = [ "gtk" ];
  environment.systemPackages = [ pkgs.xclip ];
}
