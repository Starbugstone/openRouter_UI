#!/usr/bin/env bash
# Installs a target in a disposable home, deploys the tracked and new files with the real
# controller, serves the document root with Apache and checks what a browser receives.
# Needs PHP, Node, Docker, and Playwright's Chromium. Run: site-test.sh [preprod|production]
set -euo pipefail
cd "$(dirname "$0")/../.."

target=${1:-preprod}
work=$(mktemp -d "$HOME/aiplayground-site-XXXXXX")
root="$work/apps/aiplayground-$target"
source_dir="$work/repositories/aiplayground-$target"
site="aiplayground-site-test-$$"
cleanup() {
  docker rm -f "$site" >/dev/null 2>&1 || true
  chmod -R u+rwX "$work" 2>/dev/null || true
  rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

php_bin=$(command -v php)
HOME="$work" bash scripts/o2switch/install.sh "$target" "$php_bin"
printf 'unused\n' > "$root/shared/github-token"
chmod 600 "$root/shared/github-token"
branch=$(php -r 'echo json_decode(file_get_contents($argv[1]), true)["branch"];' "$root/control/config.json")

mkdir -p "$source_dir"
git ls-files -coz --exclude-standard | while IFS= read -r -d '' file; do [[ ! -e "$file" ]] || printf '%s\0' "$file"; done \
  | tar --null -T - -cf - | tar -xf - -C "$source_dir"
git -C "$source_dir" init -q --initial-branch="$branch"
git -C "$source_dir" add .
git -C "$source_dir" -c user.name='Site Test' -c user.email=test@localhost -c commit.gpgsign=false commit -qm 'Disposable test source'
sha=$(git -C "$source_dir" rev-parse HEAD)

cat > "$work/httpd.conf" <<CONF
ServerRoot /usr/local/apache2
ServerName localhost
Listen 80
LoadModule mpm_event_module modules/mod_mpm_event.so
LoadModule unixd_module modules/mod_unixd.so
LoadModule authz_core_module modules/mod_authz_core.so
LoadModule dir_module modules/mod_dir.so
LoadModule mime_module modules/mod_mime.so
LoadModule rewrite_module modules/mod_rewrite.so
LoadModule headers_module modules/mod_headers.so
LoadModule setenvif_module modules/mod_setenvif.so
User www-data
Group www-data
TypesConfig conf/mime.types
ErrorLog /proc/self/fd/2
DocumentRoot $root/current/public
<Directory $root>
  AllowOverride All
  Require all granted
</Directory>
CONF
docker run -d --name "$site" -p 127.0.0.1::80 \
  -v "$root:$root:ro" -v "$work/httpd.conf:/usr/local/apache2/conf/httpd.conf:ro" httpd:2.4 >/dev/null
base="http://$(docker port "$site" 80/tcp)"
for _ in {1..30}; do
  curl --silent --output /dev/null "$base/" && break
  sleep 1
done

curl --silent "$base/" | grep -q 'Awaiting first deployment' || fail 'a fresh installation must serve the placeholder'

php tests/o2switch/site-build.php "$root/control/config.json" "$base" || { tail -n 40 "$root"/logs/*.log; exit 1; }
id=$(basename "$(readlink "$root/current")")
public="$root/current/public"
[[ "$id" == "$sha"-* && "$(curl --silent "$base/release.txt")" == "$id" ]] || fail 'Apache must serve the new release through current'
cmp -s assets/.htaccess "$public/.htaccess" || fail 'the release must keep assets/.htaccess, not the controller fallback'
[[ "$(ls -A "$root/releases/$id")" == $'deployment.json\npublic' ]] || fail 'a static release must hold only its record and public/'

token=check-http01
mkdir -p "$public/.well-known/acme-challenge"
printf 'http01-verification\n' > "$public/.well-known/acme-challenge/$token"
chmod -R a+rX "$public/.well-known"

status() { curl --silent --output /dev/null --write-out '%{http_code}' "$base$1"; }
header() { curl --silent --head "$base$1" | tr -d '\r' | sed -n "s/^$2: //Ip"; }
expect_status() { [[ "$(status "$2")" == "$1" ]] || fail "$2 should answer $1, got $(status "$2")"; }

bundle=$(basename "$(ls "$public"/assets/index-*.js)")
expect_status 200 /
expect_status 200 "/assets/$bundle"
[[ "$(header / Cache-Control)" == no-cache ]] || fail 'the page must be rechecked on every visit'
[[ "$(header "/assets/$bundle" Cache-Control)" == *immutable* ]] || fail 'hashed bundles must be cached for good'
[[ "$(header "/assets/$bundle" Content-Type)" == *javascript* ]] || fail 'the bundle must be served as JavaScript'
for asset in "$public"/assets/*; do
  [[ "$(header "/assets/$(basename "$asset")" Cache-Control)" == *immutable* ]] || fail "$(basename "$asset") must be cached for good"
done

[[ "$(header /site.webmanifest Content-Type)" == application/manifest+json ]] || fail 'the manifest must have its own content type'
[[ "$(header / Strict-Transport-Security)" == max-age=* ]] || fail 'browsers must stay on HTTPS'
expect_status 200 '/?code=example&state=example'

# A removed bundle must fail as a 404, without a long cache life and without HTML.
expect_status 404 /assets/index-AAAAAAAA.js
[[ -z "$(header /assets/index-AAAAAAAA.js Cache-Control)" ]] || fail 'a 404 must not carry a cache lifetime'
for path in /chat/3 /package.json /src/main.js /node_modules/; do expect_status 404 "$path"; done

[[ "$(curl --silent "$base/.well-known/acme-challenge/$token")" == http01-verification ]] || fail 'HTTP-01 token must be served'
expect_status 404 /.well-known/acme-challenge/missing-token
for path in /.htaccess /.env /.git/config /.well-known/private /.well-known/acme-challenge/ /.well-known/acme-challenge/.env; do
  expect_status 403 "$path"
done

redirect() { curl --silent --output /dev/null --write-out '%{http_code} %{redirect_url}' --header "Host: $host" "$@"; }
for host in aiplayground.starbugstone.com preprod.aiplayground.starbugstone.com; do
  [[ "$(redirect "$base/chat?x=1%20y")" == "301 https://$host/chat?x=1%20y" ]] || fail "HTTP must redirect to HTTPS on $host, keeping the path and query"
  [[ "$(redirect --header 'X-Forwarded-Proto: https' "$base/")" == '200 ' ]] || fail 'a request already on HTTPS must not redirect, or the site loops'
  [[ "$(redirect "$base/.well-known/acme-challenge/$token")" == '200 ' ]] || fail 'HTTP-01 tokens must be served without a redirect'
done
robots() { curl --silent --head --header "Host: $1" --header 'X-Forwarded-Proto: https' "$base/" | tr -d '\r' | sed -n 's/^X-Robots-Tag: //Ip'; }
[[ "$(robots preprod.aiplayground.starbugstone.com)" == 'noindex, nofollow' ]] || fail 'preprod must not be indexed'
[[ -z "$(robots aiplayground.starbugstone.com)" ]] || fail 'production must stay indexable'
echo "Hosting build and Apache checks passed for $target."

SITE_URL="$base" npx playwright test
