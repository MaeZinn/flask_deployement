#!/bin/bash
# ============================================================
# alles_uitvoeren.sh - de volledige demo met één commando, ook op een
#                      gewiste of nieuwe sandbox
# Waar:   LABVM (Ubuntu), in de root van de repo flask_deployement
# Start:  bash labvm/alles_uitvoeren.sh                  -> alles na elkaar
#         bash labvm/alles_uitvoeren.sh --pauze          -> wacht op Enter na elke stap
#         bash labvm/alles_uitvoeren.sh --met-volume-rm  -> ook volume verwijderen + backup terug
#         bash labvm/alles_uitvoeren.sh 192.168.113.133  -> extern IP van router-1 (DHCP!)
#         (zonder IP: ROUTER_IP uit labvm/config.local.sh of de omgeving)
# Stappen:
#   0. Voorbereiding: server bereikbaar? SSH-sleutel? DNS in orde? (alleen controle)
#   1. Deel 1: deployment met venv          (deploy_venv.sh)
#   2. Deel 1: testen van buitenaf          (test_e2e.sh, 13 tests)
#   3. Deel 2: deployment met Docker        (deploy_docker.sh)
#   4. Deel 2: testen van buitenaf          (test_e2e.sh, 13 tests)
#   5. Persistente data                     (test_persistentie.sh)
#   6. Gebruikers in de database            (show_db.sh)
#   7. Status: server en GitHub vergelijken (status.sh)
# set -e: stopt bij de eerste fout, zodat je meteen ziet welke stap faalt.
# ============================================================
set -e

# Altijd vanuit de root van de repo werken, waar je het script ook start
cd "$(dirname "$0")/.."

PAUZE=0
PERS_OPTIE=""
for arg in "$@"; do
    case "$arg" in
        --pauze)         PAUZE=1 ;;
        --met-volume-rm) PERS_OPTIE="--met-volume-rm" ;;
        [0-9]*.*)        export SERVER="$arg" ROUTER_IP="$arg" ;;   # een IP-adres
    esac
done
source labvm/config.sh

START=$(date +%s)
stap() {
    echo
    echo "############################################################"
    echo "###  STAP $1"
    echo "############################################################"
    if [ "$PAUZE" = 1 ]; then read -r -p "Druk op Enter om te starten..." _; fi
}

# probeer: een stap tot 3 keer uitvoeren. Valt de VPN even weg ("Connection
# reset by peer"), dan lukt het de volgende keer alsnog. Dat mag, want alle
# scripts mogen meerdere keren na elkaar draaien.
probeer() {
    for poging in 1 2 3; do
        "$@" && return 0
        echo "      !! mislukt (poging $poging/3) - opnieuw over 20 s (VPN-onderbreking?)"
        sleep 20
    done
    echo "      FOUT: 3 keer mislukt: $*"
    exit 1
}

# ------------------------------------------------------------
stap "0/7  Voorbereiding (sandbox mag volledig gewist zijn)"

titel "0a. Is de server bereikbaar op $SERVER:$SSH_PORT?"
if ! timeout 5 bash -c "echo > /dev/tcp/$SERVER/$SSH_PORT" 2>/dev/null; then
    echo "      FOUT: geen verbinding. Controleer:"
    echo "      - is het lab in CML Free gestart (router-1 en ubuntu-te groen)?"
    echo "      - is $SERVER het HUIDIGE externe IP van router-1? Het komt via DHCP en kan"
    echo "        veranderen: 'show ip interface brief' op router-1, dan: bash $0 <IP>"
    exit 1
fi
echo "      OK"

titel "0b. Inloggen zonder wachtwoord (SSH-sleutel)"
ssh_test() { ssh -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new \
                 -p "$SSH_PORT" "$SSH_USER@$SERVER" true 2>&1; }
if UIT=$(ssh_test); then
    echo "      OK: sleutel werkt al"
