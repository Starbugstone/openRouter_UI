#!/usr/bin/env bash
# Install private control files only. Do not fetch, deploy or enable polling.
set -euo pipefail
umask 027
target=${1:?Usage: install.sh preprod|production /absolute/php}
php=${2:?Absolute PHP binary required}
[[ "$target" == preprod || "$target" == production ]] || exit 1
[[ "$php" == /* && -x "$php" && "$HOME" == /home/* && "$(realpath "$HOME")" == "$HOME" ]]
source_dir=$(cd "$(dirname "$0")" && pwd)
root="$HOME/apps/aiplayground-$target"
(umask 066; mkdir -p "$root")
[[ "$(realpath "$root")" == "$root" ]]
for directory in control shared state logs builds releases; do
  [[ ! -L "$root/$directory" ]]
  mkdir -p "$root/$directory"
done
chmod 755 "$root" "$root/releases"
chmod 700 "$root/control" "$root/shared" "$root/state" "$root/logs" "$root/builds"

# Refuse a misrouted reinstall before replacing any control files.
# shellcheck disable=SC2016 # PHP variables
"$php" -r '
  require $argv[1]."/target.php";
  $expected = aiPlaygroundTarget($argv[2], $argv[3], $argv[4]);
  $path = $expected["root"]."/control/config.json";
  if (is_link($path)) throw new RuntimeException("Refusing symlinked configuration.");
  if (file_exists($path)) {
      $actual = json_decode(file_get_contents($path), true, 32, JSON_THROW_ON_ERROR);
      foreach (["root", "repository_path", "token_file", "github_repository", "branch", "workflow", "url", "profile", "health_mode"] as $key) {
          if (($actual[$key] ?? null) !== $expected[$key]) throw new RuntimeException("Existing $key does not match this target.");
      }
  } else {
      $json = json_encode($expected, JSON_PRETTY_PRINT|JSON_UNESCAPED_SLASHES|JSON_THROW_ON_ERROR)."\n";
      if (file_put_contents($path, $json) !== strlen($json)) throw new RuntimeException("Cannot save configuration.");
  }
' "$source_dir" "$target" "$HOME" "$php"
chmod 600 "$root/control/config.json"
for script in deploy.php run.sh; do
  install -m 700 "$source_dir/$script" "$root/control/$script.next"
  mv "$root/control/$script.next" "$root/control/$script"
done
if [[ ! -e "$root/current" && ! -L "$root/current" ]]; then
  bootstrap="$root/releases/0000000000000000000000000000000000000000-00000000000000-00000000"
  mkdir -p "$bootstrap/public"
  printf '<!doctype html><title>AI Playground</title><h1>Awaiting first deployment</h1>\n' > "$bootstrap/public/index.html"
  chmod 755 "$bootstrap" "$bootstrap/public"
  chmod 644 "$bootstrap/public/index.html"
  ln -s "$bootstrap" "$root/current"
fi
[[ -L "$root/current" ]] || { echo 'Expected current to be a symlink. Check the cPanel document root.' >&2; exit 1; }
printf 'Installed %s/control. Fresh installations have polling disabled.\n' "$root"
