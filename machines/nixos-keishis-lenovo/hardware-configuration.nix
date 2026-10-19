{
  config,
  lib,
  modulesPath,
  ...
}:
{
  # このファイルと disko.nix は Clan が自動で読み込み
  # ファイルシステムと swap は disko.nix、NFS はサービス側で管理
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  boot = {
    kernelModules = [ "kvm-amd" ];
    initrd.availableKernelModules = [
      "nvme"
      "ehci_pci"
      "xhci_pci"
      "ahci"
    ];
  };

  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
