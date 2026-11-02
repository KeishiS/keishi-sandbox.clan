{ pkgs, ... }:
{
  imports = [
    ./storage.nix
    ./openobserve.nix
    ../../modules/workstation/desktop
    ../../modules/services/private-hosts.nix
    ./agent-sandbox
  ];

  boot.kernelPackages = pkgs.linuxPackages_latest;
  hardware.graphics.extraPackages = [ pkgs.rocmPackages.clr.icd ];

  environment.systemPackages = with pkgs; [
    clinfo
    pciutils
    rocmPackages.rocminfo
    rocmPackages.rocm-smi
  ];

  services.tailscale = {
    enable = true;
    openFirewall = true;
    extraSetFlags = [ "--accept-dns=false" ];
  };

  virtualisation.incus.enable = true;

  services.kanidm.unix.settings.kanidm.map_group = [
    {
      local = "incus";
      "with" = "server-users";
    }
  ];

  users.users.keishis = {
    uid = 1000;
    extraGroups = [
      "video"
      "render"
      "incus-admin"
    ];
  };

  # Incusで作成するllmbr0から、ホストへのDNS・DHCPを許可。
  networking.firewall.interfaces.llmbr0 = {
    allowedTCPPorts = [ 53 ];
    allowedUDPPorts = [
      53
      67
    ];
  };

  system.stateVersion = "26.05";
}
