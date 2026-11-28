#!/bin/bash
# Manual deploy for the Namecheap (cPanel) server.
#
# Installed on the server as ~/deploy.sh. To update the live site:
#   ssh -i ~/.ssh/gp_deploy -p 21098 CPANELUSER@SERVER_IP
#   ./deploy.sh
#
# It makes the server's code match GitHub's main branch exactly, then installs
# PHP packages, runs migrations and rebuilds caches. It never touches .env,
# storage/ (logs, sessions, uploads) or other files git ignores.
# Compiled CSS/JS comes from public/build in git, so run `npm run build` on
# your PC and commit public/build before pushing frontend changes.

set -euo pipefail

APP_DIR="$HOME/gp-transmission"
cd "$APP_DIR"

echo "==> Fetching latest code from GitHub (main)"
git fetch origin main
git reset --hard origin/main

echo "==> Installing PHP packages"
composer install --no-dev --optimize-autoloader --no-interaction --no-progress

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
