# Keeps models and caches, which can be downloaded or rebuilt, out of Time
# Machine. The destination (glyph's Backup share) is set in System Settings.
{
  config,
  lib,
  ...
}: let
  home = config.users.users.${config.system.primaryUser}.home;
  excluded = map (dir: "${home}/${dir}") [
    ".cache"
    ".lmstudio/models"
    ".mtplx/models"
    ".omlx/cache"
    ".omlx/models"
  ];
in {
  # Without -p the exclusion is an attribute on the directory itself, which
  # needs no Full Disk Access, so this works in a switch over SSH. A deleted
  # and recreated directory is excluded again at the next switch.
  system.activationScripts.postActivation.text = ''
    for dir in ${lib.escapeShellArgs excluded}; do
      if [ -d "$dir" ]; then
        /usr/bin/tmutil addexclusion "$dir" || echo "couldn't exclude $dir from Time Machine" >&2
      fi
    done
  '';
}
