#!/bin/bash
# One-time setup of GP Transmission on Namecheap shared hosting (cPanel).
#
# Run it in cPanel > Terminal (no SSH key needed):
#
#   git clone https://github.com/Zach262626/gp-transmission.git ~/gp-transmission && bash ~/gp-transmission/scripts/server-setup.sh
#
# It checks PHP, creates the MySQL database + user, writes .env, points the
# website at the app, installs ~/deploy.sh and runs the first deploy.
# Safe to run again: steps that are already done are skipped.

set -euo pipefail

APP_DIR="$HOME/gp-transmission"
CPUSER="$(whoami)"

say()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '    \033[33m!\033[0m %s\n' "$*"; }
die()  { printf '\n\033[1;31mSTOPPED: %s\033[0m\n' "$*" >&2; exit 1; }

# Runs a cPanel API call and succeeds only if cPanel reports success.
uapi_ok() {
    command -v uapi >/dev/null 2>&1 || return 1
    uapi --output=json "$@" 2>/dev/null \
        | php -r '$j = json_decode(stream_get_contents(STDIN), true); exit((($j["result"]["status"] ?? 0) == 1) ? 0 : 1);'
}

find_composer() {
    if command -v composer >/dev/null 2>&1; then command -v composer
    elif [ -x /opt/cpanel/composer/bin/composer ]; then echo /opt/cpanel/composer/bin/composer
    elif [ -x "$HOME/bin/composer" ]; then echo "$HOME/bin/composer"
    else return 1
    fi
}

random_password() {
    php -r 'echo "Gp" . substr(strtr(base64_encode(random_bytes(32)), "+/=", "xyz"), 0, 26) . "9";'
}

[ -f "$APP_DIR/artisan" ] || die "The app isn't at $APP_DIR. Run the git clone command first (see top of this script)."
cd "$APP_DIR"

# --- 1. PHP ----------------------------------------------------------------
say "Checking PHP"
php -r 'exit(version_compare(PHP_VERSION, "8.2.0", ">=") ? 0 : 1);' \
    || die "PHP $(php -r 'echo PHP_VERSION;') is too old. In cPanel open 'Select PHP Version', pick 8.3 (or 8.2), click 'Set as current', then run this script again."
ok "PHP $(php -r 'echo PHP_VERSION;')"

missing=""
for ext in pdo_mysql mbstring openssl tokenizer xml ctype fileinfo curl bcmath; do
    php -m | grep -qi "^$ext\$" || missing="$missing $ext"
done
[ -z "$missing" ] || die "Missing PHP extensions:$missing. In cPanel > 'Select PHP Version' > Extensions, tick them, then run this script again."
ok "All required PHP extensions are on"

# --- 2. Composer -----------------------------------------------------------
say "Checking Composer"
if find_composer >/dev/null; then
    ok "Composer found"
else
    mkdir -p "$HOME/bin"
    php -r "copy('https://getcomposer.org/installer', '$HOME/composer-setup.php');"
    php "$HOME/composer-setup.php" --quiet --install-dir="$HOME/bin" --filename=composer
    rm -f "$HOME/composer-setup.php"
    ok "Installed Composer to ~/bin/composer"
fi

# --- 3. Database + .env ----------------------------------------------------
if [ -f .env ]; then
    say "Settings file (.env) already exists — keeping it"
    ok "Delete $APP_DIR/.env and re-run this script if you want to start over"
else
    say "Website address"
    DEFAULT_DOMAIN="$(uapi --output=json DomainInfo list_domains 2>/dev/null \
        | php -r '$j = json_decode(stream_get_contents(STDIN), true); echo $j["result"]["data"]["main_domain"] ?? "";' 2>/dev/null || true)"
    DEFAULT_DOMAIN="${DEFAULT_DOMAIN:-gptransmission.ca}"
    read -r -p "    Domain [$DEFAULT_DOMAIN]: " DOMAIN
    DOMAIN="${DOMAIN:-$DEFAULT_DOMAIN}"
    DOMAIN="${DOMAIN#https://}"; DOMAIN="${DOMAIN#http://}"; DOMAIN="${DOMAIN#www.}"; DOMAIN="${DOMAIN%/}"

    say "Creating the MySQL database"
    DB_NAME="${CPUSER}_gpweb"
    DB_USER="${CPUSER}_gpuser"
    DB_PASS="$(random_password)"
    if uapi_ok Mysql create_database name="$DB_NAME" \
        && uapi_ok Mysql create_user name="$DB_USER" password="$DB_PASS" \
        && uapi_ok Mysql set_privileges_on_database user="$DB_USER" database="$DB_NAME" privileges=ALL; then
        ok "Created database $DB_NAME and user $DB_USER"
    else
        warn "Couldn't create it automatically (it may already exist)."
        warn "In cPanel > 'MySQL Databases' create a database + user, add the user to the database with ALL PRIVILEGES, then enter them here."
        read -r -p "    Database name: " DB_NAME
        read -r -p "    Database user: " DB_USER
        read -r -s -p "    Database password: " DB_PASS; echo
    fi

    say "Email for contact-form notifications"
    echo "    Press Enter to send through this hosting's built-in mail (nothing to set up),"
    echo "    or paste a Mailgun API key to send through Mailgun."
    read -r -p "    Mailgun API key [none]: " MAILGUN_SECRET
    read -r -p "    Send new requests to [sebgallant@hotmail.com]: " ADMIN_EMAIL
    ADMIN_EMAIL="${ADMIN_EMAIL:-sebgallant@hotmail.com}"
    read -r -p "    CC [hatrickzach@gmail.com]: " ADMIN_CC_EMAIL
    ADMIN_CC_EMAIL="${ADMIN_CC_EMAIL:-hatrickzach@gmail.com}"

    if [ -n "$MAILGUN_SECRET" ]; then
        MAIL_BLOCK="MAIL_MAILER=mailgun
