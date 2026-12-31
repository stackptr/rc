# Overlay management - consolidates all overlays for the repository
[
  # Custom packages defined in this repository
  (import ./custom-packages.nix)

  # Packages broken in nixpkgs, taken from the revision they last built on
  (import ./pinned.nix)

  # Fix Daisydisk ahead of upstream
  (import ./daisydisk.nix)

  # Skip paho-mqtt's flaky test suite (nixpkgs#542586)
  (import ./paho-mqtt.nix)

  # posthog is marked broken over a test-only input; Open WebUI needs it
  (import ./posthog.nix)

  # Skip a fastmcp test that fails with mcp 1.30; mcp-nixos needs fastmcp
  (import ./fastmcp.nix)

  # Fix gfxstream's macOS build with newer clang; colima needs it
  (import ./gfxstream.nix)

  # Link alloy against full systemd so it can read zstd journals
  (import ./grafana-alloy.nix)

  # mactop 2.1.6 for M5 Ultra power readings, ahead of nixpkgs
  (import ./mactop.nix)

  # Scroll Reverser 2.1.1, ahead of nixpkgs
  (import ./scroll-reverser.nix)
]
