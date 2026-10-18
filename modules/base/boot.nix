{ ... }:
{
  boot.initrd.systemd.enable = true;

  boot.loader = {
    systemd-boot.enable = true;
    efi.canTouchEfiVariables = true;
  };

  boot.tmp.cleanOnBoot = true;
}
