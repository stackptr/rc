{
  config,
  pkgs,
  ...
}: {
  users.users.corey = {
    home = "/Users/corey";
  };
  system.primaryUser = "corey";

  networking.hostName = "stroma";
  networking.localHostName = "stroma";

  system.stateVersion = 5;
  nixpkgs.hostPlatform = "aarch64-darwin";
}
