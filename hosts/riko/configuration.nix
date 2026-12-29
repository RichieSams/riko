{ config, lib, ... }:

let
  hardware = ./hardware-configuration.nix;
in
{
  imports = [
    ../base.nix
    ../../modules/pangaea.nix
    ../../modules/services.nix
  ] ++ lib.optional (builtins.pathExists hardware) hardware;

  networking.hostName = "riko";
  hardware.graphics.enable = true;

  riko.pangaea.enable = true;

  riko.services = [
    "alertmanager"
    "certbot"
    "ddclient"
    "grafana"
    "haproxy"
    "influxdb"
    "jellyfin"
    "nebula-sync"
    "samba"
    "victoriametrics"
    "vmagent"
    "vmalert"
  ];

  services.prometheus.exporters.node.enable = true;
  services.prometheus.exporters.smartctl.enable = true;

  assertions = [
    {
      assertion = builtins.pathExists hardware;
      message = "Generate hosts/riko/hardware-configuration.nix from the physical NixOS installer with only the new OS filesystems mounted.";
    }
    {
      assertion = config.users.users.dev.openssh.authorizedKeys.keys != [ ];
      message = "Add the physical host administrator's public SSH key to hosts/dev-ssh-keys.nix before installation.";
    }
  ];
}
