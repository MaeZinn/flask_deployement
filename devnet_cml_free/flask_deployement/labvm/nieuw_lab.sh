#!/bin/bash
# ============================================================
# nieuw_lab.sh - een NIEUW lab maken in CML en daarna alles installeren
# Waar:   LABVM (Ubuntu), in de root van de repo flask_deployement
# Start:  CML=<IP-van-de-CML-Free-VM> bash labvm/nieuw_lab.sh
#         (extra opties zoals --pauze gaan door naar alles_uitvoeren.sh)
# CML Free: router-1 krijgt zijn externe adres via DHCP. Het script vraagt
# dat adres na de start op aan de CML-API (layer3_addresses); lukt dat niet,
# dan typ je het zelf (console router-1: show ip interface brief).
# Gebruiker en wachtwoord in het nieuwe lab: cisco / cisco (Enter bij de vraag)
# Stappen:
#   1. inloggen op CML Free - je typt zelf je CML-gebruiker en -wachtwoord
#   2. een wachtwoord kiezen voor de gebruiker cisco in het nieuwe lab
#   3. lab/flask_lab.yaml invullen (wachtwoord, SSH-sleutel van deze LABVM)
#   4. het lab importeren en starten via de CML-API
#   5. DHCP-adres van router-1 opvragen en wachten tot de server bereikbaar is
#   6. labvm/alles_uitvoeren.sh: venv + Docker deployen en testen
# In git staan GEEN wachtwoorden: lab/flask_lab.yaml bevat alleen plaatshouders.
# ============================================================
set -e

cd "$(dirname "$0")/.."
CML="${CML:?Gebruik: CML=<IP-van-de-CML-Free-VM> bash labvm/nieuw_lab.sh}"
API="https://$CML/api/v0"
ROUTER_IP="${ROUTER_IP:-}"                  # DHCP -> pas na de start gekend
DOOR=()                                     # opties voor alles_uitvoeren.sh
for arg in "$@"; do
    case "$arg" in
        [0-9]*.*) ROUTER_IP="$arg" ;;
        *)        DOOR+=("$arg") ;;
    esac
done
titel() { echo; echo "===== $*"; }

# ------------------------------------------------------------
titel "0. Draait er al een lab op ${ROUTER_IP:-(geen ROUTER_IP opgegeven)}?"
if [ -n "$ROUTER_IP" ] && timeout 5 bash -c "echo > /dev/tcp/$ROUTER_IP/2222" 2>/dev/null; then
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
LABFILE=$(mktemp)
chmod 600 "$LABFILE"
trap 'rm -f "$LABFILE"' EXIT              # tijdelijk bestand met wachtwoord altijd weg
sed -e "s|__WACHTWOORD__|$LAB_PW|g" -e "s|__SSH_PUBLIC_KEY__|$SSH_KEY|g" \
    lab/flask_lab.yaml > "$LABFILE"
echo "      router-1: DHCP op E0/0, SSH-sleutel: ${SSH_KEY:0:30}..."

titel "4. Lab importeren en starten"
ANTWOORD=$(cml -X POST "$API/import" -H "Content-Type: application/x-yaml" --data-binary @"$LABFILE")
LAB_ID=$(echo "$ANTWOORD" | grep -oE '"id": *"[^"]+"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
if [ -z "$LAB_ID" ]; then echo "      FOUT bij importeren: $ANTWOORD"; exit 1; fi
echo "      lab aangemaakt: $LAB_ID"
cml -X PUT "$API/labs/$LAB_ID/start" -o /dev/null
echo "      lab gestart: https://$CML/lab/$LAB_ID"

titel "5. DHCP-adres van router-1 (Ethernet0/0) opvragen"
# CML leert de adressen van toestellen aan een external connector (DHCP/ARP).
ROUTER_ID=$(cml "$API/labs/$LAB_ID/nodes?data=true" | tr '{' '\n' \
            | grep '"label": *"router-1"' | grep -oE '"id": *"[^"]+"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
if [ -z "$ROUTER_IP" ] && [ -n "$ROUTER_ID" ]; then
    for i in $(seq 1 60); do
        ROUTER_IP=$(cml "$API/labs/$LAB_ID/nodes/$ROUTER_ID/layer3_addresses" \
                    | grep -oE '"ip4": *\[ *"[0-9.]+"' | grep -oE '[0-9]+(\.[0-9]+){3}' | head -1 || true)
        [ -n "$ROUTER_IP" ] && break
        sleep 10
    done
fi
if [ -z "$ROUTER_IP" ]; then
    echo "      CML gaf (nog) geen adres. Kijk op de console van router-1: show ip interface brief"
    read -r -p "      extern IP van router-1 (Ethernet0/0): " ROUTER_IP
fi
echo "      router-1 extern: $ROUTER_IP  (DHCP - kan na een herstart veranderen)"

titel "6. Wachten tot ubuntu-te via de router bereikbaar is (enkele minuten)"
for i in $(seq 1 90); do
    if timeout 5 bash -c "echo > /dev/tcp/$ROUTER_IP/2222" 2>/dev/null; then
        echo "      SSH via de router bereikbaar na ± $((i*10)) s"
        break
    fi
    [ "$i" = 90 ] && { echo "      FOUT: na 15 minuten nog niet bereikbaar - kijk in CML"; exit 1; }
    sleep 10
done

titel "7. Alles installeren en testen"
exec bash labvm/alles_uitvoeren.sh "$ROUTER_IP" "${DOOR[@]}"
