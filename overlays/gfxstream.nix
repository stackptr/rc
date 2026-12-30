# gfxstream doesn't compile on macOS with nixpkgs' newer clang, which rejects
# a wrong pointer type; colima needs it, through krunkit. The substitution is
# nixpkgs#607718's: drop this once that's in nixos-unstable (the build fails
# then, because the text to replace is gone).
final: prev: {
  gfxstream = prev.gfxstream.overrideAttrs (old: {
    postPatch =
      old.postPatch
      + prev.lib.optionalString prev.stdenv.hostPlatform.isDarwin ''
        substituteInPlace host/gl/glestranslator/EGL/MacNative.m \
          --replace-fail 'IOSurfaceRef* surface = (IOSurfaceRef*)iosurface;' 'IOSurfaceRef surface = (IOSurfaceRef)iosurface;'
      '';
  });
}
