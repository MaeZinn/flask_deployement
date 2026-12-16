#!/bin/bash
# ============================================================
# config.sh - gemeenschappelijke instellingen voor alle LABVM-scripts
# Waar:  LABVM (of je laptop met Git Bash). Wordt NIET apart gestart,
#        maar ingelezen door de andere scripts met:  source config.sh
# Aanpassen: hier, in labvm/config.local.sh (staat NIET in git), of tijdelijk
#        via een omgevingsvariabele, bv.
#        ROUTER_IP=192.168.113.133 bash labvm/deploy_venv.sh
#
# CML Free: router-1 krijgt zijn externe adres (Ethernet0/0) via DHCP.
# Dat adres is NIET vast. Opzoeken op de console van router-1:
#        show ip interface brief | include Ethernet0/0
# en dan bv. in labvm/config.local.sh zetten:
#        ROUTER_IP=192.168.113.133
# ============================================================

# --- Lokale instellingen (niet in git): bv. ROUTER_IP=... ---
CONFIG_LOCAL="$(dirname "${BASH_SOURCE[0]}")/config.local.sh"
[ -f "$CONFIG_LOCAL" ] && source "$CONFIG_LOCAL"

# --- Router-1: extern IP (DHCP!) en externe poorten (Static PAT) ---
ROUTER_IP="${ROUTER_IP:-}"
if [ -z "$ROUTER_IP" ]; then
    echo "FOUT: ROUTER_IP is niet ingesteld." >&2
    echo "      router-1 krijgt zijn externe adres via DHCP (CML Free), dus er is geen vaste waarde." >&2
    echo "      Zoek het op met 'show ip interface brief' op router-1 (Ethernet0/0) en doe dan:" >&2
    echo "        echo 'ROUTER_IP=<adres>' > labvm/config.local.sh" >&2
    echo "      of start het script met  ROUTER_IP=<adres> bash labvm/..." >&2
    exit 1      # stopt het script dat config.sh inleest
fi
EXT_APP_PORT="${EXT_APP_PORT:-50505}"       # extern -> server 5050 (flask_app)
EXT_LOGIN_PORT="${EXT_LOGIN_PORT:-55555}"   # extern -> server 5555 (flask_app_login)

# --- Hoe bereik ik de CML-server (ubuntu-te)? ---
# Via de router: Static PAT <ROUTER_IP>:2222 -> 10.123.0.254:22
# Zit LABVM rechtstreeks in het LAN: SERVER=10.123.0.254 en SSH_PORT=22
SERVER="${SERVER:-$ROUTER_IP}"
SSH_PORT="${SSH_PORT:-2222}"
SSH_USER="${SSH_USER:-cisco}"

# --- Poorten op de server ---
APP_PORT=5050
LOGIN_PORT=5555

# --- GitHub en mappen op de server ---
# De inhoud van de oorspronkelijke map devnet staat in de ROOT van deze repo.
REPO_URL="${REPO_URL:-https://github.com/MaeZinn/flask_deployement.git}"
BRANCH="${BRANCH:-main}"
REPO_DIR="~/flask_deployement"      # kloon van de repo op de server
CODE_DIR="$REPO_DIR"                # map met flask_app, flask_app_login, server/

# --- Hulpfuncties ---
# ssh_srv:  commando uitvoeren op de server
# ssh_tty:  idem, maar met terminal (-t), zodat sudo een wachtwoord kan vragen
ssh_srv() { ssh -p "$SSH_PORT" -o ConnectTimeout=10 -o ServerAliveInterval=15 -o StrictHostKeyChecking=accept-new "$SSH_USER@$SERVER" "$@"; }
ssh_tty() { ssh -t -p "$SSH_PORT" -o ConnectTimeout=10 -o ServerAliveInterval=15 -o StrictHostKeyChecking=accept-new "$SSH_USER@$SERVER" "$@"; }
titel()   { echo; echo "===== $*"; }
