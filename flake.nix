# Maintainer: Dorian Luyet (@DurianTheWAV), with linux/nix/package.nix.
{
  description = "SAN: Sandroid lives at the top of your screen and keeps an eye on your AI coding agents";

  # Try it:          nix run github:icksannugrahaa/san
  # On NixOS, add the flake to your inputs and san.nixosModules.default to your
  # modules, then in configuration.nix:
  #   programs.san.enable = true;
  #   programs.san.desktopShortcut = true;   # optional: launcher on the desktop
  # Through the overlay instead, allow it in your own nixpkgs config, since the
  # artwork is not free (see meta.license in linux/nix/package.nix):
  #   nixpkgs.overlays = [ inputs.san.overlays.default ];
  #   nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "san";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;

      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      forAllSystems =
        f:
        lib.genAttrs systems (
          system:
          f (
            import nixpkgs {
              inherit system;
              # Only for this package: building it for yourself is what its
              # license allows.
              config.allowUnfreePredicate = pkg: lib.getName pkg == "san";
            }
          )
        );
    in
    {
      packages = forAllSystems (pkgs: {
        san = pkgs.callPackage ./linux/nix/package.nix { };
        default = self.packages.${pkgs.stdenv.hostPlatform.system}.san;
      });

      # `programs.san.enable = true;` (see linux/nix/nixos-module.nix).
      nixosModules.default = import ./linux/nix/nixos-module.nix self;

      overlays.default = final: prev: {
        san = final.callPackage ./linux/nix/package.nix { };
      };

      # The toolchain and libraries to work on the Linux app: `nix develop`, then
      # `cd windows && npm ci && npm run tauri dev`.
      devShells = forAllSystems (
        pkgs:
        let
          san = self.packages.${pkgs.stdenv.hostPlatform.system}.san;
        in
        {
          default = pkgs.mkShell {
            inputsFrom = [ san ];
            SHERPA_ONNX_LIB_DIR = "${san.sherpaOnnxStatic}/lib";
          };
        }
      );

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
