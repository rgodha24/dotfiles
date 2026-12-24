# Internet usage logging: `traffic` shows it per app, `vnstat` per interface.
{pkgs, ...}: let
  python = "${pkgs.python3}/bin/python3 -I ${./traffic.py}";
in {
  # Totals as the network card sees them, LAN included.
  services.vnstat.enable = true;

  environment.systemPackages = [
    (pkgs.writeShellScriptBin "traffic" ''exec ${python} "$@"'')
  ];

  systemd.services.traffic-log = {
    description = "log internet traffic per app";
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      ExecStart = "${python} record ${pkgs.bpftrace}/bin/bpftrace -q -f json ${./traffic.bt}";
      Restart = "on-failure";
      RestartSec = 30;
      # Lists which hosts were contacted, so only wheel can read it.
      Group = "wheel";
      StateDirectory = "traffic";
      StateDirectoryMode = "0750";
      UMask = "0027";
      ProtectSystem = "strict";
      PrivateTmp = true; # bpftrace needs a writable /tmp
      NoNewPrivileges = true;
      Nice = 10;
    };
  };
}
