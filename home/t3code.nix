{
  config,
  lib,
  pkgs,
  unstable,
  agents,
  system,
  ...
}: let
  t3code-unwrapped = agents.packages.${system}.t3code;

  runtimePackages = [
    pkgs.git
    pkgs.gh
  ];

  t3code-wrapped = unstable.symlinkJoin {
    pname = "t3code";
    inherit (t3code-unwrapped) version meta;
    paths = [t3code-unwrapped];
    nativeBuildInputs = [unstable.makeBinaryWrapper];
    postBuild = ''
      rm $out/bin/t3
      makeBinaryWrapper $out/libexec/t3code/t3 $out/bin/t3 \
        --prefix PATH : "${config.home.homeDirectory}/.nix-profile/bin:${lib.makeBinPath runtimePackages}"
    '';
    passthru.unwrapped = t3code-unwrapped;
  };

  t3Home = "${config.home.homeDirectory}/.t3";
in {
  home.packages = [t3code-wrapped agents.packages.${system}.agy];

  xdg.configFile."systemd/user/app-t3code-agents.slice.d/io.conf" = lib.mkIf pkgs.stdenv.isLinux {
    text = ''
      [Slice]
      IOReadBandwidthMax=/dev/nvme0n1 300M
    '';
  };

  systemd.user.startServices = "sd-switch";

  systemd.user.services.t3code = {
    Unit = {
      Description = "T3 Code server";
      After = ["network-online.target"];
      StartLimitIntervalSec = 300;
      StartLimitBurst = 5;
    };
    Service = {
      Type = "simple";
      WorkingDirectory = "%h";
      Environment = [
        "T3CODE_HOME=${t3Home}"
        "T3_BOOT_SERVICE_UNIT=t3code.service"
      ];
      ExecStart = "${t3code-wrapped}/bin/t3 serve";
      KillMode = "mixed";
      OOMPolicy = "continue";
      Restart = "always";
      RestartSec = 5;
    };
    Install.WantedBy = ["default.target"];
  };
}
