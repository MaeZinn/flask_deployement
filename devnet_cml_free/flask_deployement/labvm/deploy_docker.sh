#!/bin/bash
# ============================================================
# deploy_docker.sh - DEEL 2: automatische deployment met Docker
# Waar:   LABVM (of laptop met Git Bash). Alles op de server gaat via SSH.
# Start:  bash labvm/deploy_docker.sh        (vanuit de root van de repo)
# Stappen (mag twee keer na elkaar draaien zonder fout):
#   1. prep_docker.sh uitvoeren (eerst met scp naar de server kopiëren,
#      want bij de allereerste keer staat de repo er nog niet)
#   2. laatste versie ophalen (git clone of git pull)
#   3. images bouwen: flask-app-image en flask-app-login-image
#   4. venv-apps stoppen (zelfde poorten)
#   5. backup users.db, oude containers stoppen en verwijderen (alleen als ze bestaan)
#   6. nieuwe containers starten met docker run -d --restart unless-stopped
#   7. controle: docker ps, docker port, curl
# ============================================================
set -e   # stop bij de eerste fout: bv. een mislukte build start geen nieuwe containers

source "$(dirname "$0")/config.sh"
HIER="$(cd "$(dirname "$0")/.." && pwd)"   # lokale root van de repo

titel "1. Prep-script (Docker installeren, starten en testen)"
scp -o StrictHostKeyChecking=accept-new -P "$SSH_PORT" "$HIER/server/prep_docker.sh" "$SSH_USER@$SERVER:prep_docker.sh"
ssh_tty "bash ~/prep_docker.sh"

titel "2. Laatste versie ophalen uit GitHub"
ssh_srv "if [ -d $REPO_DIR/.git ]; then
            echo '      bestaande kopie -> git pull'; git -C $REPO_DIR pull --ff-only;
         else
            echo '      eerste keer -> git clone'; git clone --branch $BRANCH $REPO_URL $REPO_DIR;
         fi
         git -C $REPO_DIR log -1 --format='      versie: %h %s'"

titel "3. Images bouwen"
# docker build leest de Dockerfile in die map; -t geeft het image een naam
ssh_tty "cd $CODE_DIR/flask_app       && sudo docker build -t flask-app-image ."
ssh_tty "cd $CODE_DIR/flask_app_login && sudo docker build -t flask-app-login-image ."

titel "4. venv-apps stoppen (ze gebruiken dezelfde poorten 5050/5555)"
ssh_srv "if [ -f $CODE_DIR/server/stop_venv.sh ]; then bash $CODE_DIR/server/stop_venv.sh all; fi"

titel "5. Backup database + oude containers verwijderen"
ssh_tty "bash $CODE_DIR/server/backup_db.sh && bash $CODE_DIR/server/stop_containers.sh"

titel "6. Nieuwe containers starten"
ssh_tty "bash $CODE_DIR/server/run_containers.sh"

titel "7. Controle"
sleep 5
ssh_tty "sudo docker ps --filter name=flask-app --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}';
         echo; echo '      docker port flask-app:';       sudo docker port flask-app;
         echo '      docker port flask-app-login:'; sudo docker port flask-app-login;
         curl -s  -o /dev/null -w '      server  http://localhost:$APP_PORT/health    -> HTTP %{http_code}\n' http://localhost:$APP_PORT/health;
         curl -sk -o /dev/null -w '      server  https://localhost:$LOGIN_PORT/health  -> HTTP %{http_code}\n' https://localhost:$LOGIN_PORT/health"
curl -s  -m 10 -o /dev/null -w "      extern  http://$ROUTER_IP:$EXT_APP_PORT     -> HTTP %{http_code}\n" "http://$ROUTER_IP:$EXT_APP_PORT/health"   || true
curl -sk -m 10 -o /dev/null -w "      extern  https://$ROUTER_IP:$EXT_LOGIN_PORT    -> HTTP %{http_code}\n" "https://$ROUTER_IP:$EXT_LOGIN_PORT/health" || true
echo "      versie flask_app: $(curl -s -m 10 "http://$ROUTER_IP:$EXT_APP_PORT/health" || echo '?')"

titel "Klaar: http://$ROUTER_IP:$EXT_APP_PORT  en  https://$ROUTER_IP:$EXT_LOGIN_PORT"
