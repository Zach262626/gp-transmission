# Deploying to Namecheap shared hosting

Everything happens in the browser: **cPanel → Terminal** gives you a command line on the
server, so you need no SSH keys or extra software.

```
your PC:  commit + git push origin main
server:   ./deploy.sh      → pulls main from GitHub, installs packages, migrates, rebuilds caches
```

---

## First-time setup (about 10 minutes, once)

### 1. Pick PHP 8.3

cPanel → **Select PHP Version** → choose **8.3** → *Set as current*.
(The setup script checks the extensions it needs and names any missing ones, which you tick
on the *Extensions* tab of the same page.)

### 2. Make sure the domain points at the hosting

Namecheap → *Domain List* → **Manage** next to the domain → *Nameservers* should say
**Namecheap Web Hosting DNS**. If you bought the domain and the hosting together, it
already does. If it doesn't, pick it and save. It takes effect in 15–60 minutes.

> If the domain already has email (for example Namecheap Private Email) on *Namecheap BasicDNS*,
> don't switch nameservers. Instead, under *Advanced DNS*, add two **A Records**
> (`@` and `www`) with the *Shared IP Address* shown in the cPanel sidebar, and delete any
> parking-page *URL Redirect* / `www` CNAME records.

### 3. Run the setup script

cPanel → **Terminal** (under *Advanced*), paste this and press Enter:

```bash
git clone https://github.com/Zach262626/gp-transmission.git ~/gp-transmission && bash ~/gp-transmission/scripts/server-setup.sh
```

It asks three things (press Enter to accept a default):

| Question | Answer |
|---|---|
| Domain | your domain, e.g. `gptransmission.ca` |
| Mailgun API key | **just press Enter**, which sends emails through the hosting's built-in mail with nothing to set up. Paste a key only if you use Mailgun. |
| Send new requests to / CC | the emails that receive contact-form requests |

It then creates the MySQL database and user (with a random password), writes `.env`,
moves Namecheap's parking page to `~/public_html_old`, points the website at the app,
installs `~/deploy.sh` and runs the first deploy. It ends with `Setup complete`.

If it stops, it says why (usually a PHP setting). Fix that and run the same
`bash ~/gp-transmission/scripts/server-setup.sh` again. Steps that are already done get skipped.

### 4. Turn on HTTPS

1. cPanel → **Namecheap SSL** → pick the domain and your certificate → **Install**.
   (No certificate listed? cPanel → *SSL/TLS Status* → tick the domain → **Run AutoSSL**, which is free.)
2. cPanel → **Domains** → turn on **Force HTTPS Redirect**.

Login only works over HTTPS, so do this before step 5.

### 5. Create your admin account

Open `https://your-domain/signin` and register with one of the allow-listed emails
(see `AuthController@register`). Contact-form submissions are listed at `/complaints`.

### 6. Test the form

Send a request through the contact form and check that the email arrives (look in spam the
first time). To improve delivery, open cPanel → **Email Deliverability** and click **Repair**
next to any record it flags.

---

## Updating the live site (every time)

On your PC:

1. **If you changed any SCSS, CSS or JS:** run `npm run build`. The server has no Node, so
   it uses the compiled files in `public/build` straight from git.
2. Commit everything (including `public/build`) and `git push origin main`.

On the server, open cPanel → **Terminal** and run:

```bash
./deploy.sh
```

It takes about 30 seconds and ends with `Done. The live site is now running: <commit>`.

`deploy.sh` never touches `.env`, `storage/` (logs, sessions) or other git-ignored files. It
**does** discard code edits made directly on the server, because the server always matches
GitHub's `main`.

**Rolling back:** `git revert <bad commit>` on your PC, push, run `./deploy.sh`.

**Changing settings:** `nano ~/gp-transmission/.env`, save (`Ctrl+O`, `Enter`, `Ctrl+X`), then
`cd ~/gp-transmission && php artisan optimize`.

---

## Server layout

```
~/gp-transmission/          ← git clone of this repo (main branch)
~/gp-transmission/.env      ← production settings (written by the setup script; never in git)
~/public_html  →  ~/gp-transmission/public   (symlink, so only /public is web-visible)
~/public_html_old           ← Namecheap's original parking page
~/deploy.sh                 ← runs scripts/server-deploy.sh
```

## Optional extras

- **Mailgun instead of the built-in mail:** set `MAIL_MAILER=mailgun`,
  `MAIL_FROM_ADDRESS="requestservice@mail.<domain>"`, `MAILGUN_DOMAIN=mail.<domain>` and
  `MAILGUN_SECRET=...` in `.env`, add Mailgun's DNS records to the domain, then
  `php artisan optimize`.
- **SSH from your PC instead of cPanel Terminal:** cPanel → *SSH Access* → import and
  authorize a public key, then `ssh -p 21098 CPANELUSER@SERVER_IP`.
- **Deploy from GitHub:** `.github/workflows/deploy.yml` (Actions → *Deploy to Namecheap* →
  *Run workflow*) needs repository secrets `SSH_HOST`, `SSH_PORT` (21098), `SSH_USER` and
  `SSH_PRIVATE_KEY`. It never runs on push.

---

## Troubleshooting

| Symptom | Fix (in cPanel → Terminal) |
|---|---|
| No *Terminal* in cPanel | Ask Namecheap live chat to enable shell/SSH access for the account |
| 500 error on every page | `tail -50 ~/gp-transmission/storage/logs/laravel.log` |
| Still see the Namecheap parking page | DNS hasn't switched yet (wait), or check step 2 |
| Changed `.env` but nothing changed | `cd ~/gp-transmission && php artisan optimize` |
| Site stuck on "Service Unavailable" | `cd ~/gp-transmission && php artisan up` |
| New CSS/JS not showing | You forgot `npm run build` + commit `public/build` before pushing |
| Can't log in | HTTPS isn't on yet (step 4) |
| `deploy.sh` stops at "Updating the database" | Check `DB_*` in `.env`; run `php artisan db:show` |
| Contact form says email couldn't be sent | `tail ~/gp-transmission/storage/logs/mail*.log` |
