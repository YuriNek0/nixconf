{ inputs, self, ... }:
{
  flake.modules.hosts.sherbet =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      homeAssistantHost = "ha.sherbet.lan";
      argononeLogLevel = 4; # WARNING
      argononeSettings = {
        fanTemp0 = 55;
        fanSpeed0 = 10;
        fanTemp1 = 60;
        fanSpeed1 = 55;
        fanTemp2 = 65;
        fanSpeed2 = 100;
        hysteresis = 3;
      };
      argononePackage =
        (pkgs.callPackage (inputs.argononed + "/OS/nixos/pkg.nix") {
          logLevel = argononeLogLevel;
        }).overrideAttrs
          (old: {
            # Resolve the CPU sensor and SoC GPIO controller at service startup;
            # mainline does not guarantee hwmon0 or gpiochip0 enumeration order.
            postPatch = (old.postPatch or "") + ''
              substituteInPlace src/argononed.c src/argonone_config.c \
                --replace-fail '/dev/gpiochip0' '/run/argononed/gpiochip'
              substituteInPlace src/argononed.c \
                --replace-fail '"/sys/class/hwmon/hwmon%d/temp1_input", Configuration.extra.flags.SET_HWMON_NUM' \
                               '"/run/argononed/cpu-temperature"'
              substituteInPlace src/argonone_config.c \
                --replace-fail '/sys/class/hwmon/hwmon0/temp1_input' '/run/argononed/cpu-temperature' \
                --replace-fail '/sys/class/hwmon/hwmon1/temp1_input' '/run/argononed/cpu-temperature' \
                --replace-fail '"Using /sys/class/hwmon/hwmon%d/temp1_input", conf->extra.flags.SET_HWMON_NUM' \
                               '"Using /run/argononed/cpu-temperature"'
            '';
          });
      argononeFanConfig = lib.concatStringsSep " " (
        map toString (
          with argononeSettings;
          [
            fanSpeed0
            fanSpeed1
            fanSpeed2
            fanTemp0
            fanTemp1
            fanTemp2
            hysteresis
          ]
        )
      );
      users = self.lib.getHostUsers self.modules.users [
        "yuri"
        "deployer"
      ];
      inherit (users) yuri deployer;
    in
    {
      nixpkgs.hostPlatform = lib.mkForce "aarch64-linux";

      imports =
        (with self.modules.features; [
          raspberry-pi-4-mainline
          home-manager
          sshd
          network
          nginx
          protonmail-bridge
          no-root-passwd
          home-assistant
          otbr

          # Ram Optimisation
          earlyoom
          zram

          # I2C
          i2c

          # Sudo Agent
          rssh

          misc
        ])
        ++ (with self.modules.profiles; [
          base
          server
        ])
        ++ (with yuri.profiles; [
          base
        ])
        ++ (with deployer.profiles; [
          base
        ]);

      networking.hostName = "Yuri-Sherbet";

      # Run Bridge as yuri at boot and after logout.
      users.users.yuri.linger = true;
      users.users.yuri.extraGroups = [
        "gpio"
        "dialout"
      ];
      systemd.user.services.protonmail-bridge.unitConfig.ConditionUser = "yuri";

      time.timeZone = "Australia/Sydney";
      i18n.defaultLocale = "en_AU.UTF-8";

      i18n.extraLocaleSettings = {
        LC_ADDRESS = "en_AU.UTF-8";
        LC_IDENTIFICATION = "en_AU.UTF-8";
        LC_MEASUREMENT = "en_AU.UTF-8";
        LC_MONETARY = "en_AU.UTF-8";
        LC_NAME = "en_AU.UTF-8";
        LC_NUMERIC = "en_AU.UTF-8";
        LC_PAPER = "en_AU.UTF-8";
        LC_TELEPHONE = "en_AU.UTF-8";
        LC_TIME = "en_AU.UTF-8";
      };

      system.stateVersion = "26.11";

      boot.loader = {
        grub.enable = false;
        generic-extlinux-compatible = {
          enable = true;
          configurationLimit = 3;
          # Raspberry Pi U-Boot reads extlinux from the root filesystem's
          # /boot directory. Keep the firmware partition off /boot so
          # nixos-rebuild updates the booted generation instead of the FAT
          # firmware partition.
          mirroredBoots = [ { path = "/boot"; } ];
        };
      };

      fileSystems = {
        "/" = {
          device = "/dev/disk/by-label/NIXOS_SD";
          fsType = "ext4";
          options = [ "noatime" ];
        };

        "/boot/firmware" = {
          device = "/dev/disk/by-label/FIRMWARE";
          fsType = "vfat";
          options = [
            "fmask=0077"
            "dmask=0077"
          ];
        };
      };

      # argononed daemon defaults (fan curve: 10%@55°C, 55%@60°C, 100%@65°C, hysteresis 3°C)
      environment.systemPackages = [ argononePackage ];

      hardware.deviceTree.overlays = [
        {
          name = "argonone-mainline";
          dtsText = ''
            /dts-v1/;
            /plugin/;
            / {
              compatible = "raspberrypi,4-model-b";
              fragment@0 {
                target-path = "/";
                __overlay__ {
                  argonone {
                    label = "argonone";
                    argonone-cfg = /bits/ 8 <${argononeFanConfig}>;
                    argonone-ver = [00 01 00];
                    argonone-conf = "/etc/argononed.conf";
                    // I2C bus 1, USE_SYSFS temperature flag; power button enabled.
                    argonone-extra = [01 04];
                  };
                };
              };
              fragment@1 {
                target = <&gpio>;
                __overlay__ {
                  pinctrl-names = "default";
                  pinctrl-0 = <&argonone_button_pins>;
                  argonone_button_pins: argonone-button-pins {
                    brcm,pins = <4>;
                    brcm,function = <0>;
                    brcm,pull = <1>;
                  };
                };
              };
            };
          '';
        }
      ];

      systemd = {
        services.argononed = {
          enable = true;
          wants = [ "systemd-udev-settle.service" ];
          after = [
            "systemd-modules-load.service"
            "systemd-udev-settle.service"
          ];
          wantedBy = [ "multi-user.target" ];
          description = "Argon ONE Fan and Button Daemon Service";

          preStart = ''
            while read -r chip label _; do
              if [ "$label" = '[pinctrl-bcm2711]' ]; then
                ln -sfn "/dev/''${chip##*/}" /run/argononed/gpiochip
              fi
            done < <(${pkgs.libgpiod}/bin/gpiodetect)
            for zone in /sys/class/thermal/thermal_zone*; do
              if [ -r "$zone/type" ] && [ "$(< "$zone/type")" = cpu-thermal ]; then
                ln -sfn "$zone/temp" /run/argononed/cpu-temperature
              fi
            done
            test -c /run/argononed/gpiochip
            test -r /run/argononed/cpu-temperature
            test -c /dev/i2c-1
          '';

          serviceConfig = {
            Type = "forking";
            ExecStart = "${argononePackage}/sbin/argononed";
            PIDFile = "/run/argononed.pid";
            RuntimeDirectory = "argononed";
            Restart = "on-failure";
          };
        };

        # Clear the previous rfkill/NetworkManager radio state left by disable-wifi.
        services.enable-wifi-on-boot = {
          description = "Enable Raspberry Pi Wi-Fi";
          wants = [ "NetworkManager.service" ];
          after = [
            "NetworkManager.service"
            "systemd-rfkill.service"
          ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.networkmanager}/bin/nmcli radio wifi on";
            RemainAfterExit = true;
          };
        };

        shutdown.argonone = "${argononePackage}/lib/systemd/system-shutdown/argonone-shutdown";
      };

      services.logrotate.settings.argononed = {
        files = toString /var/log/argononed.log;
        rotate = 2;
        frequency = "daily";
        create = "660 root root";
        missingok = true;
        notifempty = true;
        compress = true;
        delaycompress = true;
      };

      networking.firewall.allowedTCPPorts = [
        22
        53
        443

        # Apple Homekit integration
        21064
      ];
      networking.firewall.allowedUDPPorts = [
        53
      ];

      services = {
        home-assistant.config.http = {
          use_x_forwarded_for = true;
          trusted_proxies = [
            "127.0.0.1"
            "::1"
          ];
        };

        openthread-border-router = {
          radio.device = "/dev/serial/by-path/platform-fd500000.pcie-pci-0000:01:00.0-usbv2-0:1.4:1.0";
          backboneInterfaces = [ "end0" ];
        };

        # Match the old NixOS matter-server vendor ID when migrating its fabric,
        # and use the same LAN interface as the Thread border router for discovery.
        matterjs-server.extraArgs = [
          "--vendorid=4939"
          "--primary-interface=end0"
        ];

        nginx.virtualHosts = {
          _ = {
            default = true;
            addSSL = true;
            locations."/" = {
              proxyPass = "http://127.0.0.1:8123";
              proxyWebsockets = true;
            };
            sslCertificate = "/var/lib/secrets/nginx.crt";
            sslCertificateKey = "/var/lib/secrets/nginx.key";
          };

          ${homeAssistantHost} = {
            addSSL = true;
            locations."/" = {
              proxyPass = "http://127.0.0.1:8123";
              proxyWebsockets = true;
            };
            sslCertificate = "/var/lib/secrets/nginx.crt";
            sslCertificateKey = "/var/lib/secrets/nginx.key";
          };
        };
      };

      nix = {
        settings = {
          max-jobs = 2;
          cores = 2;
        };
      };

      security.lockKernelModules = true;
    };
}
