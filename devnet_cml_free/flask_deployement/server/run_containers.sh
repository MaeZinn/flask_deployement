#!/bin/bash
# ============================================================
# run_containers.sh - start beide containers met poortkoppeling (-p)
# Waar:   CML-server ubuntu-te
# Start:  automatisch via labvm/deploy_docker.sh (na het bouwen van de images
#         en na stop_containers.sh). Manueel:
#         bash ~/flask_deployement/server/run_containers.sh
# ============================================================
set -e

DATA="$HOME/flask_data"

# Alleen als api.open-meteo.com met de hand in /etc/hosts van de server staat
# (oude DevNet-workaround), geven we hem ook aan de container (--add-host).
# In CML Free werkt DNS gewoon: dan gebeurt hier niets.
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
