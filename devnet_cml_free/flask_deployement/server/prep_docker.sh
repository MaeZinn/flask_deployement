#!/bin/bash
# ============================================================
# prep_docker.sh - server voorbereiden voor DEEL 2 (Docker)
# Waar:   CML-server ubuntu-te
# Start:  automatisch via labvm/deploy_docker.sh (dat kopieert dit script eerst
#         met scp naar ~/prep_docker.sh), of manueel:  bash prep_docker.sh
# Wat:    1. mappen aanmaken
#         2. Docker installeren (docker.io) als "docker" ontbreekt, en git
#         3. Docker-service activeren en starten (systemctl enable --now)
#         4. werking controleren: docker info + docker run --rm hello-world
#         5. geheime sleutel aanmaken (één keer)
#         6. firewall (ufw) open voor SSH, 5050 en 5555
# Mag meerdere keren draaien.
# ============================================================
set -e   # stop bij de eerste fout: geen containers starten zonder werkende Docker

DATA="$HOME/flask_data"

echo "===== [prep_docker] 1. Mappen aanmaken"
mkdir -p "$DATA/backup" "$DATA/logs"
echo "      $DATA/backup en $DATA/logs"

echo "===== [prep_docker] 2. Docker en git"
# command -v docker: geeft het pad als het programma bestaat, anders een fout
if command -v docker >/dev/null; then
    echo "      Docker is al geïnstalleerd: $(docker --version)"
else
    echo "      Docker ontbreekt -> installeren (pakket docker.io)"
    sudo apt-get -o DPkg::Lock::Timeout=300 update -y || echo "      (waarschuwing: apt-get update gaf fouten, ga verder)"
    sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 install -y docker.io
fi
command -v git >/dev/null || sudo apt-get -o DPkg::Lock::Timeout=300 install -y git

echo "===== [prep_docker] 3. Docker-service activeren en starten"
# enable = automatisch starten bij het booten, --now = ook nu meteen starten
sudo systemctl enable --now docker
echo "      docker-service: $(systemctl is-active docker)"

echo "===== [prep_docker] 4. Werking van Docker controleren"
sudo docker info --format '      Docker {{.ServerVersion}}: {{.Containers}} containers, {{.Images}} images'
sudo docker run --rm hello-world > /tmp/hello.txt && grep "Hello from Docker" /tmp/hello.txt

echo "===== [prep_docker] 5. Geheime sleutel (SECRET_KEY)"
if [ ! -f "$DATA/secret_key" ]; then
    python3 -c 'import secrets; print(secrets.token_hex(32))' > "$DATA/secret_key"
    chmod 600 "$DATA/secret_key"
    echo "      nieuwe sleutel aangemaakt"
else
    echo "      sleutel bestaat al - hergebruikt"
fi

echo "===== [prep_docker] 6. Firewall (ufw)"
# CML Free: de bestaande netwerkregels niet onnodig veranderen.
# - ufw al actief  -> alleen 22, 5050 en 5555 openzetten (SSH blijft open)
# - ufw inactief   -> niets doen, tenzij UFW_ENABLE=1 (dan eerst 22 open, daarna aan)
if command -v ufw >/dev/null; then
    if sudo ufw status | grep -q "Status: active" || [ "${UFW_ENABLE:-0}" = 1 ]; then
        sudo ufw allow 22/tcp   >/dev/null
        sudo ufw allow 5050/tcp >/dev/null
        sudo ufw allow 5555/tcp >/dev/null
        if [ "${UFW_ENABLE:-0}" = 1 ]; then sudo ufw --force enable >/dev/null; fi
        echo "      ufw actief: 22, 5050 en 5555 open"
    else
        echo "      ufw staat uit - ongewijzigd gelaten (UFW_ENABLE=1 om hem aan te zetten)"
    fi
fi

echo "===== [prep_docker] klaar"
