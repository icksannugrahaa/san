# Maintainer: Dorian Luyet (@DurianTheWAV)
#
# NixOS module, exposed by the flake as nixosModules.default:
#
#   programs.san.enable = true;            # installs SAN
#   programs.san.desktopShortcut = true;   # and puts its launcher on the desktop
#
# The package comes from the flake itself, so no unfree setting is needed on your side.
self:
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.san;
in
{
  options.programs.san = {
    enable = lib.mkEnableOption "SAN, Sandroid at the top of your screen watching your AI coding agents";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
      defaultText = lib.literalExpression "san.packages.\${pkgs.stdenv.hostPlatform.system}.default";
      description = ''
        The SAN package. The default is built by SAN's flake, which allows its
        unfree artwork for this package only.
      '';
    };

    desktopShortcut = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Put a SAN launcher on each user's desktop (the folder `xdg-user-dir DESKTOP`
        names, such as ~/Desktop or ~/Bureau) at every graphical login. While this is on,
        a launcher you delete comes back at the next login; turning it off leaves the
        last copy in place.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];

    # The launcher holds no store path (Exec=san, Icon=san), so a copy keeps
    # working across updates. Executable, so Plasma and Xfce trust it.
    systemd.user.services.san-desktop-shortcut = lib.mkIf cfg.desktopShortcut {
      description = "SAN launcher on the desktop";
      wantedBy = [ "graphical-session.target" ];
      serviceConfig.Type = "oneshot";
      script = ''
        desktop=$(${pkgs.xdg-user-dirs}/bin/xdg-user-dir DESKTOP)
        # xdg-user-dir answers $HOME when no desktop folder is set: leave home alone.
        if [ -n "$desktop" ] && [ "$desktop" != "$HOME" ]; then
          install -Dm755 ${cfg.package}/share/applications/SAN.desktop "$desktop/SAN.desktop"
        fi
      '';
    };
  };
}
