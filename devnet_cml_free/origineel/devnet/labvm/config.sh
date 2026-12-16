#!/bin/bash
# ============================================================
# config.sh - gemeenschappelijke instellingen voor alle LABVM-scripts
# Waar:  LABVM (of je laptop met Git Bash). Wordt NIET apart gestart,
#        maar ingelezen door de andere scripts met:  source config.sh
# Aanpassen: hier, of tijdelijk via een omgevingsvariabele, bv.
#        SERVER=10.123.0.254 SSH_PORT=22 bash labvm/deploy_venv.sh
# ============================================================

# --- Hoe bereik ik de CML-server (ubuntu-te)? ---
# In de DevNet-sandbox via de router: Static PAT 10.10.20.180:2222 -> 10.123.0.254:22
# Zit LABVM rechtstreeks in het LAN: SERVER=10.123.0.254 en SSH_PORT=22
SERVER="${SERVER:-10.10.20.180}"
SSH_PORT="${SSH_PORT:-2222}"
SSH_USER="${SSH_USER:-cisco}"

# --- Router-1: extern IP en externe poorten (Static PAT) ---
ROUTER_IP="${ROUTER_IP:-10.10.20.180}"
EXT_APP_PORT="${EXT_APP_PORT:-50505}"       # extern -> server 5050 (flask_app)
EXT_LOGIN_PORT="${EXT_LOGIN_PORT:-55555}"   # extern -> server 5555 (flask_app_login)

# --- Poorten op de server ---
APP_PORT=5050
LOGIN_PORT=5555

# --- GitHub en mappen op de server ---
REPO_URL="${REPO_URL:-https://github.com/Unluckydodo/infracloud-2026-2027.git}"
BRANCH="${BRANCH:-main}"
REPO_DIR="~/infracloud-2026-2027"   # kloon van de repo op de server
CODE_DIR="$REPO_DIR/devnet"         # map met flask_app, flask_app_login, server/

# --- Hulpfuncties ---
# ssh_srv:  commando uitvoeren op de server
# ssh_tty:  idem, maar met terminal (-t), zodat sudo een wachtwoord kan vragen
ssh_srv() { ssh -p "$SSH_PORT" -o ConnectTimeout=10 -o ServerAliveInterval=15 -o StrictHostKeyChecking=accept-new "$SSH_USER@$SERVER" "$@"; }
ssh_tty() { ssh -t -p "$SSH_PORT" -o ConnectTimeout=10 -o ServerAliveInterval=15 -o StrictHostKeyChecking=accept-new "$SSH_USER@$SERVER" "$@"; }
titel()   { echo; echo "===== $*"; }
