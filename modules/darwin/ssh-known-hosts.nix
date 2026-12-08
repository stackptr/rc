# Every host's sshd key (lib/keys.nix) in /etc/ssh/ssh_known_hosts, under
# each name the Macs reach it by (modules/home/ssh.nix), so ssh never asks
# to trust a host of ours.
{keys, ...}: let
  tailnet = name: [name "${name}.note-iwato.ts.net"];
in {
  programs.ssh.knownHosts = {
    glyph = {
      hostNames = tailnet "glyph";
      publicKey = keys.glyph;
    };
    spore = {
      hostNames = tailnet "spore" ++ ["spore.zx.dev"];
      publicKey = keys.spore;
    };
    zeta = {
      hostNames = tailnet "zeta";
      publicKey = keys.zeta;
    };
    stroma = {
      hostNames = tailnet "stroma";
      publicKey = keys.Stroma;
    };
    rhizome = {
      hostNames = tailnet "rhizome";
      publicKey = keys.Rhizome;
    };
    lobtop = {
      hostNames = tailnet "lobtop" ++ ["LOB-MG2QJH49W7.local"];
      publicKey = keys.lobtop;
    };
  };
}
