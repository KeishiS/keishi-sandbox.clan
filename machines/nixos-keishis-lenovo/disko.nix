let
  osDisk = "/dev/disk/by-id/nvme-eui.002538a901b5aa54";
in
{
  disko.devices = {
    disk.main = {
      type = "disk";
      device = osDisk;
      content = {
        type = "gpt";
        partitions.ESP = {
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "umask=0077" ];
            extraArgs = [
              "-n"
              "BOOT"
            ];
          };
        };
        partitions.Swap = {
          size = "16G";
          type = "8200";
          content = {
            type = "swap";
            randomEncryption = true;
          };
        };
        partitions.root = {
          size = "100%";
          type = "8300";
          content = {
            type = "filesystem";
            format = "ext4";
            mountpoint = "/";
          };
        };
      };
    };
  };
}
