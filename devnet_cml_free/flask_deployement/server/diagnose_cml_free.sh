#!/bin/bash
# ============================================================
# diagnose_cml_free.sh - ALLEEN LEZEN: toestand van ubuntu-te vóór de deployment
# Waar:   CML-server ubuntu-te (console of: ssh -p 2222 cisco@<ROUTER_IP>)
# Start:  bash diagnose_cml_free.sh            (sudo vraagt eventueel je wachtwoord)
# Wat:    netwerk, DNS, luisterende poorten + welk proces erachter zit,
#         Python-processen, systemd-diensten, Docker, ufw, iptables-NAT.
# Dit script WIJZIGT NIETS. Er worden geen wachtwoorden of sleutels getoond.
# ============================================================
titel() { echo; echo "===== $*"; }

titel "1. Host en netwerk"
echo "hostname: $(hostname)   gebruiker: $(whoami)"
ip -br addr
ip route

titel "2. DNS"
resolvectl dns 2>/dev/null || cat /etc/resolv.conf
getent hosts github.com >/dev/null && echo "github.com: OK" || echo "github.com: NIET gevonden"
getent hosts api.open-meteo.com >/dev/null && echo "api.open-meteo.com: OK" || echo "api.open-meteo.com: NIET gevonden"
grep -n "open-meteo" /etc/hosts || echo "(geen open-meteo-regel in /etc/hosts)"

titel "3. Luisterende TCP-poorten en processen"
sudo ss -lntp

titel "4. Wie zit er achter 22, 80, 443, 5050, 5555?"
for P in 22 80 443 5050 5555; do
    LIJN=$(sudo ss -lntp | grep -E "[:.]$P[[:space:]]")
    if [ -z "$LIJN" ]; then echo "poort $P: vrij"; continue; fi
    echo "poort $P:"
    for PID in $(echo "$LIJN" | grep -oE 'pid=[0-9]+' | cut -d= -f2 | sort -u); do
        echo "   PID $PID  cwd=$(sudo readlink /proc/$PID/cwd)"
        ps -o pid,ppid,user,etime,cmd -p "$PID" | tail -1 | sed 's/^/   /'
        UNIT=$(systemctl status "$PID" 2>/dev/null | head -1)
        [ -n "$UNIT" ] && echo "   systemd: $UNIT"
    done
done

titel "5. Alle Python-processen"
ps -eo pid,ppid,user,etime,cmd | grep -E "[p]ython" || echo "(geen)"

titel "6. Draaiende diensten (systemd)"
systemctl list-units --type=service --state=running --no-pager --no-legend

titel "7. Bestaande mappen van de deployment-scripts"
ls -ld ~/flask_deployement ~/infracloud-2026-2027 ~/venvs ~/flask_data 2>&1
ls ~/flask_data/run 2>/dev/null && echo "(PID-bestanden hierboven)"

titel "8. Docker"
if command -v docker >/dev/null; then
    sudo docker ps -a --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
    sudo docker volume ls
else
    echo "Docker is niet geïnstalleerd"
fi

titel "9. Firewall en NAT-regels op de server"
sudo ufw status verbose 2>/dev/null || echo "ufw niet aanwezig"
sudo iptables -t nat -S PREROUTING 2>/dev/null

titel "10. Systeem"
lsb_release -ds 2>/dev/null; python3 --version; df -h / | tail -1; free -h | head -2
