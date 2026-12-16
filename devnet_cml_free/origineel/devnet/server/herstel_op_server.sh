#!/bin/bash
# ============================================================
# herstel_op_server.sh - alles terugzetten RECHTSTREEKS op ubuntu-te
# Voor als de server gewist is en je geen LABVM bij de hand hebt.
# Waar:   CML-server ubuntu-te (console in CML)
# Eerst (de repo staat er na een wipe nog niet):
#     sudo resolvectl dns ens2 208.67.222.222
#     git clone https://github.com/Unluckydodo/infracloud-2026-2027
# Start:
#     bash ~/infracloud-2026-2027/devnet/server/herstel_op_server.sh
# Wat:    sandbox (DNS, apt, weer-API) -> code bijwerken -> venv voorbereiden
#         -> Docker installeren -> images bouwen -> containers starten -> test
# Mag meerdere keren draaien.
# ============================================================
set -e

CODE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO_DIR="$(cd "$CODE_DIR/.." && pwd)"
METEO_IP="188.40.99.226"     # api.open-meteo.com (OpenDNS blokkeert die naam)
titel() { echo; echo "===== $*"; }

titel "1. Sandbox bruikbaar maken (DNS, apt-bron, weer-API)"
bash "$CODE_DIR/server/fix_sandbox.sh" "$METEO_IP"

titel "2. Laatste versie van GitHub"
git -C "$REPO_DIR" pull --ff-only
git -C "$REPO_DIR" log -1 --format='      versie: %h %s'

titel "3. Deel 1: venv voorbereiden (pakketten, venvs, requirements)"
bash "$CODE_DIR/server/prep_venv.sh"

titel "4. Deel 2: Docker installeren en testen"
bash "$CODE_DIR/server/prep_docker.sh"

titel "5. Images bouwen"
(cd "$CODE_DIR/flask_app"       && sudo docker build -t flask-app-image .)
(cd "$CODE_DIR/flask_app_login" && sudo docker build -t flask-app-login-image .)

titel "6. venv-apps en oude containers stoppen, nieuwe containers starten"
bash "$CODE_DIR/server/stop_venv.sh" all || true
bash "$CODE_DIR/server/stop_containers.sh" || true
bash "$CODE_DIR/server/run_containers.sh"

titel "7. Controle"
sleep 6
sudo docker ps --filter name=flask-app --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
curl -s  -o /dev/null -w '      http://localhost:5050/health   -> HTTP %{http_code}\n' http://localhost:5050/health
curl -sk -o /dev/null -w '      https://localhost:5555/health  -> HTTP %{http_code}\n' https://localhost:5555/health

titel "KLAAR. Extern: http://10.10.20.180:50505  en  https://10.10.20.180:55555"
echo "      Vraag 4: bash $CODE_DIR/server/vraag4_poort_vrijmaken.sh"
