{ lib, pkgs, ... }:
let
  # 26.11 チャンネルに認証情報の漏えい対策版が届くまで、公式配布物を使う。
  docker-sbx =
    if lib.versionOlder pkgs.docker-sbx.version "0.55.0" then
      pkgs.docker-sbx.overrideAttrs (
        final: prev: {
          version = "0.55.0";
          src = pkgs.fetchurl {
            url = "https://github.com/docker/sbx-releases/releases/download/v${final.version}/DockerSandboxes-linux-amd64.tar.gz";
            hash = "sha256-grpQDg2hwTm87wd/FqMYQOBLGaDinjLeULD8jlX87AQ=";
          };
        }
      )
    else
      pkgs.docker-sbx;
in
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
  hardware.uinput.enable = true;
  users.users.keishis.extraGroups = [
    "kvm"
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

  nixpkgs.config.allowUnfreePackages = [ "docker-sbx" ];
  environment.systemPackages = with pkgs; [
    distrobox
    docker-sbx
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
