# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running 'nixos-help').
{
  config,
  options,
  pkgs,
  unstable,
  home-manager,
  ...
}: {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./traffic
  ];

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  boot.kernelPackages = pkgs.linuxPackages;

  # nix flakes
  nix.settings.experimental-features = ["nix-command" "flakes"];
  # cachix stuff
  nix.settings.trusted-users = ["root" "rgodha"];

  nix.settings.substituters = [
    "https://cache.nixos.org"
    "https://cache.nixos-cuda.org"
    "https://pi.cachix.org"
    "https://nix-community.cachix.org"
  ];
  nix.settings.trusted-public-keys = [
    "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
    "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    "pi.cachix.org-1:lGeoGJaZ5ZDabuRzkcD5EBTNnDM4HJ1vqeOxlWk1Flk="
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
  ];

  networking.hostName = "nixos"; # Define your hostname.
  # networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Enable networking
  networking.networkmanager.enable = true;
  networking.enableIPv6 = false;
  networking.interfaces.enp13s0f3u1c2 = {
    useDHCP = false;
    ipv4.addresses = [
      {
        address = "10.42.0.1";
        prefixLength = 24;
      }
    ];
  };
  networking.firewall.trustedInterfaces = ["enp13s0f3u1c2"];
  networking.nat = {
    enable = true;
    externalInterface = "enp9s0";
    internalInterfaces = ["enp13s0f3u1c2"];
    enableIPv6 = false;
  };

  networking.resolvconf.useLocalResolver = true;
  services.resolved = {
    enable = true;
    dnssec = "false";
    dnsovertls = "false";
    fallbackDns = ["1.1.1.1" "8.8.8.8"];
  };

  services.dnsmasq = {
    enable = true;
    settings = {
      interface = ["enp13s0f3u1c2"];
      bind-dynamic = true;
      listen-address = ["10.42.0.1"];
      dhcp-range = ["10.42.0.100,10.42.0.200,255.255.255.0,12h"];
      dhcp-option = [
        "option:router,10.42.0.1"
        "option:dns-server,1.1.1.1,8.8.8.8"
      ];
      server = ["1.1.1.1" "8.8.8.8"];
    };
  };
  systemd.network.wait-online.ignoredInterfaces = ["enp13s0f3u1c2"];

  # Set your time zone.
  time.timeZone = "America/New_York";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  # Define a user account. Don't forget to set a password with 'passwd'.
  users.users.rgodha = {
    isNormalUser = true;
    description = "Rohan Godha";
    extraGroups = ["networkmanager" "wheel" "docker" "adbusers" "dialout"];
    packages = with pkgs; [git];
    shell = pkgs.fish;
    # keep user services (t3code) running after logout / at boot
    linger = true;
  };

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages =
    (with pkgs; [
      neovim
      wget
      curl
      gcc
      openssl
      stdenv.cc.cc.lib
      adwaita-qt
      adwaita-qt6
      xorg.xauth
      xorg.xhost
      xorg.xclock
      xorg.xeyes
      tailscale
      unstable.cudaPackages_13.cudatoolkit
      unstable.cudaPackages_13.libcublas
      unstable.cudaPackages_13.cudnn
      # tesser device host (hostd runs as a systemd service, needs these on PATH)
      xfsprogs
      nftables
      wireguard-tools
      conntrack-tools
    ])
    ++ [home-manager.packages.${pkgs.stdenv.hostPlatform.system}.home-manager];

  programs.hyprland.enable = true;
  programs.fish.enable = true;
  programs.steam.enable = true;
  programs.adb.enable = true;

  # Enable Docker
  virtualisation.docker = {
    enable = true;
    enableOnBoot = true;
  };

  hardware.nvidia-container-toolkit.enable = true;

  # /tmp is tmpfs: agent test loops (sqlite state stores) live in RAM
  # instead of hammering btrfs CoW. cold pages swap out to zram like any
  # other memory. cap is an accounting limit, not a reservation.
  boot.tmp.useTmpfs = true;
  boot.tmp.tmpfsSize = "48G"; # big headroom; over RAM+zram it spills to the swapfile

  zramSwap = {
    enable = true;
    memoryPercent = 25; # ~15G of 60G, holds ~40G+ after ~3:1 compression
  };

  # disk swap backstop: only used once zram (prio 5) is full.
  # the swapfile itself is pre-created manually (btrfs needs NOCOW + a
  # dedicated subvol), see the setup notes in this file's git history.
  swapDevices = [
    {
      device = "/swap/swapfile";
      priority = 1; # below zram's 5, so it's spill-only
    }
  ];
  services.earlyoom = {
    enable = true;
    freeMemThreshold = 5; # % free RAM before earlyoom starts killing
    freeSwapThreshold = 10;
  };

  # Global dark theme
  # SSL_*: third-party Pythons (e.g. uv) link OpenSSL with defaults that expect
  # /etc/ssl/cert.pem; NixOS only exposes the bundle under cacert. Without this,
  # urllib/requests in those interpreters fail with CERTIFICATE_VERIFY_FAILED.
  environment.variables = {
    GTK_THEME = "Adwaita:dark";
    QT_STYLE_OVERRIDE = "adwaita-dark";
    SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
    NIX_SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
  };

  qt = {
    enable = true;
    platformTheme = "gnome";
    style = "adwaita-dark";
  };

  services.dbus.packages = with pkgs; [dconf];
  programs.dconf.enable = true;

  # Display manager for graphical login
  services.displayManager.sddm.enable = true;
  services.displayManager.sddm.wayland.enable = true;
  # Weston (the greeter) grabs the first DRM card, the amdgpu iGPU, which has
  # nothing plugged in, so it exits instantly and the screen stays black.
  # Point it at the NVIDIA card; --drm-device wants a sysname, not a path.
  services.displayManager.sddm.wayland.compositorCommand = let
    default = options.services.displayManager.sddm.wayland.compositorCommand.default;
  in
    toString (pkgs.writeShellScript "sddm-weston-nvidia" ''
      exec ${default} --drm-device="$(basename "$(readlink -f /dev/dri/nvidia-card)")" "$@"
    '');
  services.displayManager.defaultSession = "hyprland";
  # The HDMI TV drops hotplug for a moment while it re-syncs to a new mode;
  # the SDDM greeter crashes when it sees zero outputs, Hyprland copes fine.
  services.displayManager.autoLogin = {
    enable = true;
    user = "rgodha";
  };

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      X11Forwarding = true;
      X11UseLocalhost = true;
    };
  };

  networking.firewall.allowedTCPPorts = [3000 8000];
  networking.firewall.extraCommands = ''
    iptables -t mangle -A INPUT -p tcp --tcp-flags SYN,RST SYN -i tailscale0 -j TCPMSS --set-mss 1100
    iptables -t mangle -A OUTPUT -p tcp --tcp-flags SYN,RST SYN -o tailscale0 -j TCPMSS --set-mss 1100
  '';
  networking.firewall.extraStopCommands = ''
    iptables -t mangle -D INPUT -p tcp --tcp-flags SYN,RST SYN -i tailscale0 -j TCPMSS --set-mss 1100 2>/dev/null || true
    iptables -t mangle -D OUTPUT -p tcp --tcp-flags SYN,RST SYN -o tailscale0 -j TCPMSS --set-mss 1100 2>/dev/null || true
  '';

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        Enable = "Source,Sink,Media,Socket";
        Experimental = true; # Needed for some LE features
      };
    };
  };
  services.blueman.enable = true;
  hardware.xpadneo.enable = true; # Xbox controllers over Bluetooth
  boot.blacklistedKernelModules = ["hid_microsoft"]; # otherwise it grabs the controller before xpadneo
  boot.extraModprobeConfig = "options btusb enable_autosuspend=0"; # keep the onboard MT7922 BT radio awake; autosuspend is a common cause of controller drops
  security.polkit.enable = true;

  hardware.graphics.enable = true; #opengl
  services.xserver.videoDrivers = ["nvidia"];
  hardware.nvidia = {
    modesetting.enable = true;
    open = true; # recommended for 5060ti
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.mkDriver {
      version = "595.58.03";
      sha256_64bit = "sha256-jA1Plnt5MsSrVxQnKu6BAzkrCnAskq+lVRdtNiBYKfk=";
      sha256_aarch64 = "sha256-hzzIKY1Te8QkCBWR+H5k1FB/HK1UgGhai6cl3wEaPT8=";
      openSha256 = "sha256-6LvJyT0cMXGS290Dh8hd9rc+nYZqBzDIlItOFk8S4n8=";
      settingsSha256 = "sha256-2vLF5Evl2D6tRQJo0uUyY3tpWqjvJQ0/Rpxan3NOD3c=";
      persistencedSha256 = "sha256-AtjM/ml/ngZil8DMYNH+P111ohuk9mWw5t4z7CHjPWw=";
    };
  };

  # Stable, colon-free alias for the NVIDIA dGPU. /dev/dri/cardN renumbers
  # across boots and aquamarine splits AQ_DRM_DEVICES on ':' so the by-path
  # symlink can't be used. hyprland.conf points at /dev/dri/nvidia-card.
  services.udev.extraRules = ''
    SUBSYSTEM=="drm", KERNEL=="card[0-9]|card[0-9][0-9]", ATTRS{vendor}=="0x10de", SYMLINK+="dri/nvidia-card"
  '';

  # expose CUDA/driver libs to unpatched binaries (uv, pip, etc.) via nix-ld
  programs.nix-ld.libraries = with pkgs; [
    stdenv.cc.cc.lib
    zlib
    libGL
    config.hardware.nvidia.package

    nss
    nspr
    glib
    at-spi2-core
    dbus
    expat
    libgbm
    libxkbcommon
    alsa-lib
    systemd # libudev
    xorg.libX11
    xorg.libxcb
    xorg.libXcomposite
    xorg.libXdamage
    xorg.libXext
    xorg.libXfixes
    xorg.libXrandr
  ];

  services.tailscale = {
    enable = true;
    extraUpFlags = ["--accept-dns=false"];
  };

  systemd.services.tailscale-serve-cliproxyapi = {
    description = "tailscale serve for cliproxyapi";
    after = ["tailscaled.service"];
    wants = ["tailscaled.service"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.tailscale}/bin/tailscale serve --bg --https=8317 http://127.0.0.1:8317";
      ExecStop = "${pkgs.tailscale}/bin/tailscale serve --https=8317 off";
      Restart = "on-failure";
      RestartSec = 10;
    };
  };

  systemd.services.tailscale-serve-claude-status = {
    description = "tailscale serve for the claude quota dashboard";
    after = ["tailscaled.service"];
    wants = ["tailscaled.service"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.tailscale}/bin/tailscale serve --bg --https=8319 http://127.0.0.1:8319";
      ExecStop = "${pkgs.tailscale}/bin/tailscale serve --https=8319 off";
      Restart = "on-failure";
      RestartSec = 10;
    };
  };

  # XDG portal for screen sharing and file dialogs
  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-hyprland
      xdg-desktop-portal-gtk
    ];
  };

  fonts.packages = with pkgs; [
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-emoji
    liberation_ttf
    fira-code
    fira-code-symbols
    intel-one-mono
    nerd-fonts.fira-code
    nerd-fonts.intone-mono
  ];

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It's perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "25.05"; # Did you read the comment?
}
