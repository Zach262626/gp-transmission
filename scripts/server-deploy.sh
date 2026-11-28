#!/bin/bash
# Updates the live site on the Namecheap (cPanel) server.
#
# ~/deploy.sh (installed by scripts/server-setup.sh) runs this file. To update
# the live site, open cPanel > Terminal (or SSH in) and run:
#   ./deploy.sh
#
# It makes the server's code match GitHub's main branch exactly, then installs
# PHP packages, runs migrations and rebuilds caches. It never touches .env,
# storage/ (logs, sessions, uploads) or other files git ignores.
# Compiled CSS/JS comes from public/build in git, so run `npm run build` on
# your PC and commit public/build before pushing frontend changes.

set -euo pipefail

# Everything is inside main() so bash reads the whole script before running it:
# the `git reset` below may replace this very file.
main() {
    local APP_DIR="$HOME/gp-transmission"
    cd "$APP_DIR"

    local COMPOSER
    if command -v composer >/dev/null 2>&1; then COMPOSER="$(command -v composer)"
    elif [ -x /opt/cpanel/composer/bin/composer ]; then COMPOSER=/opt/cpanel/composer/bin/composer
    elif [ -x "$HOME/bin/composer" ]; then COMPOSER="$HOME/bin/composer"
    else echo "Composer not found. Run: bash ~/gp-transmission/scripts/server-setup.sh" >&2; exit 1
    fi

    echo "==> Fetching latest code from GitHub (main)"
    git fetch origin main
    git reset --hard origin/main

    echo "==> Installing PHP packages"
    "$COMPOSER" install --no-dev --optimize-autoloader --no-interaction --no-progress

    echo "==> Making sure storage folders exist"
    mkdir -p storage/app/public storage/logs bootstrap/cache \
             storage/framework/cache/data storage/framework/sessions storage/framework/views

    echo "==> Updating the database"
    php artisan migrate --force

    echo "==> Rebuilding caches"
    php artisan optimize:clear >/dev/null
    php artisan optimize

    echo
    echo "Done. The live site is now running: $(git log --oneline -1)"
}

main "$@"
