# Workarounds for running this Nix setup on a Mac managed by Lob's IT: MDM
# (Kandji) and Cloudflare Gateway, which inspects TLS. Revisit each one when IT
# changes what it provisions.
{pkgs, ...}: let
  # Lob's managed Claude Code config (/Library/Application Support/ClaudeCode/
  # managed-mcp.json, deployed by MDM) starts its aws-agent-toolkit MCP server
  # as `uvx mcp-proxy-for-aws-cli@latest ...` with PATH pinned to
  # /opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin, and Claude Code resolves
  # the command against that PATH, not the user's. It also points
  # SSL_CERT_FILE and REQUESTS_CA_BUNDLE at a Homebrew CA bundle that nothing
  # here provisions. This stands in for Homebrew's uvx: it runs only that
  # proxy, with Nix's uv, and falls back to the system bundle (which has the
  # Gateway CA, below) while the managed one is missing.
  lobUvx = pkgs.writeShellScriptBin "uvx" ''
    case "''${1:-}" in
      mcp-proxy-for-aws-cli@*) ;;
      *)
        echo "uvx here only runs Lob's managed AWS MCP proxy (hosts/lobtop/managed-device.nix in rc)" >&2
        exit 1
        ;;
    esac
    if [ ! -r "''${SSL_CERT_FILE:-}" ]; then
      export SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
      export REQUESTS_CA_BUNDLE=$SSL_CERT_FILE
    fi
    exec ${pkgs.uv}/bin/uvx "$@"
  '';
in {
  # Work's Cloudflare Gateway intercepts TLS (e.g. cache.zx.dev) with this CA.
  # MDM trusts it in the keychain, but the Nix daemon and nixpkgs' curl and git
  # read /etc/ssl/certs/ca-certificates.crt instead. Expires 2029-12-11; if IT
  # rotates it, re-export with
  # `security find-certificate -c "Gateway CA - Cloudflare Managed G2" -p /Library/Keychains/System.keychain`.
  security.pki.certificateFiles = [./cloudflare-gateway-ca.pem];

  # WARP won't connect while Tailscale handles DNS: Tailscale makes
  # 100.100.100.100 the system's default resolver, and WARP's connectivity
  # check then fails to resolve connectivity-check.warp-svc. So Tailscale's
  # DNS is off on this host (`tailscale set --accept-dns=false`, kept in the
  # Mac app's state, not here) and WARP's proxy stays the default resolver.
  # Logging out of Tailscale resets it; set it again after re-adding lobtop.
  # This sends only tailnet names to MagicDNS, which still answers at
  # 100.100.100.100. Short names like `glyph` don't resolve; use
  # glyph.note-iwato.ts.net.
  #
  # Even so, lobtop is offline to the tailnet while WARP is connected: WARP
  # refuses traffic that leaves by the physical interface rather than its
  # tunnel, which is where tailscaled sends its control, DERP and STUN
  # traffic. Connections lobtop starts to peers on the home LAN still work
  # directly, but control never learns lobtop's endpoints, so peers can't
  # count on reaching it.
  # T3 Code goes through its Cloudflare relay instead, and SSH through Stroma
  # (modules/home/ssh.nix).
  environment.etc."resolver/note-iwato.ts.net".text = ''
    nameserver 100.100.100.100
  '';

  # GUI apps get their environment from launchd, not the shell, so Node-based
  # apps (e.g. T3 driving Claude Code) otherwise reject the Gateway's certs.
  # An agent rather than launchd.user.envVariables: that option only runs
  # `launchctl setenv` at activation, so it's lost on reboot.
  launchd.user.agents.node-extra-ca-certs.serviceConfig = {
    ProgramArguments = ["/bin/launchctl" "setenv" "NODE_EXTRA_CA_CERTS" "/etc/ssl/certs/ca-certificates.crt"];
    RunAtLoad = true;
  };

  # The shim must sit on the managed PATH, and /opt/homebrew/bin is the only
  # entry not owned by root or MDM. postActivation runs after the Homebrew
  # step. Never replace a real Homebrew uvx; removing this block leaves the
  # link behind, so delete /opt/homebrew/bin/uvx by hand.
  system.activationScripts.postActivation.text = ''
    uvxLink=/opt/homebrew/bin/uvx
    if [ -e "$uvxLink" ] && ! readlink "$uvxLink" | grep -q '^/nix/store/'; then
      echo "warning: $uvxLink isn't the Nix shim; leaving it alone" >&2
    else
      ln -sfn ${lobUvx}/bin/uvx "$uvxLink"
    fi
  '';
}
