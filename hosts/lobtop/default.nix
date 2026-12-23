{
  config,
  keys,
  username,
  ...
}: {
  imports = [
    ./claude-warm.nix
    ./hardware.nix
    ./managed-device.nix
    ./power.nix
    ./programs.nix
  ];

  rc.darwin.defaults = {
    fonts = true;
    homebrew = true;
    security = true;
    system = true;
  };

  # Remote Login, for SSH through Stroma (modules/home/ssh.nix): only the
  # YubiKeys and the other Macs' Secure Enclave keys.
  services.openssh = {
    enable = true;
    extraConfig = ''
      PasswordAuthentication no
      KbdInteractiveAuthentication no
    '';
  };
  users.users.${config.system.primaryUser}.openssh.authorizedKeys.keys =
    map (k: "verify-required ${k}") keys.yubikeys
    ++ builtins.attrValues keys.secureEnclave;

  # A user secret, read by home-manager through osConfig. Decrypted at boot
  # with sshd's host key (hosts/lobtop/key.pub).
  age.secrets.otel-token = {
    file = ./secrets/otel-token.age;
    owner = username;
  };
}
