#!/bin/bash
# ============================================================
# deploy_venv.sh - DEEL 1: automatische deployment met Python venv
# Waar:   LABVM (of laptop met Git Bash). Alles op de server gaat via SSH.
# Start:  bash labvm/deploy_venv.sh          (vanuit de root van de repo)
# Stappen:
#   1. verbinding maken met de server via SSH
#   2. code ophalen: de eerste keer git clone, daarna git pull
#   3. prep_venv.sh uitvoeren op de server (pakketten, mappen, venvs, pip)
#   4. backup van users.db, dan draaiende apps stoppen (PID-bestand) en
#      containers die dezelfde poorten gebruiken
#   5. beide apps starten met nohup ... & en de PID bewaren met $!
#   6. testen met curl + commit op de server vergelijken met GitHub
# Tip: eerst één keer  bash labvm/setup_ssh_key.sh  -> geen SSH-wachtwoorden meer.
# ============================================================
set -e   # stop meteen bij een fout (bv. git pull mislukt -> geen oude code starten)

source "$(dirname "$0")/config.sh"

titel "1. Verbinding met de server ($SSH_USER@$SERVER, poort $SSH_PORT)"
ssh_srv "echo \"      ingelogd op \$(hostname) als \$(whoami)\""

titel "2. Code ophalen uit GitHub"
# Lokaal (LABVM) wordt alleen ssh uitgevoerd; git draait OP de server.
ssh_srv "if [ -d $REPO_DIR/.git ]; then
            echo '      bestaande kopie -> git pull'; git -C $REPO_DIR pull --ff-only;
         else
            echo '      eerste keer -> git clone'; git clone --branch $BRANCH $REPO_URL $REPO_DIR;
         fi"

titel "3. Prep-script op de server"
ssh_tty "bash $CODE_DIR/server/prep_venv.sh"

titel "4. Backup database + oude versie stoppen"
ssh_tty "bash $CODE_DIR/server/backup_db.sh"
ssh_srv "bash $CODE_DIR/server/stop_venv.sh all"
# Docker-containers van deel 2 gebruiken dezelfde poorten 5050/5555 -> ook stoppen
ssh_tty "bash $CODE_DIR/server/stop_containers.sh"

titel "5. Apps starten in hun venv (nohup, op de achtergrond)"
ssh_srv "bash $CODE_DIR/server/start_venv.sh flask_app"
ssh_srv "bash $CODE_DIR/server/start_venv.sh flask_app_login"

titel "6. Testen"
sleep 4
# Op de server zelf (localhost)
ssh_srv "curl -s  -o /dev/null -w '      server  http://localhost:$APP_PORT/health    -> HTTP %{http_code}\n' http://localhost:$APP_PORT/health;
         curl -sk -o /dev/null -w '      server  https://localhost:$LOGIN_PORT/health  -> HTTP %{http_code}\n' https://localhost:$LOGIN_PORT/health"
# Van buitenaf, via de router (Static PAT)
curl -s  -m 10 -o /dev/null -w "      extern  http://$ROUTER_IP:$EXT_APP_PORT     -> HTTP %{http_code}\n" "http://$ROUTER_IP:$EXT_APP_PORT/health"   || true
curl -sk -m 10 -o /dev/null -w "      extern  https://$ROUTER_IP:$EXT_LOGIN_PORT    -> HTTP %{http_code}\n" "https://$ROUTER_IP:$EXT_LOGIN_PORT/health" || true

# Staat de juiste versie op de server? Vergelijk de commit-ID's.
SERVER_COMMIT=$(ssh_srv "git -C $REPO_DIR rev-parse HEAD")
GITHUB_COMMIT=$(git ls-remote "$REPO_URL" "refs/heads/$BRANCH" | cut -f1)
echo "      commit op de server: $SERVER_COMMIT"
echo "      commit op GitHub:    $GITHUB_COMMIT"
if [ "$SERVER_COMMIT" = "$GITHUB_COMMIT" ]; then
    echo "      OK: de server draait de laatste versie van GitHub"
else
    echo "      LET OP: de server draait NIET de laatste versie"
fi

titel "Klaar: http://$ROUTER_IP:$EXT_APP_PORT  en  https://$ROUTER_IP:$EXT_LOGIN_PORT"
