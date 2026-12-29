{ config, lib, pkgs, ... }:

let
  notify = pkgs.writeShellScript "mdadm-notify" ''
    exec ${pkgs.util-linux}/bin/logger --priority daemon.warning --tag mdadm -- "$@"
  '';
in
{
  options.riko.pangaea.enable = lib.mkEnableOption "assembly and mounting of the existing Pangaea array";

  config = lib.mkIf config.riko.pangaea.enable {
    boot.swraid = {
      enable = true;
      mdadmConf = ''
        ARRAY /dev/md0 metadata=1.2 UUID=57eab1e4:9d44b327:f2705895:20ffdf09
        PROGRAM ${notify}
      '';
    };

    fileSystems."/mnt/pangaea" = {
      device = "/dev/disk/by-uuid/e70b2b3b-54f5-48b2-8018-64744858b823";
      fsType = "ext4";
      options = [ "nofail" "x-systemd.device-timeout=30s" ];
      noCheck = true;
    };
  };
}
