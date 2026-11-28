# Deploying to Namecheap (cPanel)

Deploys are **manual**: pushing to GitHub does not change the live site. You update it
yourself by SSHing into the server and running one script.

```
your PC:  commit + git push origin main
server:   ./deploy.sh      → pulls main from GitHub, installs packages, migrates, rebuilds caches
```

Server layout:

```
~/deploy.sh                 ← the update script (copy of scripts/server-deploy.sh)
~/gp-transmission/          ← git clone of this repo (main branch)
~/gp-transmission/.env      ← production settings (created once, by hand; never in git)
~/public_html  →  ~/gp-transmission/public   (symlink, so only /public is web-visible)
~/public_html_old           ← Namecheap's original parking page, kept just in case
```

In the commands below, replace `CPANELUSER` with your cPanel username and `SERVER_IP` with
the server's IP (cPanel home page sidebar → *Shared IP Address*). SSH on Namecheap shared
hosting uses port **21098**.

---

## Updating the live site (every time)

### On your PC

1. Make and test your changes.
2. **If you changed any SCSS, CSS or JS:** run `npm run build`. The server has no Node, so it
   uses the compiled files in `public/build` straight from git.
3. Commit everything (including `public/build`) and push to `main`:

   ```bash
   git push origin main
   ```

### On the server

```bash
ssh -i ~/.ssh/gp_deploy -p 21098 CPANELUSER@SERVER_IP
./deploy.sh
exit
```

It prints each step and ends with `Done. The live site is now running: <commit>`.
It takes about 30 seconds.

What `deploy.sh` never touches: `.env`, `storage/` (logs, sessions, uploads), and any other
file git ignores. It **does** discard code edits made directly on the server, because the
server's code always matches GitHub's `main` exactly.

### Rolling back

To put the previous version back, revert the bad commit on your PC (`git revert <commit>`),
push, and run `./deploy.sh` again.

---

## One-time setup

### 1. PHP (cPanel → *Select PHP Version*)

PHP **8.2 or newer**, with `pdo_mysql`, `mbstring`, `openssl`, `tokenizer`, `xml`, `ctype`,
`fileinfo`, `curl`, `intl`, `bcmath` and `zip` ticked.

### 2. Database (cPanel → *MySQL® Databases*)

1. Create a database (cPanel prefixes it: `CPANELUSER_gpweb`).
2. Create a user with a strong password (`CPANELUSER_gpuser`). Avoid `#`, `"` and spaces.
3. *Add User To Database* → tick **ALL PRIVILEGES**.

### 3. SSH key (on your PC, in Git Bash)

```bash
ssh-keygen -t ed25519 -f ~/.ssh/gp_deploy -C "github-deploy" -N ""
cat ~/.ssh/gp_deploy.pub
```

cPanel → *SSH Access* → *Manage SSH Keys* → **Import Key**: paste the `.pub` contents into the
public key box (leave the private key box empty) → Import. Then **Manage → Authorize**.

Test it: `ssh -i ~/.ssh/gp_deploy -p 21098 CPANELUSER@SERVER_IP`.

> Use the server **IP**, not the domain, until DNS (step 7) points at the hosting.
> If SSH is refused even with an authorized key, ask Namecheap support to enable SSH.

### 4. Get the code onto the server

The server needs to pull from GitHub. Over SSH:

```bash
git clone https://github.com/Zach262626/gp-transmission.git ~/gp-transmission
```

(This repo is public, so HTTPS works without a key.)

### 5. Production `.env`

Generate an app key on your PC: `php artisan key:generate --show` (copy the `base64:...`).
On the server: `nano ~/gp-transmission/.env`, paste the following and fill it in:

```dotenv
APP_NAME="GP Transmission"
APP_ENV=production
APP_KEY=base64:PASTE_KEY_HERE
APP_DEBUG=false
APP_TIMEZONE=America/Toronto
APP_URL=https://gptransmission.ca

LOG_CHANNEL=stack
LOG_STACK=single
LOG_LEVEL=warning

DB_CONNECTION=mysql
DB_HOST=localhost
DB_PORT=3306
DB_DATABASE=CPANELUSER_gpweb
DB_USERNAME=CPANELUSER_gpuser
DB_PASSWORD="the-db-password"

SESSION_DRIVER=database
SESSION_LIFETIME=120
SESSION_SECURE_COOKIE=true
CACHE_STORE=database
QUEUE_CONNECTION=sync
FILESYSTEM_DISK=local

MAIL_MAILER=mailgun
MAIL_FROM_ADDRESS="requestservice@mail.gptransmission.ca"
MAIL_FROM_NAME="Request Service"
MAIL_LOG_CHANNEL=mail
MAILGUN_DOMAIN=mail.gptransmission.ca
MAILGUN_SECRET=your-mailgun-api-key
MAILGUN_ENDPOINT=api.mailgun.net

ADMIN_EMAIL=sebgallant@hotmail.com
ADMIN_CC_EMAIL=hatrickzach@gmail.com

TELESCOPE_ENABLED=false
```

