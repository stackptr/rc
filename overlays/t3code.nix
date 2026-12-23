# T3 Code 0.1.17, ahead of nixos-unstable (0.1.8), from nixpkgs master at
# 8c8dde0884: the version bump came with packaging changes (native modules on
# Linux, runtime-only dependencies, browser patch), so packages/t3code is a
# copy of master's files rather than an overrideAttrs. 0.1.8 never renews a
# session, so every pairing with glyph lapses 30 days after it was made;
# later versions extend it each time the client renews its access token.
# Drop this and packages/t3code once nixos-unstable has 0.1.17 or later.
final: prev: {
  t3code = final.callPackage ../packages/t3code/package.nix {};
}
