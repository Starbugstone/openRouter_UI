# Deployment

Once this setup is installed, a push to `main` goes live on <https://aiplayground.starbugstone.com> by itself, after CI has passed on that commit. There is no preprod: anything pushed to `main` reaches users.

Until the [move from Vercel](#move-from-vercel) is finished, Vercel serves the site.

## How a release goes live

1. GitHub Actions runs [`ci.yml`](../.github/workflows/ci.yml) on the push. It holds no hosting credentials.
2. On o2switch, a cron job runs the controller every minute. It fetches `main` and asks GitHub whether the push run for that exact commit succeeded.
3. The controller builds the commit with `npm ci` and `npm run build`, and copies `dist/` into a new release directory.
4. It switches the `current` symlink, then checks that `/release.txt` names the new release and `/` returns HTML. If not, it switches back.
5. It keeps the three most recent releases for rollback.

A commit that fails is attempted only once.

## Settings on the host

| Setting | Value |
| --- | --- |
| Deployment root | `$HOME/apps/aiplayground` |
| Document root | `$HOME/apps/aiplayground/current/public` |
| Git checkout | `$HOME/repositories/aiplayground`, over public HTTPS |
| Branch, workflow | `main`, `ci.yml` |
| Build | `vite-static`, frontend directory `.`, output `dist` |
| PHP (runs the controller) | `/opt/alt/php83/usr/bin/php` |
| Node (builds the site) | `/opt/alt/alt-nodejs24/root/usr/bin` |
| Secret | `shared/github-token`, read-only access to this repository's Actions runs |

## Move from Vercel

The address does not change, so visitors keep their chats and OpenRouter connection, which browsers store per address. Vercel told browsers to accept this site only over valid HTTPS, so get the o2switch certificate **before** changing DNS.

Run the commands in cPanel's Terminal. CI must have passed on `main` with these files in it.

### 1. Prepare

1. In cPanel's **Zone Editor**, write down the current `aiplayground` CNAME value. Restoring it undoes the move. Lower its TTL to 300 seconds and wait four hours, the previous TTL.
2. In GitHub, create a fine-grained personal access token limited to `Starbugstone/openRouter_UI`, with **Actions: Read-only**. Note its expiry date: deployments stop when it expires.

### 2. Install and configure

Do this before creating the domain, because `current` must be a symlink and cPanel would create a real directory.

```bash
project_php=/opt/alt/php83/usr/bin/php
project_root="$HOME/apps/aiplayground"
project_checkout="$HOME/repositories/aiplayground"
mkdir -p "$HOME/repositories"
git clone https://github.com/Starbugstone/openRouter_UI.git "$project_checkout"
bash "$project_checkout/scripts/o2switch/install.sh" "$project_root"
"$project_php" "$project_root/control/configure.php" "$project_root"
```

| Prompt | Answer |
| --- | --- |
| GitHub repository | `Starbugstone/openRouter_UI` |
| Existing Git checkout | Enter |
| Site URL | `https://aiplayground.starbugstone.com` |
| Git access | `public-https` |
| Deployment branch | Enter (`main`) |
| CI workflow filename | Enter (`ci.yml`) |
| Build profile | `vite-static` |
| Frontend directory | `.` (a single dot) |
| Build output | Enter (`dist`) |
| Node/npm binary directory | Enter |
| GitHub Actions read token | Paste the token. Nothing appears as you paste. |

Then check access. Expected: `Git access works. CI for <sha>: passed`.

```bash
"$project_php" "$project_root/control/deploy.php" "$project_root/control/config.json" check
```

### 3. Create the domain and certificate

1. In cPanel's **Domains**, create `aiplayground.starbugstone.com` with the document root `apps/aiplayground/current/public`. Turn off sharing the main domain's document root.
2. Look at the **Zone Editor** again. If cPanel replaced the Vercel CNAME with its own record, DNS is already switching: finish the next two steps straight away.
3. In **Let's Encrypt SSL**, issue a certificate for this subdomain only, with **dns-01** validation. http-01 cannot work while DNS still points to Vercel.

Check the certificate without touching DNS. Expected: the **Awaiting first deployment** page and no certificate error.

```bash
curl --fail --resolve aiplayground.starbugstone.com:443:109.234.166.42 https://aiplayground.starbugstone.com/
```

### 4. Switch DNS and deploy

In the **Zone Editor**, replace the `aiplayground` CNAME with an A record to `109.234.166.42`, the address `starbugstone.com` uses. When `getent hosts aiplayground.starbugstone.com` shows that address on the host, deploy:

```bash
bash "$project_root/control/run.sh" "$project_php" deploy
"$project_php" "$project_root/control/deploy.php" "$project_root/control/config.json" status
curl -s https://aiplayground.starbugstone.com/release.txt
```

Visitors who reach o2switch before the deployment finishes see the placeholder page for a few minutes. `status` should show `"status": "success"`, and `release.txt` the same release. If it fails, read `$project_root/logs/cron.log`, fix the cause and run the first command with `retry` in place of `deploy`. To undo the move, restore the CNAME.

In a browser, check that your existing chats are still there, connect with OpenRouter and send a message.

### 5. Turn on automation

```bash
"$project_php" "$project_root/control/deploy.php" "$project_root/control/config.json" enable
printf '/bin/bash %s/control/run.sh %s poll\n' "$project_root" "$project_php"
```

Add the printed line to cPanel's **Cron Jobs** with all five schedule fields set to `*`.

### 6. Retire Vercel

After a few days without problems, in the Vercel project `open-router-ui`, remove the domain and disconnect the Git repository under **Settings → Git**. This also stops the Vercel previews and comments on pull requests. Then delete the project if you no longer want it as a fallback, and remove the note about Vercel at the top of this page.

## Maintenance

Set the three variables from step 2 again in each new terminal.

| Task | Command or action |
| --- | --- |
| See what is live | `curl -s https://aiplayground.starbugstone.com/release.txt` (starts with the commit SHA) |
| See deployer state | `"$project_php" "$project_root/control/deploy.php" "$project_root/control/config.json" status` |
| Pause or resume deployments | Same command, ending in `disable` or `enable` |
| Rebuild a commit that failed | `bash "$project_root/control/run.sh" "$project_php" retry` |
| Roll back | `bash "$project_root/control/run.sh" "$project_php" rollback FULL_RELEASE_ID`, with an ID from `status`. This turns polling off; run `enable` when ready. |
| Update the controller | Run `disable`, then `git -C "$project_checkout" pull --ff-only origin main`, the `install.sh` line from step 2, `check` and `enable`. |

If a push changes nothing, look at `status` and `logs/cron.log`: polling is off, CI failed, or that commit already failed once.

## Where the files come from

`scripts/o2switch/` and `tests/o2switch/`, except `site-build.php` and `site-test.sh`, are unchanged copies from the private repository `Starbugstone/test-auto-deploy` at commit `9e94f20`, as used by Tumbleworks. Fix problems there first, then copy them here.

`assets/.htaccess` belongs to this app. It sets caching, HTTPS and hidden-file rules, and has no fallback to `index.html`, so a removed bundle is a 404 instead of a blank page.