Save (`Ctrl+O`, `Enter`, `Ctrl+X`), then:

```bash
chmod 600 ~/gp-transmission/.env
cd ~/gp-transmission && php artisan config:clear && php artisan db:show
```

`db:show` must print a table with your database name. `Access denied` means the
`DB_PASSWORD` doesn't match the cPanel user's password.

Use `MAILGUN_ENDPOINT=api.eu.mailgun.net` if your Mailgun domain is in the EU region.
Whenever you edit `.env` later, run `cd ~/gp-transmission && php artisan optimize`.

### 6. Install the deploy script and run it once

```bash
cp ~/gp-transmission/scripts/server-deploy.sh ~/deploy.sh && chmod +x ~/deploy.sh
./deploy.sh
```

The first run creates the database tables.

### 7. Point the domain at the hosting

**Web root.** Over SSH:

```bash
mv ~/public_html ~/public_html_old
ln -s ~/gp-transmission/public ~/public_html
```

**DNS.** Namecheap → *Domain List* → **Manage** (gptransmission.ca) → *Advanced DNS* →
*Host Records*:

- Delete any **URL Redirect Record** and any `www` **CNAME** pointing to `parkingpage.namecheap.com`.
- **A Record**, host `@`, value = `SERVER_IP`.
- **A Record**, host `www`, value = `SERVER_IP`.
- Leave *Mail Settings* and existing MX records alone.

Check after 15–60 minutes: `nslookup gptransmission.ca` should return `SERVER_IP`.

### 8. SSL / HTTPS (after DNS points at the hosting)

1. cPanel → **Namecheap SSL** → choose the domain and the certificate → **Install**.
   No certificate listed? cPanel → *SSL/TLS Status* → tick both domains → **Run AutoSSL** (free).
2. cPanel → *Domains* → turn on **Force HTTPS Redirect**.

Until the certificate is installed, `SESSION_SECURE_COOKIE=true` blocks logins. Set it to
`false` temporarily if you need to log in before SSL is live (then `php artisan optimize`).

### 9. Mailgun DNS

Mailgun → *Send → Sending → Domains → mail.gptransmission.ca*: add each TXT, MX and CNAME
record it lists in Namecheap *Advanced DNS*. For the host, use only the part before
`.gptransmission.ca` (e.g. `mail`, `mx._domainkey.mail`). Wait for Mailgun to show
*Verified*, then test the contact form.

### 10. Admin account

Visit `https://gptransmission.ca/signin`, register with one of the allowlisted emails
(see `AuthController@register`), and review submissions at `/complaints`.

---

## Optional: deploy from GitHub instead

`.github/workflows/deploy.yml` can do the same deploy from GitHub's servers. It does **not**
run on push. Start it from *Actions → Deploy to Namecheap → Run workflow*. It needs
repository secrets `SSH_HOST`, `SSH_PORT` (21098), `SSH_USER` and `SSH_PRIVATE_KEY`
(contents of `~/.ssh/gp_deploy`), and a GitHub account in good billing standing.

---

## Troubleshooting

| Symptom | Fix (on the server) |
|---|---|
| 500 error on every page | `tail -50 ~/gp-transmission/storage/logs/laravel.log` |
| Changed `.env` but nothing changed | `cd ~/gp-transmission && php artisan optimize` |
| Site stuck on "Service Unavailable" | `cd ~/gp-transmission && php artisan up` |
| New CSS/JS not showing | You forgot `npm run build` + commit `public/build` before pushing |
| `deploy.sh` stops at "Updating the database" | Check `DB_*` values in `.env`; run `php artisan db:show` |
| Contact form says email couldn't be sent | `tail ~/gp-transmission/storage/logs/mail*.log`; check Mailgun key/domain/DNS |
| `Permission denied (publickey)` | Key not authorized in cPanel → *SSH Access* → *Manage SSH Keys* |
