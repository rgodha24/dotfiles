{
  config,
  unstable,
  ...
}: {
  # thin codex-only relay next to cliproxyapi: same seats (its auth files), no retries or rewriting.
  # read-only on the auth files while cliproxyapi still refreshes them (refresh tokens are single-use)
  systemd.user.services.codex-proxy = {
    Unit = {
      Description = "Codex subscription relay";
      After = ["network-online.target" "cliproxyapi.service"];
      X-Restart-Triggers = [../codex-proxy/index.ts];
    };
    Service = {
      Type = "simple";
      ExecStart = "${unstable.bun}/bin/bun ${../codex-proxy/index.ts}";
      Environment = [
        "PORT=8320"
        "AUTH_DIR=${config.home.homeDirectory}/.cli-proxy-api"
      ];
      Restart = "always";
      RestartSec = 5;
    };
    Install.WantedBy = ["default.target"];
  };
}
