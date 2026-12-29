#!/usr/bin/env bash
# Installs both targets in a disposable home and proves neither can act as, or block, the other.
set -euo pipefail
cd "$(dirname "$0")/../.."
fixture=$(mktemp -d "$HOME/aiplayground-install-XXXXXX")
trap 'rm -rf -- "$fixture"' EXIT
export HOME="$fixture"
php_bin=$(command -v php)
fail() { echo "FAIL: $*" >&2; exit 1; }
for target in preprod production; do
  root="$HOME/apps/aiplayground-$target"
  mkdir -p "$HOME/repositories/aiplayground-$target"
  bash scripts/o2switch/install.sh "$target" "$php_bin"
  [[ -L "$root/current" && -r "$root/current/public/index.html" && ! -e "$root/state/enabled" ]] || fail "$target must start with a placeholder and polling off"
  [[ $(stat -c %a "$root/control/config.json") == 600 && $(stat -c %a "$root/shared") == 700 ]] || fail "$target files must be private"
  printf 'fixture-%s\n' "$target" > "$root/shared/github-token"
done

# shellcheck disable=SC2016 # PHP variables
php -r '
  require "scripts/o2switch/deploy.php";
  $home = getenv("HOME");
  $configs = [];
  foreach (["preprod" => ["develop", "https://preprod.aiplayground.starbugstone.com"], "production" => ["main", "https://aiplayground.starbugstone.com"]] as $target => [$branch, $url]) {
      $root = "$home/apps/aiplayground-$target";
      $c = $configs[$target] = HostingDeployer::readJson("$root/control/config.json");
      new HostingDeployer($c);
      if ([$c["root"], $c["repository_path"], $c["token_file"], $c["branch"], $c["url"]]
          !== [$root, "$home/repositories/aiplayground-$target", "$root/shared/github-token", $branch, $url]) throw new RuntimeException("Wrong $target configuration");
  }
  foreach (["root", "repository_path", "token_file", "branch", "url"] as $key) {
      if ($configs["preprod"][$key] === $configs["production"][$key]) throw new RuntimeException("Targets share $key");
  }
'

# Locks, polling state and logs are per target.
preprod="$HOME/apps/aiplayground-preprod"
production="$HOME/apps/aiplayground-production"
exec 7>"$production/poll.lock"; flock 7
exec 6>"$production/deploy.lock"; flock 6
bash "$preprod/control/run.sh" "$php_bin" enable
grep -q 'Automatic polling enabled' "$preprod/logs/cron.log" || fail 'a busy production must not block preprod'
exec 6>&- 7>&-
[[ -f "$preprod/state/enabled" && ! -e "$production/state/enabled" && ! -e "$production/logs/cron.log" ]] || fail 'enabling preprod must not touch production'

for target in preprod production; do
  root="$HOME/apps/aiplayground-$target"
  touch "$root/state/enabled"
  cp "$root/control/config.json" "$fixture/config.before"
  bash scripts/o2switch/install.sh "$target" "$php_bin"
  cmp "$fixture/config.before" "$root/control/config.json"
  [[ $(cat "$root/shared/github-token") == "fixture-$target" && -f "$root/state/enabled" ]] || fail 'reinstalling must keep the token and polling state'
  sed -i 's/"branch": ".*"/"branch": "wrong"/' "$root/control/config.json"
  printf 'preserve\n' > "$root/control/deploy.php"
  if bash scripts/o2switch/install.sh "$target" "$php_bin" >"$fixture/rejection.log" 2>&1; then fail 'a misrouted configuration must be refused'; fi
  grep -Fq 'does not match this target' "$fixture/rejection.log"
  [[ $(cat "$root/control/deploy.php") == preserve ]] || fail 'a refused install must not replace the controller'
done
if bash scripts/o2switch/install.sh staging "$php_bin" >/dev/null 2>&1; then fail 'unknown targets must be refused'; fi
echo 'Both installations passed.'
