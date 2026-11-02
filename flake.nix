{
  inputs = {
    nixpkgs.follows = "clan-core/nixpkgs";

    clan-core.url = "https://git.clan.lol/clan/clan-core/archive/26.05.tar.gz";

    # Vaultwardenのセキュリティ修正版を、Clan側の固定とは独立して更新。
    nixpkgs-vaultwarden.url = "github:NixOS/nixpkgs/nixos-26.05";

    # Hyprlandのportalを、Clan側の固定とは独立して更新。
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    {
      self,
      clan-core,
      nixpkgs,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      clan = clan-core.lib.clan {
        inherit self;
        imports = [ ./clan.nix ];
        specialArgs = { inherit inputs; };
      };
    in
    {
      inherit (clan.config) nixosConfigurations nixosModules clanInternals;
      clan = clan.config;

      formatter.${system} = pkgs.nixfmt-tree;

      checks.${system}.observability = import ./machines/nixos-keishis-calc-serv/observability/test.nix {
        inherit pkgs;
      };

      devShells.${system}.default = pkgs.mkShell {
        packages = [
          clan-core.packages.${system}.clan-cli
          pkgs.cargo-make
          pkgs.shfmt
          pkgs.shellcheck
        ];
      };
    };
}
