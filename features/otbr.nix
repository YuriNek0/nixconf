# After importing this module, set services.openthread-border-router.backboneInterfaces
# and radio in host's nix file.
_: {
  flake.modules.features.otbr =
    {
      config,
      lib,
      ...
    }:
    {
      boot.kernelModules = [
        "tun"
        "ip6_tables"
        "ip6table_filter"
        "ip6table_mangle"
        "ip6table_raw"
        "ip_set"
        "ip_set_hash_net"
        "xt_set"
      ];

      boot.kernel.sysctl = {
        "net.ipv6.conf.all.accept_ra" = 2;
        "net.ipv6.conf.default.accept_ra" = 2;
      };

      networking.firewall = {
        allowedTCPPorts = [
          5353
          5540
          5541
          5683
          5684
        ];
        allowedUDPPorts = [
          5353
          5540
          5541
          5683
          5684
        ];
      };

      networking.networkmanager.unmanaged = [
        "interface-name:wpan0"
      ];

      services.avahi.openFirewall = true;
      services.openthread-border-router = {
        enable = true;
        rest = {
          listenPort = 8081;
        };
        web = {
          enable = true;
          listenPort = 8082;
        };
        interfaceName = "wpan0";
      };
      services.matterjs-server = {
        enable = true;
      };
      systemd.services.matterjs-server = {
        before = [ "home-assistant.service" ];
        serviceConfig = {
          StateDirectory = lib.mkForce "matter-server";
          ExecStart = lib.mkForce (
            lib.escapeShellArgs (
              [
                (lib.getExe config.services.matterjs-server.package)
                "--storage-path=%S/matter-server"
                "--listen-address=${config.services.matterjs-server.listenAddress}"
                "--port=${toString config.services.matterjs-server.port}"
                "--production-mode"
              ]
              ++ config.services.matterjs-server.extraArgs
            )
          );
        };
      };
    };
}
