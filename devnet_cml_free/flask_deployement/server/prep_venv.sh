#!/bin/bash
# ============================================================
# prep_venv.sh - server voorbereiden voor DEEL 1 (Python venv)
# Waar:   CML-server ubuntu-te (10.123.0.254)
# Start:  automatisch via labvm/deploy_venv.sh
#         of manueel op de server:  bash ~/flask_deployement/server/prep_venv.sh
# Wat:    1. Linux-pakketten installeren (enkel als ze ontbreken)
#         2. mappen aanmaken (mkdir -p)
#         3. geheime sleutel aanmaken (één keer, staat NIET in git)
#         4. per app een venv aanmaken buiten de repo-map
#         5. dependencies installeren uit requirements.txt
#         6. firewall (ufw) open voor SSH, 5050 en 5555
# Mag meerdere keren draaien: bestaande zaken worden overgeslagen of bijgewerkt.
# ============================================================

# set -e: stop het script meteen als een commando mislukt (exitcode niet 0).
# Zo start de app nooit met een half geïnstalleerde omgeving.
set -e

CODE_DIR="$(cd "$(dirname "$0")/.." && pwd)"   # root van de repo flask_deployement
VENVS="$HOME/venvs"                             # venvs BUITEN de repo-map
DATA="$HOME/flask_data"                         # database, logs, PID's, backups
APPS="flask_app flask_app_login"

echo "===== [prep_venv] 1. Linux-pakketten controleren"
ONTBREKEND=""
for PAKKET in git curl python3 python3-pip python3-venv; do
    # dpkg -s geeft een fout als het pakket niet geïnstalleerd is
    dpkg -s "$PAKKET" >/dev/null 2>&1 || ONTBREKEND="$ONTBREKEND $PAKKET"
done
if [ -n "$ONTBREKEND" ]; then
    echo "      installeren:$ONTBREKEND"
    # apt-get update mag waarschuwingen geven (bv. geblokkeerde mirror in de sandbox)
    sudo apt-get -o DPkg::Lock::Timeout=300 update -y || echo "      (waarschuwing: apt-get update gaf fouten, ga verder)"
    sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 install -y $ONTBREKEND
else
    echo "      alles is al aanwezig - niets te installeren"
fi

echo "===== [prep_venv] 2. Mappen aanmaken"
# mkdir -p: maakt de map (en bovenliggende mappen) en geeft GEEN fout als ze al bestaat
mkdir -p "$VENVS" "$DATA/login" "$DATA/logs" "$DATA/run" "$DATA/backup"
echo "      $VENVS  en  $DATA/{login,logs,run,backup}"

echo "===== [prep_venv] 3. Geheime sleutel (SECRET_KEY) voor de login-sessies"
if [ ! -f "$DATA/secret_key" ]; then
    python3 -c 'import secrets; print(secrets.token_hex(32))' > "$DATA/secret_key"
    chmod 600 "$DATA/secret_key"      # enkel de eigenaar mag lezen
    echo "      nieuwe sleutel aangemaakt in $DATA/secret_key"
else
    echo "      sleutel bestaat al - hergebruikt (anders worden alle gebruikers uitgelogd)"
fi

echo "===== [prep_venv] 4+5. venv + dependencies per app"
for APP in $APPS; do
    if [ ! -x "$VENVS/$APP/bin/python" ]; then
        echo "      venv aanmaken: $VENVS/$APP"
        python3 -m venv "$VENVS/$APP"
    else
        echo "      venv bestaat al: $VENVS/$APP"
    fi
    # "python -m pip" van de venv zelf: zo installeer je zeker IN de venv
    "$VENVS/$APP/bin/python" -m pip install --quiet --upgrade pip
    "$VENVS/$APP/bin/python" -m pip install --quiet -r "$CODE_DIR/$APP/requirements.txt"
    echo "      $APP: $("$VENVS/$APP/bin/python" -m pip show flask | grep ^Version) (Flask)"
done

echo "===== [prep_venv] 6. Firewall (ufw)"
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
else
    echo "      ufw niet aanwezig - overgeslagen"
fi

echo "===== [prep_venv] klaar"
