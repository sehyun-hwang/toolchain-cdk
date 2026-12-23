{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    vscode-server.url = "github:nix-community/nixos-vscode-server";
    nix-index-database.url = "github:nix-community/nix-index-database";

    dotfiles.url = "path:./hjem";
    dotfiles.inputs.npm-global-src.follows = "npm-global-src";
    addon.inputs.hjem.follows = "dotfiles/hjem";
    addon.url = "path:./home";
    addon.inputs.nixpkgs.follows = "nixpkgs";
    addon.inputs.home-manager.follows = "home-manager";

    npm-global-src.url = "./npm-global";
    npm-global-src.flake = false;
    addon.inputs.npm-global-src.follows = "npm-global-src";
  };

  nixConfig = {
    extra-substituters = [
      "https://nix-community.cachix.org"
    ];
  };

  outputs = {
    self,
    nixpkgs,
    home-manager,
    vscode-server,
    nix-index-database,
    addon,
    dotfiles,
    npm-global-src,
  }: {
    inherit (addon) homeConfigurations;
    inherit (dotfiles) packages apps hjemConfigurations;
    inherit (dotfiles) lib;

    # ARM64 reference system. Real hosts can import the module with their own hardware settings.
    nixosConfigurations.plain = nixpkgs.lib.nixosSystem {
      system = "aarch64-linux";
      modules = [
        self.nixosModules.default
        {
          networking.hostName = "plain";
          boot.loader.systemd-boot.enable = true;
          fileSystems."/" = { device = "/dev/disk/by-label/nixos"; fsType = "ext4"; };
          fileSystems."/boot" = { device = "/dev/disk/by-label/EFI"; fsType = "vfat"; };
        }
      ];
    };

    nixosModules.default = {
      imports = [
        home-manager.nixosModules.home-manager
        vscode-server.nixosModules.default
        nix-index-database.nixosModules.nix-index
        {
          system.stateVersion = "26.05";
          nix.settings = {
            extra-experimental-features = ["nix-command" "flakes"];
          };

          virtualisation = {
            podman.enable = true;
            podman.dockerCompat = true;
            containerd.enable = true;
          };

          users.mutableUsers = false;
          users.users.aldur = {
            isNormalUser = true;
            home = "/home/aldur";
            extraGroups = [
              "wheel"
              "networkmanager"
            ];
            openssh.authorizedKeys.keys = [
              "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIONFCHikp7AoWYCj8aCtIO1rBAN0hB2gwtoEM/LjWA5p centos@www.hwangsehyun.com"
            ];
            uid = 1000;
            linger = true;
          };

          services.openssh.settings.PasswordAuthentication = false;
          # https://infosec.mozilla.org/guidelines/openssh#modern-openssh-67
          services.openssh.settings.KexAlgorithms = [
            "curve25519-sha256@libssh.org"
            "ecdh-sha2-nistp521"
            "ecdh-sha2-nistp384"
            "ecdh-sha2-nistp256"
            "diffie-hellman-group-exchange-sha256"
          ];
          security.sudo.extraRules = [
            {
              users = ["aldur"];
              commands = [
                {
                  command = "ALL";
                  options = ["NOPASSWD"];
                }
              ];
            }
          ];

          # mandb build fails due to fish
          documentation.man = {
            man-db.enable = false;
            mandoc.enable = true;
          };
        }

        (
          {pkgs, ...}: {
            programs.fish.enable = true;
            environment.systemPackages = with pkgs; [
              buildkit
              docker-buildx
              file
              git
              iotop
              jq
              nerdctl
              rootlesskit
              runc
              slirp4netns
              unzip
              wget
              zip
            ];
            users.users.aldur = {
              shell = pkgs.fish;
            };

            services.cockpit.enable = true;
            security.pam.services.cockpit = {
              otpwAuth = true;
            };
          }
        )

        {
          home-manager.sharedModules = [
            vscode-server.homeModules.default
            nix-index-database.homeModules.nix-index
          ];

          home-manager.users.aldur = {pkgs, ...}: {
            imports = [
              addon.homeManagerModules.default
            ];
            home.stateVersion = "26.05";
            home.sessionPath = [
              "$HOME/.yarn/bin"
              "$HOME/.local/share/pnpm"
            ];
            home.sessionVariables = {
              CDK_DOCKER = "${pkgs.nerdctl}/bin/nerdctl";
              COREPACK_ENABLE_AUTO_PIN = "0";
              DOCKER_HOST = "$XDG_RUNTIME_DIR/podman/podman.sock";
              PNPM_HOME = "$HOME/.local/share/pnpm";
            };
            home.file.".otpw" = {
              source = ./otpw;
            };

            services.vscode-server.enable = true;
            services.vscode-server.installPath = "$HOME/.vscode";

            programs.atuin.settings = {
              search_mode = "prefix";
              inline_height = 5;
            };
            programs.awscli.settings.default = {
              region = "ap-northeast-1";
            };
            programs.awscli.settings.sso = {
              sso_account_id = "248837585826";
              region = "ap-northeast-1";
              sso_start_url = "https://d-90678ca7cb.awsapps.com/start";
              sso_region = "us-east-1";
              sso_registration_scopes = "sso:account:access";
              sso_role_name = "AdministratorAccess";
            };
            programs.git = {
              settings = {
                user.name = "Sehyun Hwang";
                user.email = "hwanghyun3@gmail.com";
              };
              lfs.enable = true;
              ignores = ["DS_Store"];
            };

            programs.nix-index.enableFishIntegration = true;
            programs.vim.defaultEditor = true;
            programs.vim.settings = {
              number = true;
            };

            programs.fish.interactiveShellInit =
              ''
                complete --command aws --no-files --arguments '(begin; set --local --export COMP_SHELL fish; set --local --export COMP_LINE (commandline); aws_completer | sed \'s/ $//\'; end)'
              ''
              + (
                if pkgs.stdenv.hostPlatform.isDarwin
                then ''
                  export ATUIN_SYNC_ADDRESS=http://atuin.orb.local:8888
                ''
                else ''
                  set DOCKER_PS_ATUIN_PORT (docker ps -f name=atuin --format '{{.Ports}}')
                  if test -z $DOCKER_PS_ATUIN_PORT
                      echo Atuin sync server is not running
                  else
                      export ATUIN_SYNC_ADDRESS=(echo $DOCKER_PS_ATUIN_PORT | sed -n 's=.*:\([0-9]*\)->.*=http://localhost:\1=p')
                  end
                ''
              );
          };
        }
      ];
    };
  };
}
