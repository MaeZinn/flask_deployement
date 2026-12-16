#!/bin/bash
# ============================================================
# stop_containers.sh - de containers stoppen en verwijderen (alleen als ze bestaan)
# Waar:   CML-server ubuntu-te
# Start:  automatisch via labvm/deploy_docker.sh en labvm/deploy_venv.sh
#         manueel:  bash ~/infracloud-2026-2027/devnet/server/stop_containers.sh
# Let op: de backup van users.db gebeurt vooraf met backup_db.sh.
#         Het VOLUME flask_login_data blijft bestaan -> de accounts blijven bewaard.
# ============================================================
set -e

# Docker niet geïnstalleerd? Dan zijn er ook geen containers.
if ! command -v docker >/dev/null; then
    echo "      Docker is niet geïnstalleerd - geen containers te stoppen"
    exit 0
fi

# Alleen verwijderen als de container bestaat: zo geeft een 2e uitvoering geen fout.
# flask_app en flask_app_login = namen uit de vorige versie van de scripts.
for C in flask-app flask-app-login flask_app flask_app_login; do
    if sudo docker container inspect "$C" >/dev/null 2>&1; then
        sudo docker rm -f "$C" >/dev/null     # -f = eerst stoppen, dan verwijderen
        echo "      container $C gestopt en verwijderd"
    fi
done
