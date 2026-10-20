{
  disko.devices = {
    disk.main = {
      type = "disk";
      device = "/dev/disk/by-id/nvme-eui.0025384651b2d6eb";
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          # 既存の PARTLABEL disk-main-luks を維持。内容は LUKS ではなく LVM。
          luks = {
            size = "100%";
            content = {
              type = "lvm_pv";
              vg = "pool";
            };
          };
        };
      };
    };

    lvm_vg.pool = {
      type = "lvm_vg";
      lvs = {
        swap = {
          size = "16G";
          content = {
            type = "swap";
            randomEncryption = true;
          };
        };
        root = {
          size = "100%FREE";
          content = {
            type = "luks";
            name = "unlocked";
            # disko で作成・解除するときは対話入力。通常の更新では鍵を変更しない。
            askPassword = true;
            enrollFido2 = false;
            extraFormatArgs = [
              "--type"
              "luks2"
              "--cipher"
              "aes-xts-plain64"
              "--key-size"
              "512"
              "--sector-size"
              "512"
            ];
            settings = {
              allowDiscards = true;
              crypttabExtraOpts = [ "fido2-device=auto" ];
            };
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
              mountOptions = [ "noatime" ];
            };
          };
        };
      };
    };
  };
}
