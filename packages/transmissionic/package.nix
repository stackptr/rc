{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
}:
buildNpmPackage rec {
  pname = "transmissionic";
  version = "v1.8.0";

  src = fetchFromGitHub {
    owner = "6c65726f79";
    repo = "Transmissionic";
    rev = version;
    hash = "sha256-ROJljJuNqViNs2axQppxpbDByDL82yhbGIDDV9UQeZ8=";
  };

  npmDepsHash = "sha256-/Px6vthVCBw0vLhkeMNZ5VuZQWSr+iglYn4lUxKNEvE=";

  # Transmission 4.1 reads the stray downloadDir in settings as download-dir
  postPatch = ''
    substituteInPlace src/views/AddTorrent.vue --replace-fail \
      '{...this.settings, ...args}' \
      '{bandwidthPriority: this.settings.bandwidthPriority, ...args}'
  '';

  npmBuildScript = "build:webui";
  installPhase = ''
    runHook preInstall

    cp -r dist $out
    touch $out/default.json

    runHook postInstall
  '';

  meta = with lib; {
    description = "Remote for Transmission Daemon";
    homepage = "https://github.com/6c65726f79/Transmissionic";
    platforms = platforms.all;
  };
}
