#!/bin/bash
# ============================================================
# fix_sandbox.sh - controle (en enkel indien nodig: herstel) van de server
# Waar:   CML-server ubuntu-te. Wordt door labvm/alles_uitvoeren.sh met scp
#         naar ~/fix_sandbox.sh gekopieerd en uitgevoerd.
# Start:  bash ~/fix_sandbox.sh [IP-van-api.open-meteo.com] [--redirect-443]
#
# Versie voor CML Free. In de oorspronkelijke DevNet-sandbox waren 1.1.1.1 en
# 8.8.8.8 geblokkeerd en zette dit script OpenDNS. In CML Free werken 1.1.1.1
# en 8.8.8.8 wel (systemd-resolved, stub 127.0.0.53). Daarom:
#   - DNS wordt alleen GECONTROLEERD, nooit gewijzigd (geen risico op een
#     kapotte naamresolutie). Werkt DNS niet, dan stopt het script met uitleg.
#   - apt-bron: alleen omzetten als security.ubuntu.com niet opgezocht kan worden.
#   - weer-API in /etc/hosts: alleen als je zelf een IP meegeeft.
#   - poort 443 -> 5555 (iptables): alleen met de optie --redirect-443.
# Wat:    1. wachten tot cloud-init klaar is (anders is apt nog bezig)
#         2. DNS controleren
#         3. apt-bron controleren
#         4. (optie) weer-API vast IP in /etc/hosts
#         5. (optie) poort 443 doorsturen naar 5555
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
# status --wait geeft exitcode <> 0 bij "error" -> geen probleem
timeout 600 cloud-init status --wait >/dev/null 2>&1 || true
echo "      cloud-init: $(cloud-init status 2>/dev/null | head -1)"

echo "===== [fix_sandbox] 2. DNS (alleen controle, er wordt niets gewijzigd)"
if getent hosts github.com >/dev/null; then
    echo "      DNS werkt: github.com gevonden"
else
    IF=$(ip route show default | awk '{print $5; exit}')
    echo "      FOUT: github.com kan niet opgezocht worden. Controleer (er is niets aangepast):"
    echo "        resolvectl status $IF        (verwacht: DNS Servers 1.1.1.1 8.8.8.8)"
    echo "        ip route                     (verwacht: default via 10.123.0.1)"
    echo "        ping -c2 1.1.1.1             (lukt dit niet: NAT op router-1 controleren)"
    exit 1
fi

echo "===== [fix_sandbox] 3. apt-bron"
if grep -rqs "security.ubuntu.com" /etc/apt/sources.list /etc/apt/sources.list.d/ \
   && ! getent hosts security.ubuntu.com >/dev/null; then
    sudo sed -i 's#http://security.ubuntu.com#http://archive.ubuntu.com#g' \
        /etc/apt/sources.list.d/*.sources /etc/apt/sources.list 2>/dev/null || true
    echo "      security.ubuntu.com onbereikbaar -> archive.ubuntu.com"
else
    echo "      in orde - niets gewijzigd"
fi

echo "===== [fix_sandbox] 4. Weer-API (api.open-meteo.com)"
if [ -n "$METEO_IP" ]; then
    sudo sed -i '/api\.open-meteo\.com/d' /etc/hosts        # oude regel weg
    echo "$METEO_IP api.open-meteo.com" | sudo tee -a /etc/hosts >/dev/null
    echo "      /etc/hosts: $METEO_IP api.open-meteo.com"
elif getent hosts api.open-meteo.com >/dev/null; then
    echo "      api.open-meteo.com wordt gewoon via DNS gevonden - niets te doen"
else
    echo "      LET OP: api.open-meteo.com niet gevonden (weerbericht zal leeg blijven)"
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
