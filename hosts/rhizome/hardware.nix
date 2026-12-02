{
  config,
  pkgs,
  ...
}: {
  users.users.corey = {
    home = "/Users/corey";
  };
  system.primaryUser = "corey";

  networking.hostName = "rhizome";
  networking.localHostName = "rhizome";

  system.stateVersion = 4;
  nixpkgs.hostPlatform = "aarch64-darwin";
}
