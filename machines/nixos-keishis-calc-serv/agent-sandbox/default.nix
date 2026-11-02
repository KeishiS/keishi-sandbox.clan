{
  config,
  lib,
  pkgs,
  ...
}:
let
  sandboxRoot = "/sandbox";
  runtimeInputs = [
    pkgs.bashInteractive
    pkgs.bubblewrap
    pkgs.coreutils
    pkgs.findutils
    pkgs.git
    pkgs.glibc.bin
    pkgs.util-linux
    config.nix.package
  ];
  prepare = pkgs.writeShellApplication {
    name = "agent-sandbox-prepare";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.glibc.bin
      pkgs.util-linux
    ];
    runtimeEnv.AGENT_SANDBOX_ROOT = sandboxRoot;
    text = builtins.readFile ./prepare.sh;
  };
  sandbox = pkgs.writeShellApplication {
    name = "agent-sandbox";
    inherit runtimeInputs;
    runtimeEnv = {
      AGENT_SANDBOX_ROOT = sandboxRoot;
      AGENT_SANDBOX_BASH = "${pkgs.bashInteractive}/bin/bash";
      AGENT_SANDBOX_ENV = "${pkgs.coreutils}/bin/env";
      AGENT_SANDBOX_CACERT = config.environment.etc."ssl/certs/ca-certificates.crt".source;
      AGENT_SANDBOX_CODEX_CONFIG = config.environment.etc."codex/config.toml".source;
      AGENT_SANDBOX_CLAUDE_CONFIG = config.environment.etc."claude-code/managed-settings.json".source;
      AGENT_SANDBOX_RUNTIME_PATH = lib.makeBinPath runtimeInputs;
      AGENT_SANDBOX_NIX_LD = lib.optionalString config.programs.nix-ld.enable "${config.programs.nix-ld.package}/libexec/nix-ld";
    };
    text = builtins.readFile ./agent-sandbox.sh;
  };
  homeSwitch = pkgs.writeShellApplication {
    name = "agent-home-switch";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.util-linux
      config.nix.package
      pkgs.home-manager
    ];
    runtimeEnv.AGENT_SANDBOX_ROOT = sandboxRoot;
    text = builtins.readFile ./home-switch.sh;
  };
in
{
  environment.systemPackages = [
    prepare
    sandbox
    homeSwitch
  ];
  # ホスト全体をビルドせず、各コマンドを個別にビルド・検証できるようにする。
  system.build.agent-sandbox = sandbox;
  system.build.agent-sandbox-prepare = prepare;
  system.build.agent-home-switch = homeSwitch;

  # 端末のジョブ制御を維持しつつ、従来のTIOCSTIによる端末への入力注入を禁止する。
  boot.kernel.sysctl."dev.tty.legacy_tiocsti" = 0;
  systemd.tmpfiles.rules = map (path: "d ${path} 0711 root root -") [
    sandboxRoot
    "${sandboxRoot}/by-uid"
    "${sandboxRoot}/projects"
    "${sandboxRoot}/sessions"
  ];
  assertions = [
    {
      assertion = builtins.hasAttr sandboxRoot config.fileSystems;
      message = "agent-sandbox requires ${sandboxRoot} to be a configured filesystem";
    }
  ];
}
