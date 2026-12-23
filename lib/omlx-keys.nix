# oMLX's sub-keys (hosts/Stroma/omlx.nix), one per client, so each can be
# replaced or revoked alone. Nix owns the whole list: oMLX gets exactly these
# at every start, and a key added in its dashboard is gone after a restart.
#
# Each is hosts/Stroma/secrets/omlx-keys/<name>.age, encrypted to Stroma, the
# hosts listed here (where the client runs) and the admin keys. A file holds
# what its client reads: the bare key, or a `VAR=key` line for an environment
# file. Stroma strips the `VAR=`.
{
  monitoring = []; # bare; json_exporter on Stroma
  hermes = ["glyph"]; # OMLX_API_KEY=
  opencode = ["glyph"]; # STROMA_API_KEY=; OpenCode, T3 and the agent tiers
  open-webui = ["glyph"]; # OPENAI_API_KEYS=
  homepage = ["spore"]; # HOMEPAGE_VAR_OMLX_KEY=
  aichat = ["glyph" "Rhizome"]; # STROMA_API_KEY=; also aichat on Stroma
  audiomuse = []; # bare; set in AudioMuse's setup wizard
  delta = []; # bare; entered in the app
  open-minis = []; # bare; entered in the app
}
