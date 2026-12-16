#!/bin/bash
# ============================================================
# test_persistentie.sh - bewijst dat accounts een nieuwe deployment overleven
# Waar:   LABVM (via de router en via SSH)
# Start:  bash labvm/test_persistentie.sh                   (deel A)
#         bash labvm/test_persistentie.sh --met-volume-rm   (deel A + B)
# Deel A: account aanmaken -> deploy_docker.sh (container wordt verwijderd en
#         opnieuw gemaakt) -> inloggen lukt nog steeds -> volume tonen.
# Deel B: (alleen met --met-volume-rm) backup -> container + VOLUME verwijderen
#         -> inloggen lukt NIET meer (data weg) -> backup terugzetten -> lukt weer.
# ============================================================
set -e
source "$(dirname "$0")/config.sh"

URL="https://$ROUTER_IP:$EXT_LOGIN_PORT"
GEBRUIKER="persist$(date +%H%M%S)"
WACHTWOORD="Geheim12345"
login() { curl -sk -m 10 -F username=$GEBRUIKER -F password=$WACHTWOORD "$URL/login/v2"; }

titel "A1. Account aanmaken: $GEBRUIKER"
curl -sk -m 10 -F username=$GEBRUIKER -F password=$WACHTWOORD "$URL/signup/v2"
echo "      login vóór deployment: $(login)"

titel "A2. Opnieuw deployen (oude container wordt verwijderd)"
bash "$(dirname "$0")/deploy_docker.sh"

titel "A3. Inloggen na de nieuwe deployment"
RESULTAAT=$(login)
echo "      $RESULTAAT"
echo "$RESULTAAT" | grep -q successful && echo "      OK: account is bewaard gebleven" || echo "      NIET OK"

titel "A4. Het volume"
ssh_tty "sudo docker volume ls; sudo docker volume inspect flask_login_data"

[ "$1" = "--met-volume-rm" ] || exit 0

titel "B1. Backup maken"
ssh_tty "bash $CODE_DIR/server/backup_db.sh"
BACKUP=$(ssh_srv "ls -t ~/flask_data/backup/users_docker_*.db | head -1")
echo "      backup die we straks terugzetten: $BACKUP"

titel "B2. Container én volume verwijderen (alle accounts weg!)"
# eerst beide containers weg (stop_containers.sh), dan het volume, dan beide opnieuw starten
ssh_tty "bash $CODE_DIR/server/stop_containers.sh && sudo docker volume rm flask_login_data && bash $CODE_DIR/server/run_containers.sh"
sleep 5
echo "      login na docker volume rm: $(login)"

titel "B3. Backup terugzetten in het nieuwe volume"
# docker cp kopieert het bestand in de container; chown zodat appuser mag schrijven
ssh_tty "sudo docker cp $BACKUP flask-app-login:/app/data/users.db &&
         sudo docker exec -u 0 flask-app-login chown appuser /app/data/users.db &&
         sudo docker restart flask-app-login >/dev/null"
sleep 5
echo "      login na terugzetten backup: $(login)"
