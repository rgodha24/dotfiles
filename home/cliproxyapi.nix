{
  config,
  lib,
  unstable,
  ...
}: let
  version = "8.1.27";

  cliproxyapi = (unstable.buildGoModule.override {go = unstable.go_latest;}) {
    pname = "cliproxyapi";
    inherit version;

    src = unstable.fetchFromGitHub {
      owner = "router-for-me";
      repo = "CLIProxyAPI";
      rev = "v${version}";
      hash = "sha256-4nhuKLSXxOGsvG6fo2JjPFkygLrebp+VoMbThZmCE1s=";
    };
    vendorHash = "sha256-WUbMD30d1CU1KWFey8dIG0K/lO4TCObiuDJowITRwk8=";

    # https://github.com/router-for-me/CLIProxyAPI/pull/7040
    patches = [
      ./patches/cliproxyapi-soonest-reset.patch
      # Release weekly reserves in the last 4h or when all accounts reach them.
      ./patches/cliproxyapi-weekly-reserve.patch
      ./patches/cliproxyapi-tier-affinity.patch
      ./patches/cliproxyapi-session-log.patch
      ./patches/cliproxyapi-codex-quota.patch
      ./patches/cliproxyapi-codex-five-hour.patch
      ./patches/cliproxyapi-codex-fallback.patch
      ./patches/cliproxyapi-codex-rotation.patch
      ./patches/cliproxyapi-codex-overload-cooldown.patch
      ./patches/cliproxyapi-codex-bootstrap-timing.patch
      ./patches/cliproxyapi-codex-same-auth-retry.patch
      ./patches/cliproxyapi-session-admission.patch
      ./patches/cliproxyapi-codex-client-version.patch
      # Register claude-opus-5-6 in the embedded model catalog and give it the
      # same request handling as claude-opus-5-5 until upstream ships it.
      ./patches/cliproxyapi-opus-5-6.patch
    ];

    subPackages = ["cmd/server"];
    ldflags = ["-s" "-w" "-X main.Version=${version}"];

    postInstall = ''
      mv $out/bin/server $out/bin/cli-proxy-api
    '';

    meta = {
      description = "Proxy exposing Claude Code / Codex subscriptions as an API";
      homepage = "https://github.com/router-for-me/CLIProxyAPI";
      license = lib.licenses.mit;
      mainProgram = "cli-proxy-api";
      platforms = ["x86_64-linux"];
    };
  };

  cpaHome = "${config.home.homeDirectory}/.cli-proxy-api";
  secretsDir = "${cpaHome}/secrets";
  openAICompatModelsURL = "https://opencode.ai/inference/go/openai/v1/models";
  openAICompatModelsCache = "${cpaHome}/opencode-go-models.yaml";

  anthropicKeys = ["anthropic-gatech" "anthropic-gmail"];
  modelsCatalogURLs = [
    "https://raw.githubusercontent.com/router-for-me/models/refs/heads/main/models.json"
    "https://models.router-for.me/models.json"
  ];
  modelsCatalogFile = "${cpaHome}/models-catalog.json";
  apiKeyNames = ["opencode-go-key" "opencode-tesser-key" "openai-api"] ++ anthropicKeys;
  secretNames = ["management-key"] ++ apiKeyNames;

  codexOverloadErrors = [
    {
      status = 503;
      match = ["server_is_overloaded" "Our servers are currently overloaded"];
      action = "stop";
    }
  ];

  settings = {
    config-version = 8;

    server = {
      host = "127.0.0.1";
      port = 8317;
      trusted-proxies = ["127.0.0.1" "::1"];
    };

    management = {
      allow-remote = true;
      secret-key = "@management-key@";
    };

    access.api-keys = [];

    routing = {
      strategy = "soonest-reset";
      session-affinity = true;
      session-affinity-ttl = "1h";
      session-affinity-rebind-on = "quota";
      retry = {
        request-retry = 3;
        max-retry-interval = 30;
      };
      cooldown = {
        transient-error-cooldown-seconds = 10;
      };
    };

    upstream.codex = {
      stream-bootstrap-buffering = true;
      stream-bootstrap-timeout = "20s";
    };

    oauth.auth-dir = cpaHome;
    oauth.request-scoped-errors.codex = codexOverloadErrors;

    # Read the model catalog from the local file prepared below instead of the
    # remote catalog, so claude-opus-5-6 stays registered until upstream ships it.
    models.catalog = modelsCatalogFile;

    # Paid keys rank below subscriptions (priority 0).
    api-keys.claude = [
      {
        name = "anthropic-api";
        priority = -10;
        keys = [
          {api-key = "@anthropic-gatech@";} # gatech account
          {api-key = "@anthropic-gmail@";} # gmail acc
        ];
      }
    ];

    api-keys.codex = [
      {
        name = "openai-api";
        request-scoped-errors = codexOverloadErrors;
        base-url = "https://api.openai.com/v1";
        priority = -10;
        keys = [{api-key = "@openai-api@";}];
      }
    ];

    api-keys.openai-compatibility = [
      {
        name = "opencode-go";
        prefix = "go";
        base-url = "https://opencode.ai/inference/go/openai/v1";
        headers = {
          x-opencode-session = "$CPA-SESSION-ID";
          User-Agent = "$User-Agent";
        };
        keys = [
          {api-key = "@opencode-go-key@";}
          {api-key = "@opencode-tesser-key@";}
        ];
        # Filled from the upstream model list by prepare; CLIProxyAPI requires an explicit list here.
        models = [];
      }
    ];
  };

  configTemplate = (unstable.formats.yaml {}).generate "cliproxyapi.yaml" settings;

  executable = "${cliproxyapi}/bin/cli-proxy-api";

  prepare = unstable.writeShellScript "cliproxyapi-prepare" ''
    set -euo pipefail
    umask 077
    export PATH=${lib.makeBinPath [unstable.coreutils unstable.diffutils unstable.gnused]}
    cd ${cpaHome}
    tmp=$(mktemp .config.yaml.XXXXXXXX)
    modelsTmp=$(mktemp .models.XXXXXXXX)
    resolvedTmp=$(mktemp .config.resolved.XXXXXXXX)
    catalogTmp=$(mktemp .models-catalog.XXXXXXXX)
    catalogResolved=$(mktemp .models-catalog.resolved.XXXXXXXX)
    trap 'rm -f "$tmp" "$modelsTmp" "$resolvedTmp" "$catalogTmp" "$catalogResolved"' EXIT

    # Fetch the Go model list instead of pinning it in Nix. Keep the last good list if the fetch fails.
    fetched=
    for keyName in opencode-go-key opencode-tesser-key; do
      key=$(cat ${secretsDir}/"$keyName" 2>/dev/null || true)
      [ -n "$key" ] || continue
      if ${unstable.curl}/bin/curl -fsS --max-time 10 ${openAICompatModelsURL} \
          -H "Authorization: Bearer $key" |
        ${unstable.jq}/bin/jq -er '.data | map(select((.type // "chat") == "chat")) | select(length > 0) | .[] | "- name: \(.id | @json)"' > "$modelsTmp"; then
        fetched=1
        break
      fi
    done
    if [ -n "$fetched" ]; then
      cp -f "$modelsTmp" ${openAICompatModelsCache}
    elif [ -f ${openAICompatModelsCache} ]; then
      cp -f ${openAICompatModelsCache} "$modelsTmp"
    else
      : > "$modelsTmp"
    fi

    # Refresh the local model catalog: fetch the upstream remote catalog and
    # inject claude-opus-5-6 if upstream has not shipped it yet. Keep the last
    # good catalog on fetch or parse failure; an entirely missing catalog file
    # falls back to the embedded (patched) catalog in the binary.
    catalogFetched=
    for url in ${lib.concatStringsSep " " modelsCatalogURLs}; do
      if ${unstable.curl}/bin/curl -fsS --max-time 20 "$url" > "$catalogTmp"; then
        catalogFetched=1
        break
      fi
    done
    if [ -n "$catalogFetched" ]; then
      if ${unstable.jq}/bin/jq -e '
        if any(.claude[]?; .id == "claude-opus-5-6") then .
        else .claude += [{
          id: "claude-opus-5-6",
          native_capabilities: {web_search: true},
          object: "model",
          created: 1797811200,
          owned_by: "anthropic",
          type: "claude",
          display_name: "Claude Opus 5.6",
          description: "Latest premium model combining maximum intelligence with practical performance",
          context_length: 1000000,
          max_completion_tokens: 128000,
          thinking: {zero_allowed: false, dynamic_allowed: true, levels: ["low", "medium", "high", "xhigh", "max"]},
          supportedInputModalities: ["text", "image"],
          supportedOutputModalities: ["text"]
        }]
        end' "$catalogTmp" > "$catalogResolved"; then
        mv -f "$catalogResolved" ${modelsCatalogFile}
      fi
    fi

    cp ${configTemplate} "$tmp"
    if [ -f config.yaml ]; then
      serverId=$(sed -nE 's/^  server-id: ([0-9a-f-]{36})$/\1/p' config.yaml)
      if [ -n "$serverId" ]; then
        sed -i "/^server:$/a\  server-id: $serverId" "$tmp"
      fi
    fi
    for name in ${lib.concatStringsSep " " secretNames}; do
      ${unstable.replace-secret}/bin/replace-secret "@$name@" ${secretsDir}/$name "$tmp"
    done

    if [ -s "$modelsTmp" ]; then
      ${unstable.gawk}/bin/awk -v models_file="$modelsTmp" '
        /^[[:space:]]*models: \[\]$/ {
          indent = $0
          sub(/models: \[\]$/, "", indent)
          print indent "models:"
          while ((getline line < models_file) > 0) print indent "  " line
          close(models_file)
          next
        }
        { print }
      ' "$tmp" > "$resolvedTmp"
      mv -fT "$resolvedTmp" "$tmp"
    fi
    if ! cmp -s "$tmp" config.yaml; then
      mv -fT "$tmp" config.yaml
    fi

    if [ "''${1:-}" = --reload ]; then
      exit 0
    fi

    # Restore known Codex limits before the first request after a restart.
    if ${unstable.systemd}/bin/journalctl --user -u cliproxyapi.service --since '7 days ago' -o cat --no-pager \
        --grep '^codex-(weekly: [0-9]+ [0-9]+|detail: [0-9]+ (true|false) [^ ]+ [0-9]+) 100[.]0000 ' |
      ${unstable.gawk}/bin/awk '
        /^codex-weekly:/ { if ($3 > reset[$5]) reset[$5] = $3 }
        /^codex-detail:/ { if ($5 > reset[$7]) reset[$7] = $5 }
        END { for (id in reset) if (reset[id] > systime()) print reset[id], id }
      ' > "$tmp"; then
      mv -fT "$tmp" codex-limits
    fi

    for f in ${cpaHome}/*.json; do
      [ -e "$f" ] || continue
      if ${unstable.jq}/bin/jq -e '.type == "codex" and .websockets != true' "$f" >/dev/null; then
        ${unstable.jq}/bin/jq '.websockets = true' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
      fi
    done
  '';
in {
  home.packages = [cliproxyapi];

  home.activation.cliproxyapiSecrets = lib.hm.dag.entryAfter ["writeBoundary"] ''
    run mkdir -p ${secretsDir}
    run chmod 700 ${cpaHome} ${secretsDir}
    if [ ! -s ${secretsDir}/management-key ]; then
      run install -m600 /dev/null ${secretsDir}/management-key
      ${unstable.openssl}/bin/openssl rand -hex 24 > ${secretsDir}/management-key
    fi
    for name in ${lib.concatStringsSep " " apiKeyNames}; do
      if [ ! -e ${secretsDir}/$name ]; then
        run install -m600 /dev/null ${secretsDir}/$name
      fi
    done
  '';

  # Handle binary upgrades and config reloads separately.
  home.activation.cliproxyapiReload = lib.hm.dag.entryAfter ["reloadSystemd" "cliproxyapiSecrets"] ''
    proxyPid=$(${config.systemd.user.systemctlPath} --user show cliproxyapi.service -p MainPID --value 2>/dev/null || true)
    if [[ "$proxyPid" =~ ^[1-9][0-9]*$ ]]; then
      if [[ ! /proc/$proxyPid/exe -ef ${executable} ]]; then
        run ${config.systemd.user.systemctlPath} --user restart cliproxyapi.service
      else
        run ${prepare} --reload
      fi
    fi
  '';

  systemd.user.services.cliproxyapi = {
    Unit = {
      Description = "CLIProxyAPI hub";
      After = ["network-online.target"];
      X-RestartIfChanged = false;
      X-Restart-Triggers = [configTemplate];
    };
    Service = {
      Type = "simple";
      Environment = [
        "CPA_CLAUDE_SNAPSHOTS=${config.xdg.stateHome}/claude-status/snapshots.jsonl"
        "CPA_CODEX_LIMITS=${cpaHome}/codex-limits"
      ];
      WorkingDirectory = cpaHome;
      ExecStartPre = prepare;
      ExecStart = "${executable} -config ${cpaHome}/config.yaml";
      Restart = "always";
      RestartSec = 5;
    };
    Install.WantedBy = ["default.target"];
  };
}
