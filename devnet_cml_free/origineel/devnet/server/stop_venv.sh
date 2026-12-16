#!/bin/bash
# ============================================================
# stop_venv.sh <appnaam|all> - stopt één venv-app (de andere blijft draaien)
# Waar:   CML-server ubuntu-te
# Start:  bash ~/infracloud-2026-2027/devnet/server/stop_venv.sh flask_app
#         bash ~/infracloud-2026-2027/devnet/server/stop_venv.sh all     (beide)
# Wat:    leest de PID uit het PID-bestand en stopt enkel dat proces (kill)
# ============================================================
set -e

DOEL="${1:?Gebruik: bash stop_venv.sh flask_app|flask_app_login|all}"
DATA="$HOME/flask_data"
[ "$DOEL" = "all" ] && APPS="flask_app flask_app_login" || APPS="$DOEL"

for APP in $APPS; do
    PIDFILE="$DATA/run/$APP.pid"
    # kill -0 test enkel of het proces nog bestaat (stuurt geen echt signaal)
    if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
        kill "$(cat "$PIDFILE")"
        echo "      $APP gestopt (PID $(cat "$PIDFILE"))"
    else
        echo "      $APP draaide niet (als venv-app)"
    fi
    rm -f "$PIDFILE"
done
sleep 1   # de poort even tijd geven om vrij te komen
