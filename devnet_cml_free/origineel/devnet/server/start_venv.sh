#!/bin/bash
# ============================================================
# start_venv.sh <appnaam> - start één Flask-app in zijn venv, op de achtergrond
# Waar:   CML-server ubuntu-te
# Start:  automatisch via labvm/deploy_venv.sh, of manueel:
#         bash ~/infracloud-2026-2027/devnet/server/start_venv.sh flask_app
#         bash ~/infracloud-2026-2027/devnet/server/start_venv.sh flask_app_login
# Wat:    nohup python -u <app>.py > <app>.log 2>&1 &   en de PID bewaren met $!
# ============================================================
set -e

APP="${1:?Gebruik: bash start_venv.sh flask_app|flask_app_login}"
CODE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VENVS="$HOME/venvs"
DATA="$HOME/flask_data"
PIDFILE="$DATA/run/$APP.pid"
LOG="$DATA/logs/$APP.log"

# Draait hij al? Dan niet nog eens starten (anders: "Address already in use")
if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
    echo "      $APP draait al (PID $(cat "$PIDFILE"))"
    exit 0
fi

# Instellingen voor de login-app: database BUITEN de repo en geheime sleutel uit een bestand
if [ "$APP" = "flask_app_login" ]; then
    export DATABASE_PATH="$DATA/login/users.db"
    export SECRET_KEY="$(cat "$DATA/secret_key")"
fi

cd "$CODE_DIR/$APP"
# nohup     : app blijft draaien als de SSH-sessie sluit (negeert het "hangup"-signaal)
# python -u : uitvoer niet bufferen, zodat de log meteen gevuld wordt
# > LOG 2>&1: normale uitvoer (1) én foutmeldingen (2) naar hetzelfde logbestand
# < /dev/null en & : geen invoer, op de achtergrond -> SSH kan meteen afsluiten
nohup "$VENVS/$APP/bin/python" -u "$APP.py" > "$LOG" 2>&1 < /dev/null &
# $! = PID van het laatst gestarte achtergrondproces
echo $! > "$PIDFILE"
echo "      $APP gestart: PID $(cat "$PIDFILE"), log $LOG"
