{
  config,
  lib,
  pkgs,
  unstable,
  t3code,
  ...
}: let
  t3codeVersion = "0.1.12-nightly.20261124.5209";

  t3code-unwrapped = unstable.stdenv.mkDerivation {
    pname = "t3code-unwrapped";
    version = t3codeVersion;

    src = t3code;
    sourceRoot = "t3-${t3codeVersion}-linux-x64";
    unpackCmd = "tar -xzf $curSrc";

    nativeBuildInputs = lib.optionals unstable.stdenv.hostPlatform.isLinux [
      unstable.autoPatchelfHook
    ];
    buildInputs = lib.optionals unstable.stdenv.hostPlatform.isLinux [
      unstable.stdenv.cc.cc.lib
    ];

    dontStrip = true;
    dontConfigure = true;
    dontBuild = true;
    autoPatchelfIgnoreMissingDeps = true;

    installPhase = ''
      runHook preInstall
      mkdir -p $out/libexec $out/bin
      cp -R . $out/libexec/t3code
      chmod +x $out/libexec/t3code/t3
      ln -s ../libexec/t3code/t3 $out/bin/t3
      runHook postInstall
    '';

    meta = {
      description = "T3 Code CLI (prebuilt upstream release)";
      homepage = "https://t3.codes";
      changelog = "https://github.com/pingdotgg/t3code/releases/tag/v${t3codeVersion}";
      license = lib.licenses.mit;
      mainProgram = "t3";
      platforms = ["x86_64-linux"];
    };
  };

  # bump: curl -fsSL https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/linux_amd64.json
  antigravityCliVersion = "1.5.16-5250855658717184";
  antigravityCli = unstable.stdenv.mkDerivation {
    pname = "antigravity-cli";
    version = antigravityCliVersion;

    src = unstable.fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/${antigravityCliVersion}/linux-x64/cli_linux_x64.tar.gz";
      hash = "sha256-m9qyNNBrrRphviMhByZS6wa+eLr/Gsv65HMx2loJCrw=";
    };

    nativeBuildInputs = [unstable.autoPatchelfHook];
    buildInputs = [unstable.stdenv.cc.cc.lib];

    dontStrip = true;
    dontConfigure = true;
    dontBuild = true;

    sourceRoot = ".";

    installPhase = ''
      runHook preInstall
      mkdir -p $out/bin
      install -Dm755 antigravity $out/bin/agy
      runHook postInstall
    '';

    meta = {
      description = "Google Antigravity CLI (agy)";
      homepage = "https://antigravity.google";
      license = lib.licenses.unfree;
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];
      mainProgram = "agy";
      platforms = ["x86_64-linux"];
    };
  };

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
  home.packages = [t3code-wrapped antigravityCli];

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
