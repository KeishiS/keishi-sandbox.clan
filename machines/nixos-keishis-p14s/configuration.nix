{ pkgs, ... }:
{
  imports = [
    ../../modules/workstation/laptop
    ./fingerprint.nix
    ./virtual-camera.nix
    ../../modules/services/private-hosts.nix
  ];

  boot.kernelPackages = pkgs.linuxPackages_latest;

  networking.networkmanager.wifi = {
    macAddress = "stable";
    powersave = false;
  };
  services.libinput.enable = true;
  services.fwupd.enable = true;

  hardware.keyboard.qmk.enable = true;
  # InklucentでAndroidタブレットからのペン入力を仮想入力として生成。
  hardware.uinput.enable = true;
  users.users.keishis.extraGroups = [
    "plugdev"
    "uinput"
  ];

  virtualisation.podman = {
    enable = true;
    dockerCompat = true;
    defaultNetwork.settings.dns_enabled = true;
  };
  programs.virt-manager.enable = true;

  services.tailscale = {
    enable = true;
    openFirewall = true;
    extraSetFlags = [ "--accept-dns=false" ];
  };

  environment.systemPackages = with pkgs; [
    distrobox
    pciutils
    podman-compose
    qmk
    remmina
    usbutils
  ];

  systemd.sleep.settings.Sleep = {
    AllowHibernation = false;
    AllowHybridSleep = false;
    AllowSuspendThenHibernate = false;
  };

  system.stateVersion = "26.05";
}
