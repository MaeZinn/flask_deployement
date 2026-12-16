#!/bin/bash
# ============================================================
# status_server.sh - toont de toestand van beide apps OP de server
# Waar:   CML-server ubuntu-te
# Start:  via labvm/status.sh, of manueel:
#         bash ~/infracloud-2026-2027/devnet/server/status_server.sh
# Geen set -e: een status-script moet alles tonen, ook als één deel faalt.
# ============================================================
DATA="$HOME/flask_data"
titel() { echo; echo "===== $*"; }

titel "venv-processen (ps) en luisterende poorten (ss -lntp)"
for APP in flask_app flask_app_login; do
    PIDFILE="$DATA/run/$APP.pid"
    if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
        ps -o pid,etime,cmd -p "$(cat "$PIDFILE")" | tail -1 | sed "s/^/      $APP: /"
    else
        echo "      $APP: draait niet als venv-app"
    fi
done
echo "      -- wie luistert op 5050 / 5555? --"
sudo ss -lntp | grep -E ':(5050|5555) ' | sed 's/^/      /' || echo "      niemand"

titel "Docker: images, containers, poorten, volumes"
if command -v docker >/dev/null; then
    sudo docker images | grep -E 'REPOSITORY|flask-app' | sed 's/^/      /'
    echo
    sudo docker ps -a --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}' | sed 's/^/      /'
    for C in flask-app flask-app-login; do
        if sudo docker container inspect "$C" >/dev/null 2>&1; then
            echo "      docker port $C: $(sudo docker port "$C" | tr '\n' ' ')"
        fi
    done
    echo
    sudo docker volume ls | sed 's/^/      /'
else
    echo "      Docker is niet geïnstalleerd"
fi

titel "Laatste 10 logregels per app"
for APP in flask_app flask_app_login; do
    if [ -f "$DATA/logs/$APP.log" ]; then
        echo "      -- logbestand $DATA/logs/$APP.log --"
        tail -n 10 "$DATA/logs/$APP.log" | sed 's/^/      /'
    fi
done
for C in flask-app flask-app-login; do
    if command -v docker >/dev/null && sudo docker container inspect "$C" >/dev/null 2>&1; then
        echo "      -- docker logs --tail 10 $C --"
        sudo docker logs --tail 10 "$C" 2>&1 | sed 's/^/      /'
    fi
done

titel "curl-test op de server (HTTP-statuscode)"
curl -s  -o /dev/null -w '      http://localhost:5050/   -> HTTP %{http_code}\n' http://localhost:5050/
curl -sk -o /dev/null -w '      https://localhost:5555/  -> HTTP %{http_code}\n' https://localhost:5555/

titel "Aantal gebruikers in de login-database"
TEL='import sqlite3,sys; print(sqlite3.connect(sys.argv[1]).execute("SELECT COUNT(*) FROM USER_HASH").fetchone()[0])'
if [ -f "$DATA/login/users.db" ]; then
    echo "      venv   ($DATA/login/users.db): $(python3 -c "$TEL" "$DATA/login/users.db") gebruikers"
fi
if command -v docker >/dev/null && [ -n "$(sudo docker ps -q -f name=^flask-app-login$)" ]; then
    echo "      Docker (volume flask_login_data):  $(sudo docker exec flask-app-login python3 -c "$TEL" /app/data/users.db) gebruikers"
fi
