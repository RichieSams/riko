{ config, lib, pkgs, ... }:

let
  selectedServices = config.riko.services;
  availableServices = [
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
  enabled = name: builtins.elem name selectedServices;
  quadlets = [ "homelab.network" ] ++ map (name: "${name}.container") selectedServices;
  appConfigs = {
    alertmanager = "alertmanager.yaml";
    haproxy = "haproxy.cfg";
    vmagent = "scrape-config.yaml";
    vmalert = "alert-rules.yaml";
  };
  exporterUnit = name:
    let
      path = "prometheus-${name}-exporter.service.d/restart.conf";
    in
    pkgs.writeTextDir "lib/systemd/system/${path}"
      (builtins.readFile (../unit_files/systemd + "/${path}"));
in
{
  options.riko.services = lib.mkOption {
    type = lib.types.listOf (lib.types.enum availableServices);
    default = [ ];
    description = "Rootful Quadlet services to install and start at boot (Certbot uses a timer).";
  };

  config = lib.mkMerge [
    {
      systemd.packages =
        lib.optional config.services.prometheus.exporters.node.enable (exporterUnit "node")
        ++ lib.optional config.services.prometheus.exporters.smartctl.enable (exporterUnit "smartctl");
    }
    (lib.mkIf (selectedServices != [ ]) {
      assertions = [
        {
          assertion = !(lib.any (name: name != "vmalert") selectedServices)
            || (config.fileSystems."/mnt/pangaea".enable or false);
          message = "Riko's storage-backed Quadlets require a declared /mnt/pangaea filesystem.";
        }
        {
          assertion = !(enabled "vmagent") || enabled "victoriametrics";
          message = "Riko vmagent requires the victoriametrics Quadlet.";
        }
        {
          assertion = !(enabled "vmalert") || (enabled "victoriametrics" && enabled "alertmanager");
          message = "Riko vmalert requires the victoriametrics and alertmanager Quadlets.";
        }
      ];

      virtualisation.podman.enable = true;

      environment.etc = lib.listToAttrs (map (unit: {
        name = "containers/systemd/${unit}";
        value.source = ../unit_files/quadlet + "/${unit}";
      }) quadlets) // lib.mapAttrs' (_: file: {
        name = "riko/${file}";
        value.source = ../config + "/${file}";
      }) (lib.filterAttrs (name: _: enabled name) appConfigs) // lib.optionalAttrs (enabled "certbot") {
        "riko/certbot-deploy.sh".source = ../scripts/certbot-deploy.sh;
      };

      systemd.timers.certbot = lib.mkIf (enabled "certbot") {
        description = "Renew TLS certificates";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "hourly";
          Persistent = true;
        };
      };
    })
  ];
}
