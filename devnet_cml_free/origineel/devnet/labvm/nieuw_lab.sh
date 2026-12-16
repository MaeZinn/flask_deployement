#!/bin/bash
# ============================================================
# nieuw_lab.sh - een NIEUW lab maken in CML en daarna alles installeren
# Waar:   LABVM (Ubuntu), in de map devnet van de repo
# Start:  bash labvm/nieuw_lab.sh                -> router krijgt 10.10.20.180
#         bash labvm/nieuw_lab.sh 10.10.20.181   -> ander extern IP voor de router
#         (extra opties zoals --pauze gaan door naar alles_uitvoeren.sh)
# Gebruiker en wachtwoord in het nieuwe lab: cisco / cisco (Enter bij de vraag)
# Stappen:
#   1. inloggen op CML (10.10.20.161) - je typt zelf je CML-gebruiker en -wachtwoord
#   2. een wachtwoord kiezen voor de gebruiker cisco in het nieuwe lab
#   3. lab/flask_lab.yaml invullen (IP, wachtwoord, SSH-sleutel van deze LABVM)
#   4. het lab importeren en starten via de CML-API
#   5. wachten tot router en server bereikbaar zijn
#   6. labvm/alles_uitvoeren.sh: venv + Docker deployen en testen
# In git staan GEEN wachtwoorden: lab/flask_lab.yaml bevat alleen plaatshouders.
# ============================================================
set -e

cd "$(dirname "$0")/.."
CML="${CML:-10.10.20.161}"
API="https://$CML/api/v0"
ROUTER_IP=10.10.20.180
DOOR=()                                     # opties voor alles_uitvoeren.sh
for arg in "$@"; do
    case "$arg" in
        [0-9]*.*) ROUTER_IP="$arg" ;;
        *)        DOOR+=("$arg") ;;
    esac
done
titel() { echo; echo "===== $*"; }

# ------------------------------------------------------------
titel "0. Draait er al een lab op $ROUTER_IP?"
if timeout 5 bash -c "echo > /dev/tcp/$ROUTER_IP/2222" 2>/dev/null; then
    echo "      Ja: router en server antwoorden al. Geen nieuw lab nodig."
    exec bash labvm/alles_uitvoeren.sh "$ROUTER_IP" "${DOOR[@]}"
fi
echo "      Nee -> nieuw lab maken"

titel "1. Inloggen op CML ($CML)"
if [ -z "$CML_TOKEN" ]; then
    read -r -p "      CML-gebruiker: " CML_USER
    read -r -s -p "      CML-wachtwoord: " CML_PASS; echo
    # aanhalingstekens en \ veilig maken voor JSON
    U=$(printf '%s' "$CML_USER" | sed 's/[\\"]/\\&/g')
    P=$(printf '%s' "$CML_PASS" | sed 's/[\\"]/\\&/g')
    CML_TOKEN=$(curl -sk -m 20 -X POST "$API/authenticate" -H "Content-Type: application/json" \
                     -d "{\"username\":\"$U\",\"password\":\"$P\"}" | tr -d '"')
    unset CML_PASS P
fi
cml() { curl -sk -m 60 -H "Authorization: Bearer $CML_TOKEN" "$@"; }
if [ "$(cml -o /dev/null -w '%{http_code}' "$API/labs")" != "200" ]; then
    echo "      FOUT: inloggen op CML mislukt (gebruiker/wachtwoord? VPN?)"; exit 1
fi
echo "      OK"

titel "2. Wachtwoord voor de gebruiker cisco in het nieuwe lab"
echo "      (router-1, SW2 en ubuntu-te; Enter = cisco)"
read -r -s -p "      wachtwoord [cisco]: " LAB_PW; echo
LAB_PW="${LAB_PW:-cisco}"
if ! [[ "$LAB_PW" =~ ^[A-Za-z0-9._-]{4,}$ ]]; then
    echo "      FOUT: minstens 4 tekens, enkel letters, cijfers, . _ -"; exit 1
fi

titel "3. Labbestand invullen"
[ -f ~/.ssh/id_ed25519 ] || ssh-keygen -q -t ed25519 -N "" -f ~/.ssh/id_ed25519
SSH_KEY=$(cat ~/.ssh/id_ed25519.pub)
METEO_IP=$(getent ahostsv4 api.open-meteo.com 2>/dev/null | awk 'NR==1{print $1}' || true)
[ -n "$METEO_IP" ] || METEO_IP=$(nslookup api.open-meteo.com 1.1.1.1 2>/dev/null | tr -d '\r' \
    | awk '/^Name:/{f=1} f' | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -1 || true)
[ -n "$METEO_IP" ] || METEO_IP=188.40.99.226
LABFILE=$(mktemp)
chmod 600 "$LABFILE"
trap 'rm -f "$LABFILE"' EXIT              # tijdelijk bestand met wachtwoord altijd weg
sed -e "s|__WACHTWOORD__|$LAB_PW|g" -e "s|__ROUTER_IP__|$ROUTER_IP|g" \
    -e "s|__SSH_PUBLIC_KEY__|$SSH_KEY|g" -e "s|__METEO_IP__|$METEO_IP|g" \
    lab/flask_lab.yaml > "$LABFILE"
echo "      router-1: $ROUTER_IP, SSH-sleutel: ${SSH_KEY:0:30}..., weer-API: $METEO_IP"

titel "4. Lab importeren en starten"
ANTWOORD=$(cml -X POST "$API/import" -H "Content-Type: application/x-yaml" --data-binary @"$LABFILE")
LAB_ID=$(echo "$ANTWOORD" | grep -oE '"id": *"[^"]+"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
if [ -z "$LAB_ID" ]; then echo "      FOUT bij importeren: $ANTWOORD"; exit 1; fi
echo "      lab aangemaakt: $LAB_ID"
cml -X PUT "$API/labs/$LAB_ID/start" -o /dev/null
echo "      lab gestart: https://$CML/lab/$LAB_ID"

titel "5. Wachten tot router-1 en ubuntu-te klaar zijn (enkele minuten)"
for i in $(seq 1 90); do
    if timeout 5 bash -c "echo > /dev/tcp/$ROUTER_IP/2222" 2>/dev/null; then
        echo "      SSH via de router bereikbaar na ± $((i*10)) s"
        break
    fi
    [ "$i" = 90 ] && { echo "      FOUT: na 15 minuten nog niet bereikbaar - kijk in CML"; exit 1; }
    sleep 10
done

titel "6. Alles installeren en testen"
exec bash labvm/alles_uitvoeren.sh "$ROUTER_IP" "${DOOR[@]}"
