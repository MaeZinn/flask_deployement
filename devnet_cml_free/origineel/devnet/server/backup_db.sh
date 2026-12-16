#!/bin/bash
# ============================================================
# backup_db.sh - backup van de login-database (users.db), vóór we iets stoppen
#                of verwijderen
# Waar:   CML-server ubuntu-te
# Start:  automatisch via labvm/deploy_venv.sh en labvm/deploy_docker.sh
#         manueel:  bash ~/infracloud-2026-2027/devnet/server/backup_db.sh
# Backups komen in ~/flask_data/backup/ (met datum en uur in de naam).
# ============================================================
set -e

DATA="$HOME/flask_data"
BACKUP="$DATA/backup"
STAMP=$(date +%Y%m%d_%H%M%S)
mkdir -p "$BACKUP"

# 1. venv-versie: de database staat buiten de repo
if [ -f "$DATA/login/users.db" ]; then
    cp "$DATA/login/users.db" "$BACKUP/users_venv_$STAMP.db"
    echo "      backup venv-database:   $BACKUP/users_venv_$STAMP.db"
fi

# 2. Docker-versie: de database staat in het volume flask_login_data.
#    docker cp haalt het bestand uit de container (werkt ook als hij gestopt is).
if command -v docker >/dev/null && sudo docker container inspect flask-app-login >/dev/null 2>&1; then
    if sudo docker cp flask-app-login:/app/data/users.db "$BACKUP/users_docker_$STAMP.db" 2>/dev/null; then
        sudo chown "$(id -u):$(id -g)" "$BACKUP/users_docker_$STAMP.db"
        echo "      backup Docker-database: $BACKUP/users_docker_$STAMP.db"
    fi
fi
ls "$BACKUP" >/dev/null   # bestaat de map? (set -e stopt anders hier)
