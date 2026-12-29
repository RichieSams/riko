{ pkgs, ... }:

{
  nixpkgs.hostPlatform = "x86_64-linux";
  system.stateVersion = "26.11";
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  environment.systemPackages = [
    pkgs.git
  ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.useDHCP = true;
  networking.firewall.enable = true;
  time.timeZone = "America/New_York";

  users.mutableUsers = false;
  users.users.dev = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    hashedPasswordFile = "/var/lib/riko/dev-password-hash";
    openssh.authorizedKeys.keys = import ./dev-ssh-keys.nix;
  };
  security.sudo.wheelNeedsPassword = true;

  programs.bash = {
    enable = true;
    completion.enable = true;
    shellAliases = {
      ll = "ls -lah";
    };
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };
}