MAIL_FROM_ADDRESS=\"requestservice@mail.$DOMAIN\"
MAILGUN_DOMAIN=mail.$DOMAIN
MAILGUN_SECRET=$MAILGUN_SECRET
MAILGUN_ENDPOINT=api.mailgun.net"
    else
        MAIL_BLOCK="MAIL_MAILER=sendmail
MAIL_FROM_ADDRESS=\"requestservice@$DOMAIN\""
    fi

    say "Writing .env"
    umask 077
    cat > .env <<EOF
APP_NAME="GP Transmission"
APP_ENV=production
APP_KEY=
APP_DEBUG=false
APP_TIMEZONE=America/Toronto
APP_URL=https://$DOMAIN

LOG_CHANNEL=stack
LOG_STACK=single
LOG_LEVEL=warning

DB_CONNECTION=mysql
DB_HOST=localhost
DB_PORT=3306
DB_DATABASE=$DB_NAME
DB_USERNAME=$DB_USER
DB_PASSWORD="$DB_PASS"

SESSION_DRIVER=database
SESSION_LIFETIME=120
SESSION_SECURE_COOKIE=true
CACHE_STORE=database
QUEUE_CONNECTION=sync
FILESYSTEM_DISK=local

$MAIL_BLOCK
MAIL_FROM_NAME="Request Service"
MAIL_LOG_CHANNEL=mail

ADMIN_EMAIL=$ADMIN_EMAIL
ADMIN_CC_EMAIL=$ADMIN_CC_EMAIL

TELESCOPE_ENABLED=false
EOF
    umask 022
    chmod 600 .env
    ok "Saved $APP_DIR/.env"
fi

# --- 4. Install PHP packages, app key, DB check ---------------------------
say "Installing PHP packages (first time takes a minute)"
"$(find_composer)" install --no-dev --optimize-autoloader --no-interaction --no-progress
mkdir -p storage/app/public storage/logs bootstrap/cache \
         storage/framework/cache/data storage/framework/sessions storage/framework/views
php artisan config:clear >/dev/null

if ! grep -q '^APP_KEY=base64:' .env; then
    php artisan key:generate --force >/dev/null
    ok "Generated app key"
fi

php artisan db:show >/dev/null 2>&1 \
    || die "Can't connect to the database. Check DB_DATABASE / DB_USERNAME / DB_PASSWORD in $APP_DIR/.env (nano $APP_DIR/.env), then run this script again."
ok "Database connection works"

# --- 5. Point the website at the app --------------------------------------
say "Pointing the website (public_html) at the app"
if [ -L "$HOME/public_html" ] && [ "$(readlink "$HOME/public_html")" = "$APP_DIR/public" ]; then
    ok "Already done"
else
    if [ -e "$HOME/public_html" ]; then
        BACKUP="$HOME/public_html_old"
        [ -e "$BACKUP" ] && BACKUP="$HOME/public_html_old_$(date +%Y%m%d%H%M%S)"
        mv "$HOME/public_html" "$BACKUP"
        ok "Moved the old public_html to $BACKUP"
    fi
    ln -s "$APP_DIR/public" "$HOME/public_html"
    ok "public_html now serves the app"
fi

# --- 6. Install the deploy command and run it -----------------------------
say "Installing ~/deploy.sh"
cat > "$HOME/deploy.sh" <<'EOF'
#!/bin/bash
# Updates the live site to the latest code on GitHub (main).
exec bash "$HOME/gp-transmission/scripts/server-deploy.sh" "$@"
EOF
chmod +x "$HOME/deploy.sh"
ok "Done — run ./deploy.sh any time to update the site"

say "Running the first deploy"
bash "$APP_DIR/scripts/server-deploy.sh"

DOMAIN_NOW="$(grep '^APP_URL=' .env | cut -d= -f2-)"
cat <<EOF

────────────────────────────────────────────────────────────
 Setup complete. Remaining (all in the browser):

 1. HTTPS: cPanel > 'Namecheap SSL' (or 'SSL/TLS Status' > Run AutoSSL)
    to install the certificate, then cPanel > 'Domains' > turn on
    'Force HTTPS Redirect'.
 2. Open $DOMAIN_NOW/signin and register your admin account
    (only the allow-listed emails can register).
 3. Send a test request through the contact form.

 To update the site later: push to GitHub, then in cPanel > Terminal
 run:   ./deploy.sh
────────────────────────────────────────────────────────────
EOF
