{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-25.05";
    home-manager = {
      url = "github:nix-community/home-manager/release-25.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    determinate = {
      url = "https://flakehub.com/f/DeterminateSystems/determinate/*";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pkgsunstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    fenix = {
      url = "github:nix-community/fenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    ghfs = {
      url = "github:rgodha24/ghfs";
      inputs.nixpkgs.follows = "pkgsunstable";
    };
    lumen = {
      url = "github:rgodha24/lumen";
    };
    helium = {
      url = "github:oxcl/nix-flake-helium-browser";
      inputs.nixpkgs.follows = "pkgsunstable";
    };
    # agy, claude-code, codex, herdr, opencode, pi, t3code on their fastest channels, bumped hourly
    agents = {
      url = "github:rgodha24/agents.nix";
      inputs.nixpkgs.follows = "pkgsunstable";
    };
  };

  outputs = {
    nixpkgs,
    pkgsunstable,
    home-manager,
    determinate,
    fenix,
    ghfs,
    lumen,
    agents,
    helium,
    ...
  }: let
    linuxSystem = "x86_64-linux";
    darwinSystem = "aarch64-darwin";
    pkgsFor = system:
      import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };
    unstableFor = system:
      import pkgsunstable {
        inherit system;
        config.allowUnfree = true;
      };
    unstable = unstableFor linuxSystem;
    fenixPkgs = fenix.packages.${linuxSystem};
  in {
    nixosConfigurations.nixos = nixpkgs.lib.nixosSystem {
      specialArgs = {inherit unstable home-manager;};
      system = linuxSystem;
      modules = [
        determinate.nixosModules.default
        ./configuration.nix
        {
          nixpkgs.config.allowUnfree = true;

          programs.nix-ld.enable = true;
          programs.nix-ld.package = unstable.nix-ld;
        }
      ];
    };

    homeConfigurations.nixos = home-manager.lib.homeManagerConfiguration {
      pkgs = pkgsFor linuxSystem;
      extraSpecialArgs = {
        inherit unstable pkgsunstable fenixPkgs ghfs lumen agents;
        system = linuxSystem;
      };
      modules = [
        ghfs.homeManagerModules.default
        helium.homeModules.default
        ./home.nix
      ];
    };

    homeConfigurations.mac = home-manager.lib.homeManagerConfiguration {
      pkgs = pkgsFor darwinSystem;
      extraSpecialArgs = {
        system = darwinSystem;
        unstable = unstableFor darwinSystem;
        username = "rohangodha";
        inherit ghfs;
        inherit lumen;
        inherit agents;
      };
      modules = [
        ghfs.homeManagerModules.default
        ./home/common.nix
        ./home/darwin.nix
      ];
    };
  };
}
