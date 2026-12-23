# System secrets that several hosts decrypt. Prefer one secret per host: two
# hosts sharing a credential can each use (or leak) the other's access.
let
  keys = import ../keys.nix;
  omlxKeys = import ../omlx-keys.nix;
in
  # oMLX's sub-keys: Stroma serves them, the listed hosts' clients send them.
  builtins.listToAttrs (map (name: {
    name = "hosts/Stroma/secrets/omlx-keys/${name}.age";
    value.publicKeys = [keys.Stroma] ++ map (host: keys.${host}) omlxKeys.${name} ++ keys.admins;
  }) (builtins.attrNames omlxKeys))
