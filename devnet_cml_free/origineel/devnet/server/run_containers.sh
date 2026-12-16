#!/bin/bash
# ============================================================
# run_containers.sh - start beide containers met poortkoppeling (-p)
# Waar:   CML-server ubuntu-te
# Start:  automatisch via labvm/deploy_docker.sh (na het bouwen van de images
#         en na stop_containers.sh). Manueel:
#         bash ~/infracloud-2026-2027/devnet/server/run_containers.sh
# ============================================================
set -e

DATA="$HOME/flask_data"

# Extra voor de DevNet-sandbox: de DNS daar (OpenDNS) blokkeert api.open-meteo.com.
# Staat die naam in /etc/hosts van de server, geef hem dan ook aan de container
# (--add-host), anders werkt het weerbericht niet. In een gewoon lab: niets.
ADD_HOST=""
OM_IP=$(awk '$2=="api.open-meteo.com"{print $1; exit}' /etc/hosts)
[ -n "$OM_IP" ] && ADD_HOST="--add-host api.open-meteo.com:$OM_IP"

# flask_app
#   -d                         : op de achtergrond (detached)
#   --restart unless-stopped   : opnieuw starten na een crash of reboot
#   -p 5050:5050               : poort 5050 van de SERVER -> poort 5050 in de CONTAINER
sudo docker run -d --name flask-app --restart unless-stopped \
    -p 5050:5050 $ADD_HOST \
    flask-app-image >/dev/null
echo "      flask-app gestart       (server 5050 -> container 5050)"

# flask_app_login
#   -v flask_login_data:/app/data  : named volume -> database blijft na docker rm
#   -e DATABASE_PATH / SECRET_KEY  : instellingen via omgevingsvariabelen (niet in git)
sudo docker run -d --name flask-app-login --restart unless-stopped \
    -p 5555:5555 \
    -v flask_login_data:/app/data \
    -e DATABASE_PATH=/app/data/users.db \
    -e SECRET_KEY="$(cat "$DATA/secret_key")" \
    flask-app-login-image >/dev/null
echo "      flask-app-login gestart (server 5555 -> container 5555, volume flask_login_data)"
