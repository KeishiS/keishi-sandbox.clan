{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    # Clan CLI は Clan 26.05 が固定する Nixpkgs でビルドする。
    clan-core.url = "https://git.clan.lol/clan/clan-core/archive/26.05.tar.gz";
    # 26.11 で廃止された initrd 設定を生成しない disko を使う。
    clan-core.inputs.disko.url = "github:nix-community/disko";
    clan-core.inputs.disko.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      clan-core,
      nixpkgs,
      ...
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      clan = clan-core.lib.clan {
        inherit self;
        imports = [ ./clan.nix ];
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
        shellHook = ''
          # エージェントのログ収集用パスワード
          if [ -r "$HOME/.config/agent-telemetry/ingest-password" ]; then
            otel_ingest_password=$(< "$HOME/.config/agent-telemetry/ingest-password")
            otel_ingest_auth=$(
              printf 'ingest:%s' "$otel_ingest_password" |
                ${pkgs.coreutils}/bin/base64 |
                ${pkgs.coreutils}/bin/tr -d '\n'
            )
            export OTEL_EXPORTER_OTLP_LOGS_HEADERS="Authorization=Basic $otel_ingest_auth"
            unset otel_ingest_password otel_ingest_auth
          fi
        '';
      };
    };
}
