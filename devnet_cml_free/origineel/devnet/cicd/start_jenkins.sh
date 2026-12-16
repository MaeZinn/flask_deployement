#!/bin/bash
# ============================================================
# start_jenkins.sh - Jenkins starten in een Docker-container (lab 6.3.6)
# Waar:   een Linux-machine met Docker: LABVM/DEVASC VM, of de CML-server ubuntu-te
# Start:  bash cicd/start_jenkins.sh            -> Jenkins op poort 8080
#         HOSTPOORT=80 bash cicd/start_jenkins.sh  (op ubuntu-te: router-PAT 8080 -> 80,
#                                                   dan extern http://10.10.20.180:8080)
# Wat:    1. oude Jenkins-container verwijderen (alleen als hij bestaat)
#         2. Jenkins starten met:
#            - volume jenkins-data  : jobs en instellingen blijven bewaard
#            - docker.sock          : Jenkins mag de Docker-engine van de host gebruiken
#              (zo kan een job "docker build" en "docker run" doen)
#         3. Docker-CLI in de Jenkins-container installeren
#         4. het eerste admin-wachtwoord tonen (nodig om Jenkins te ontgrendelen)
# ============================================================
set -e

HOSTPOORT="${HOSTPOORT:-8080}"
NAAM="jenkins_server"

echo "===== 1. Oude Jenkins-container verwijderen (indien aanwezig)"
if sudo docker container inspect "$NAAM" >/dev/null 2>&1; then
    sudo docker rm -f "$NAAM" >/dev/null && echo "      $NAAM verwijderd"
fi

echo "===== 2. Jenkins starten (poort $HOSTPOORT -> 8080 in de container)"
# -u root: nodig om /var/run/docker.sock te mogen gebruiken in dit lab
sudo docker run -d --name "$NAAM" --restart unless-stopped -u root \
    -p "$HOSTPOORT:8080" \
    -v jenkins-data:/var/jenkins_home \
    -v /var/run/docker.sock:/var/run/docker.sock \
    jenkins/jenkins:lts >/dev/null

echo "===== 3. Docker-CLI van de host in de Jenkins-container kopiëren"
# Zoals in lab 6.3.6 ("-v \$(which docker):/usr/bin/docker"): dezelfde versie als de
# Docker-engine van de host, dus geen versieconflicten.
sudo docker cp "$(command -v docker)" "$NAAM:/usr/local/bin/docker"
sudo docker exec "$NAAM" docker --version
sudo docker exec "$NAAM" docker ps --format '      container: {{.Names}}' | head -5

echo "===== 4. Wachten op het eerste admin-wachtwoord"
for i in $(seq 1 30); do
    if sudo docker exec "$NAAM" test -f /var/jenkins_home/secrets/initialAdminPassword; then
        echo "      Open http://<IP>:$HOSTPOORT en plak dit wachtwoord:"
        sudo docker exec "$NAAM" cat /var/jenkins_home/secrets/initialAdminPassword
        exit 0
    fi
    sleep 5
done
echo "      Jenkins is nog niet klaar: sudo docker logs $NAAM"
