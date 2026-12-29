{
  description = "Riko NixOS migration foundation";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { nixpkgs, ... }: {
    nixosConfigurations = {
      riko = nixpkgs.lib.nixosSystem {
        modules = [ ./hosts/riko/configuration.nix ];
      };
    };
  };
}
