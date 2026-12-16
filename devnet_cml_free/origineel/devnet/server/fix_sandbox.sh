#!/bin/bash
# ============================================================
# fix_sandbox.sh - een (nieuwe of gewiste) DevNet-sandbox bruikbaar maken
# Waar:   CML-server ubuntu-te. Wordt door labvm/alles_uitvoeren.sh met scp
#         naar ~/fix_sandbox.sh gekopieerd en uitgevoerd.
# Start:  bash ~/fix_sandbox.sh [IP-van-api.open-meteo.com] [--redirect-443]
# Waarom: in de DevNet-sandbox zijn 1.1.1.1 en 8.8.8.8 geblokkeerd. Zonder DNS
#         werken git clone, apt en pip niet. Dit script lost dat op.
# Wat:    1. wachten tot cloud-init klaar is (anders is apt nog bezig)
#         2. DNS: als github.com niet opgezocht kan worden -> OpenDNS gebruiken
#         3. apt: security.ubuntu.com is geblokkeerd -> archive.ubuntu.com
#         4. weer-API: OpenDNS blokkeert api.open-meteo.com -> vast IP in /etc/hosts
#         5. (optie) poort 443 doorsturen naar 5555, als de router geen 55555 heeft:
#            de standaard-NAT van het lab stuurt 10.10.20.180:8443 al naar poort 443
# Mag meerdere keren draaien: alles wordt eerst gecontroleerd.
# ============================================================
set -e

METEO_IP=""
REDIRECT=0
for arg in "$@"; do
    case "$arg" in
        --redirect-443) REDIRECT=1 ;;
        *)              METEO_IP="$arg" ;;
    esac
done

echo "===== [fix_sandbox] 1. Wachten tot cloud-init klaar is"
# status --wait geeft exitcode <> 0 bij "error" (bv. door de DNS) -> geen probleem
timeout 600 cloud-init status --wait >/dev/null 2>&1 || true
echo "      cloud-init: $(cloud-init status 2>/dev/null | head -1)"

echo "===== [fix_sandbox] 2. DNS"
if getent hosts github.com >/dev/null; then
    echo "      DNS werkt al"
else
    IF=$(ip route show default | awk '{print $5; exit}')    # bv. ens2
    sudo resolvectl dns "$IF" 208.67.222.222 208.67.220.220
    # ook in netplan zetten, zodat het na een herstart blijft
    sudo sed -i 's/1\.1\.1\.1/208.67.222.222/; s/8\.8\.8\.8/208.67.220.220/' /etc/netplan/*.yaml
    sleep 2
    getent hosts github.com >/dev/null && echo "      OpenDNS ingesteld op $IF - github.com gevonden" \
        || { echo "      FOUT: nog steeds geen DNS"; exit 1; }
fi

echo "===== [fix_sandbox] 3. apt-bron"
if grep -rqs "security.ubuntu.com" /etc/apt/sources.list /etc/apt/sources.list.d/; then
    sudo sed -i 's#http://security.ubuntu.com#http://archive.ubuntu.com#g' \
        /etc/apt/sources.list.d/*.sources /etc/apt/sources.list 2>/dev/null || true
    echo "      security.ubuntu.com -> archive.ubuntu.com"
else
    echo "      al in orde"
fi

echo "===== [fix_sandbox] 4. Weer-API (api.open-meteo.com)"
if [ -n "$METEO_IP" ]; then
    sudo sed -i '/api\.open-meteo\.com/d' /etc/hosts        # oude regel weg
    echo "$METEO_IP api.open-meteo.com" | sudo tee -a /etc/hosts >/dev/null
    echo "      /etc/hosts: $METEO_IP api.open-meteo.com"
else
    echo "      geen IP meegegeven - overgeslagen"
fi

if [ "$REDIRECT" = 1 ]; then
    echo "===== [fix_sandbox] 5. Poort 443 -> 5555 (login-app via router-poort 8443)"
    # Alleen verkeer dat VAN BUITEN binnenkomt (-i = netwerkkaart naar de router).
    # Zonder -i zou ook het uitgaande verkeer van de containers naar poort 443
    # (bv. de weer-API) omgeleid worden naar de login-app.
    IF=$(ip route show default | awk '{print $5; exit}')
    sudo iptables -t nat -D PREROUTING -p tcp --dport 443 -j REDIRECT --to-ports 5555 2>/dev/null || true
    # -C = bestaat de regel al?  -I ... 1 = bovenaan zetten (vóór de Docker-regels)
    sudo iptables -t nat -C PREROUTING -i "$IF" -p tcp --dport 443 -j REDIRECT --to-ports 5555 2>/dev/null \
        || sudo iptables -t nat -I PREROUTING 1 -i "$IF" -p tcp --dport 443 -j REDIRECT --to-ports 5555
    echo "      iptables: 443 -> 5555 (enkel binnenkomend op $IF)"
fi

echo "===== [fix_sandbox] klaar"
