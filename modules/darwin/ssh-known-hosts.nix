# Every host's sshd key (lib/keys.nix) in /etc/ssh/ssh_known_hosts, under its
# short and tailnet names, so ssh never asks to trust a host of ours. Other
# names a host is reached by set HostKeyAlias (modules/home/ssh.nix).
{
  lib,
  keys,
  self,
  ...
}: let
  hosts = builtins.attrNames self.nixosConfigurations ++ builtins.attrNames self.darwinConfigurations;
in {
  programs.ssh.knownHosts = lib.genAttrs hosts (host: let
    name = lib.toLower host;
  in {
    hostNames = [name "${name}.note-iwato.ts.net"];
    publicKey = keys.${host};
  });
}
