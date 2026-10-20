{
  services.fprintd.enable = true;

  security.pam.services = {
    login.fprintAuth = true;
    greetd.fprintAuth = true;
    sudo.fprintAuth = true;
    sudo-i.fprintAuth = true;
    hyprlock.fprintAuth = true;
    i3lock.fprintAuth = true;
    polkit-1.fprintAuth = true;
    sshd.fprintAuth = false;
  };
}
