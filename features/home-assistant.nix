_: {
  flake.modules.features.home-assistant =
    { lib, pkgs, ... }:
    {
      services.home-assistant = {
        enable = true;
        configDir = "/opt/home-assistant";
        extraComponents = [
          # normal UI integrations
          "adguard"
          "switchbot"
          "seventeentrack"
          "bluetooth"
          "accuweather"
          "met"

          # Apple-related; choose what you actually need
          "icloud" # Apple iCloud account / device tracker
          "homekit" # expose HA entities to Apple Home
          "homekit_controller" # import HomeKit devices into HA
          "weatherkit" # Apple WeatherKit; needs Apple Developer account
          "apple_tv"

          # Thread / Matter
          "otbr"
          "thread"
          "matter"

          # usually useful basics
          "default_config"
          "zeroconf"
          "isal"

          "google_translate"
          "tts"

          "upnp"
          "unifi"
          "unifiprotect"

          "broadlink"

          "firefly_iii"

          "brother"
          "xiaomi_ble"
          "ipp"
        ];

        extraPackages =
          ps: with ps; [
            setuptools
            packaging
          ];

        config = lib.mkForce null;
      };

      networking.firewall = {
        allowedUDPPortRanges = [
          {
            from = 32768;
            to = 60999;
          }
        ];

        allowedTCPPortRanges = [
          {
            from = 32768;
            to = 60999;
          }
        ];
      };
    };
}
