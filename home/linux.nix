{
  config,
  pkgs,
  unstable,
  system,
  fenixPkgs,
  ...
}: {
  home.username = "rgodha";
  home.homeDirectory = "/home/rgodha";
  home.stateVersion = "25.05";

  # Agent commands run through bash -lc, which skips interactive Fish setup.
  home.file.".bash_profile".text = ''
    case ":$PATH:" in
      *":$HOME/.tesser/bin:"*) ;;
      *) export PATH="$PATH:$HOME/.tesser/bin" ;;
    esac
  '';

  # Fonts
  fonts.fontconfig.enable = true;
  home.packages =
    (with pkgs; [
      ghostty
      xorg.xauth

      # System utilities
      wl-clipboard
      grim
      slurp
      swappy

      # Hyprland ecosystem
      waybar
      wofi
      dunst
      hyprpaper

      nvitop
      fd

      # guis
      beeper
      geekbench
      discord
      davinci-resolve

      xdg-utils
      ncspot
    ])
    ++ [fenixPkgs.stable.toolchain];

  programs.helium = {
    enable = true;
    # Hyprland rejects Chromium's wp-color-manager request ("Custom primaries
    # aren't supported") and Helium crashes on startup without this.
    flags = ["--disable-features=WaylandWpColorManagerV1"];
  };

  # Hyprland configuration
  wayland.windowManager.hyprland = {
    enable = true;
    extraConfig = builtins.readFile ../hyprland.conf;
  };

  # Waybar configuration
  programs.waybar.enable = true;
  home.file.".config/waybar/config".source = ../waybar.config.json;
  home.file.".config/waybar/style.css".source = ../waybar.styles.css;

  # Dunst notification daemon
  services.dunst = {
    enable = true;
    configFile = ../dunstrc;
  };

  # Hyprpaper wallpaper daemon
  # keep ghfs in the background: big first fetches (posthog) can pin a core.
  systemd.user.services.ghfs.Service = {
    CPUQuota = "100%";
    CPUWeight = 10;
    Nice = 19;
    IOSchedulingClass = "idle";
    MemoryMax = "1G";
    # without this a leak swaps for days (seen: 14G) and every request
    # page-faults; fail fast instead and let Restart=on-failure recover.
    MemorySwapMax = "256M";
  };

  services.hyprpaper.enable = true;
  home.file.".config/hypr/hyprpaper.conf".source = ../hyprpaper.conf;

  # Background image
  home.file."Pictures/background.jpg".source = ../background.jpg;
}
