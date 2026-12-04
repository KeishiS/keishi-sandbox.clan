{ pkgs, ... }:
{
  environment.systemPackages = with pkgs; [
    (git.override { withLibsecret = true; })
    git-crypt
    nano
    ghostty.terminfo
    kitty.terminfo
    alacritty.terminfo
    wezterm.terminfo
    lsof
    wget
    nixfmt
    tmux
    gcc
    gfortran
    gnumake
    cmake
    glibc
    zlib
    zip
    unzip
    gptfdisk
    colordiff
    pinentry-curses
    home-manager
    pkg-config # for common library directory path, e.g., openssl
    yubikey-manager
    yubikey-personalization # for using `ykchalresp`
    sops

    ps
    bat
    eza
    fd
    jq
    ripgrep

    openblas
  ];
}
