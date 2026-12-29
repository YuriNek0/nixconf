{
  inputs,
  lib,
  ...
}:
{
  # From https://github.com/QiroNT/nixconf.
  flake.modules.features.lanzaboote =
    { pkgs, ... }:
    {
      imports = [ inputs.lanzaboote.nixosModules.lanzaboote ];

      boot = {
        # secure boot, see lzbt & arch docs for setup
        loader = {
          efi.canTouchEfiVariables = lib.mkForce false;
          systemd-boot.enable = lib.mkForce false;
        };

        lanzaboote = {
          enable = true;
          pkiBundle = "/var/lib/sbctl";
          autoGenerateKeys.enable = true;
          autoEnrollKeys.enable = true;
        };

      };

      environment.systemPackages = [ pkgs.sbctl ];
    };
}
