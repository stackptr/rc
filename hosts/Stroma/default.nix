{
  config,
  keys,
  pkgs,
  username,
  ...
}: {
  imports = [
    ./hardware.nix
    ./monitoring.nix
    ./omlx.nix
    ./programs.nix
    ./time-machine.nix
  ];

  rc.darwin.defaults = {
    fonts = true;
    homebrew = true;
    security = true;
    system = true;
  };

  # Stroma is switched over SSH, where nobody can quit an open app for
  # `mas upgrade`, so activation would hang. The App Store's own automatic
  # updates upgrade these apps instead, and a new masApps entry needs
  # `mas get <id>` once here. Cleanup still keeps every listed app.
  homebrew.onActivation.extraEnv.HOMEBREW_BUNDLE_MAS_SKIP =
    toString (builtins.attrValues config.homebrew.masApps);

  # Remote Login, open only to the YubiKeys, Rhizome and the iPhones. sshd's
  # host key is also Stroma's agenix identity (hosts/Stroma/key.pub).
  services.openssh = {
    enable = true;
    extraConfig = ''
      PasswordAuthentication no
      KbdInteractiveAuthentication no
    '';
  };
  users.users.${config.system.primaryUser}.openssh.authorizedKeys.keys =
    map (k: "verify-required ${k}") keys.yubikeys
    ++ [keys.secureEnclave.Rhizome]
    ++ builtins.attrValues keys.phones;

  # A user secret, read by home-manager through osConfig
  age.secrets.aichat-env = {
    file = ./secrets/omlx-keys/aichat.age;
    owner = username;
  };
}