else
    if echo "$UIT" | grep -q "IDENTIFICATION HAS CHANGED"; then
        # nieuw lab = nieuwe server = nieuwe host-sleutel -> oude vergeten
        echo "      nieuwe server: oude host-sleutel verwijderen uit known_hosts"
        ssh-keygen -R "[$SERVER]:$SSH_PORT" >/dev/null 2>&1
    fi
    if ! ssh_test >/dev/null; then
        echo "      nog geen sleutel op de server: typ hieronder ÉÉN keer het wachtwoord van $SSH_USER"
        bash labvm/setup_ssh_key.sh
    fi
    echo "      OK: inloggen zonder wachtwoord werkt"
fi

titel "0c. Server controleren (cloud-init, DNS, apt, weer-API)"
# CML Free: DNS (1.1.1.1 / 8.8.8.8) werkt gewoon -> geen vast IP voor de weer-API
# en geen iptables-omleiding van poort 443. Alleen controleren.
# Wil je toch de oude omleiding 443 -> 5555 (router 8443)? Zet dan FIX_OPTIES=--redirect-443
scp -q -o StrictHostKeyChecking=accept-new -P "$SSH_PORT" server/fix_sandbox.sh "$SSH_USER@$SERVER:fix_sandbox.sh"
ssh_tty "bash ~/fix_sandbox.sh ${FIX_OPTIES:-}"

titel "0d. Wie gebruikt de poorten 5050 en 5555 al op de server?"
# In CML Free draaien er al Python-apps op 5050/5555. Zijn dat GEEN apps van
# deze scripts (geen PID-bestand, geen container), dan stopt start_venv.sh
# netjes met uitleg in plaats van ze zomaar af te sluiten.
ssh_tty "sudo ss -lntp | grep -E ':(5050|5555) ' || echo '      poorten 5050 en 5555 zijn vrij'"

# ------------------------------------------------------------
stap "1/7  Deel 1 - deployment met venv"
probeer bash labvm/deploy_venv.sh

titel "Welke externe poort heeft de login-app?"
if curl -sk -m 10 -o /dev/null "https://$ROUTER_IP:$EXT_LOGIN_PORT/health"; then
    echo "      OK: router stuurt $EXT_LOGIN_PORT door (Static PAT)"
elif curl -sk -m 10 -o /dev/null "https://$ROUTER_IP:8443/health"; then
    export EXT_LOGIN_PORT=8443
    echo "      LET OP: router-1 heeft nog geen regel voor 55555."
    echo "      De login-app werkt nu via https://$ROUTER_IP:8443 (8443 -> server 443 -> 5555,"
    echo "      alleen met FIX_OPTIES=--redirect-443). Voor 55555 typ je op de console van router-1:"
    echo "        enable"
    echo "        configure terminal"
    echo "        ip nat inside source static tcp 10.123.0.254 5555 interface Ethernet0/0 55555"
    echo "        end"
    echo "        write memory"
else
    echo "      FOUT: de login-app is van buitenaf niet bereikbaar"; exit 1
fi

stap "2/7  Deel 1 - testen van buitenaf (http://$ROUTER_IP:$EXT_APP_PORT, https://$ROUTER_IP:$EXT_LOGIN_PORT)"
probeer sh labvm/test_e2e.sh "$ROUTER_IP" "$EXT_APP_PORT" "$EXT_LOGIN_PORT"

stap "3/7  Deel 2 - deployment met Docker (venv-apps worden eerst gestopt)"
probeer bash labvm/deploy_docker.sh

stap "4/7  Deel 2 - testen van buitenaf"
probeer sh labvm/test_e2e.sh "$ROUTER_IP" "$EXT_APP_PORT" "$EXT_LOGIN_PORT"

stap "5/7  Persistente data (account overleeft een nieuwe deployment)"
probeer bash labvm/test_persistentie.sh $PERS_OPTIE

stap "6/7  Gebruikers in de database (wachtwoord-hash ingekort)"
probeer bash labvm/show_db.sh

stap "7/7  Status: draait de server de laatste versie van GitHub?"
probeer bash labvm/status.sh

echo
echo "============================================================"
echo "  ALLES GESLAAGD in $(( $(date +%s) - START )) seconden"
echo "  flask_app:       http://$ROUTER_IP:$EXT_APP_PORT"
echo "  flask_app_login: https://$ROUTER_IP:$EXT_LOGIN_PORT"
echo "============================================================"
