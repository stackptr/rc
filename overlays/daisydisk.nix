self: super: {
  daisydisk = super.daisydisk.overrideAttrs (old: {
    version = "4.34.5";
    src = super.fetchzip {
      url = "https://daisydiskapp.com/download/DaisyDisk.zip";
      hash = "sha256-Tci4m50n1kEitrhtNKgLVp9OLsnyzR0iM+PVXRtGqDQ=";
      stripRoot = false;
    };
  });
}
