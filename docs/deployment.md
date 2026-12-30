# Deployment

| Target | Branch | Address | Name under `~/apps` and `~/repositories` |
| --- | --- | --- | --- |
| preprod | `develop` | `https://preprod.aiplayground.starbugstone.com` | `aiplayground-preprod` |
| production | `main` | `https://aiplayground.starbugstone.com` | `aiplayground-production` |

Work lands on `develop` first. Merging `develop` into `main` is a production release.

**Current state (29 December 2026):**

- **Preprod is live on o2switch** and follows `develop`. Its first deployment was `98d0ca7`. `/release.txt` names the deployed commit, HTTPS works, pages send `X-Robots-Tag: noindex, nofollow`, and the every-minute cron job is fetching.
- **Not tested on preprod yet:** a real OpenRouter sign-in, sending a message to a model, and a rollback. Only the page and its sign-in button were checked.
- **Production has not moved.** Vercel still serves `main`, and the `aiplayground` DNS record is unchanged. The production target is not installed on o2switch. Releasing to `main` or starting the [production move](#move-production-from-vercel) needs the owner's explicit approval.

## How a release goes live

1. GitHub Actions runs [`ci.yml`](../.github/workflows/ci.yml) on a push to `develop` or `main`. It holds no hosting credentials.
2. On o2switch, each target has a cron job that runs its own controller every minute. The controller fetches its branch and asks GitHub for a successful **push** run of `ci.yml` for that branch and exact commit. A run on the other branch or on a pull request never counts, even for the same commit.
3. The controller builds the commit with `npm ci` and `npm run build`, and copies `dist/` into a new release directory.
4. It switches the target's `current` symlink, then checks that `/release.txt` names the new release and `/` returns HTML. If not, it switches back.
5. It keeps the three most recent releases for rollback. A commit that fails is attempted only once.

[`target.php`](../scripts/o2switch/target.php) sets each target's branch, address and paths. The targets share no checkout, token file, lock, log, release or cron job. The installer refuses to touch an installation whose configuration does not match its target.

The app is a static site: it needs no database, no PHP application and no environment variables on the host. `.env.production` is public and tracked. Preprod shows the production address in its canonical link and tells search engines not to index it.

## Install a target

Run this in cPanel's Terminal. CI must have passed on the target's branch. For production, read [Move production from Vercel](#move-production-from-vercel) first: it changes the order of steps 2 and 4.

### 1. Clone and install

Do this before creating the domain, because `current` must be a symlink and cPanel would create a real directory.

```bash
target=preprod branch=develop      # production: target=production branch=main
project_php=/opt/alt/php83/usr/bin/php
project_root="$HOME/apps/aiplayground-$target"
project_checkout="$HOME/repositories/aiplayground-$target"
mkdir -p "$HOME/repositories"
git clone --branch "$branch" --single-branch https://github.com/Starbugstone/openRouter_UI.git "$project_checkout"
bash "$project_checkout/scripts/o2switch/install.sh" "$target" "$project_php"
ls /opt/alt/alt-nodejs24/root/usr/bin/{node,npm}
```

Expected: `Installed …/control. Fresh installations have polling disabled.` and both Node paths.

### 2. Create the domain and certificate

In cPanel's **Domains**, create the target's hostname with the document root `apps/aiplayground-<target>/current/public`. Turn off sharing the main domain's document root. Then issue a certificate for that hostname only in **Let's Encrypt SSL**. For preprod, **http-01** works.

Expected: the HTTPS address shows **Awaiting first deployment**.

Creating the preprod hostname must not change the `aiplayground` record itself, which still points to Vercel. Check it in the **Zone Editor** before and after.

### 3. Add the GitHub token

Create a fine-grained personal access token limited to `Starbugstone/openRouter_UI`, with **Actions: Read-only**. Use a separate token for each target, and note the expiry date: deployments stop when it expires. Nothing appears as you paste.

```bash
set +x
(umask 077
 read -rsp 'GitHub Actions read token: ' token && printf '%s\n' "$token" > "$project_root/shared/github-token")
chmod 600 "$project_root/shared/github-token"
```

### 4. Check and deploy once

```bash
control() { "$project_php" "$project_root/control/deploy.php" "$project_root/control/config.json" "$@"; }
control check
bash "$project_root/control/run.sh" "$project_php" deploy
control status
tail -n 40 "$project_root/logs/cron.log"
```

Expected: `Git access works. CI for <sha>: passed`, then `"status": "success"` with a release that starts with the branch's commit and matches the site's `/release.txt`.

In a browser, connect with OpenRouter, send a message to a free model and reload. On preprod, also check the `X-Robots-Tag: noindex, nofollow` response header.

### 5. Turn on automation

```bash
control enable
printf '/bin/bash %s/control/run.sh %s poll\n' "$project_root" "$project_php"
```

Add the printed line to cPanel's **Cron Jobs** with all five schedule fields set to `*`, once per target.

## Move production from Vercel

Do this only with the owner's explicit approval, and after the checks listed as not tested under the current state have passed on preprod. The address does not change, so visitors keep their chats and OpenRouter connection, which browsers store per address. Vercel told browsers to accept this site only over valid HTTPS, so get the o2switch certificate **before** changing DNS.

1. In the **Zone Editor**, write down the current `aiplayground` CNAME value. Restoring it undoes the move. Lower its TTL to 300 seconds and wait four hours, the previous TTL.
2. Run install steps 1 and 3 with `target=production branch=main`, then `control check`.
3. Create the domain as in install step 2, then look at the **Zone Editor** again. If cPanel replaced the Vercel CNAME with its own record, DNS is already switching: finish the next steps straight away.
4. Issue the certificate with **dns-01** validation. http-01 cannot work while DNS still points to Vercel. Check it without touching DNS. Expected: the placeholder page and no certificate error.

   ```bash
   curl --fail --resolve aiplayground.starbugstone.com:443:109.234.166.42 https://aiplayground.starbugstone.com/
   ```

5. Replace the CNAME with an A record to `109.234.166.42`, the address `starbugstone.com` uses. When `getent hosts aiplayground.starbugstone.com` shows it on the host, run install step 4. Visitors who arrive before the deployment finishes see the placeholder for a few minutes.
6. Check that existing chats are still there, then run install step 5.
7. After a few days without problems, remove the domain from the Vercel project `open-router-ui` and disconnect Git under **Settings → Git**. This also stops its previews and comments on pull requests. Then update the current state at the top of this page.

## Maintenance

Set the variables from install step 1 and the `control` function from step 4 again in each new terminal.

| Task | Command or action |
| --- | --- |
| See what is live | `curl -s https://<hostname>/release.txt` (starts with the commit SHA) |
| See deployer state | `control status` |
| Pause or resume deployments | `control disable` or `control enable` |
| Rebuild a commit that failed | `bash "$project_root/control/run.sh" "$project_php" retry` |
| Roll back | `control rollback FULL_RELEASE_ID`, with an ID from `control status`. This turns polling off; run `control enable` when ready. |
| Update the controller | `control disable`, `git -C "$project_checkout" pull --ff-only origin "$branch"`, the `install.sh` line from step 1, `control check`, `control enable` |

If a push changes nothing, look at `control status` and `logs/cron.log`: polling is off, CI failed, or that commit already failed once.

## Where the files come from

`deploy.php`, `run.sh`, `deploy-test.php` and `health-test.php` are copies from the private repository `Starbugstone/test-auto-deploy` at commit `9e94f20`. `deploy.php` and `deploy-test.php` also have later fixes for links and log files: a commit with a link that leads outside the repository or to nothing isn't deployed. Fix problems there first, then copy them here. The two-target installer and its tests follow Night Shift.

`assets/.htaccess` belongs to this app. It sets caching, HTTPS and hidden-file rules, and has no fallback to `index.html`, so a removed bundle is a 404 instead of a blank page.
