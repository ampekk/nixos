{
  description = "NixOS configuration for Lenovo Legion (hostname: legion)";

  inputs = {
    # Current stable at creation time (2026-12-24, verified on nixos.org).
    # Pin recorded in flake.lock; upgrade deliberately (see README.md).
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  };

  outputs =
    { nixpkgs, ... }:
    {
      nixosConfigurations.legion = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          ./configuration.nix
        ];
      };
    };
}
