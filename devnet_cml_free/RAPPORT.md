# Rapport – devnet → flask_deployement (CML Free)

Datum: 16/12/2026. **Er is niets naar GitHub gepusht** en niets op router-1 of ubuntu-te uitgevoerd.
Alles staat in deze zip.

## Inhoud van de zip

| Map / bestand | Wat |
|---|---|
| `flask_deployement/` | klaar om te committen: de inhoud van `devnet/`, aangepast voor CML Free |
| `origineel/devnet/` | ongewijzigde kopie van de bron (ter vergelijking) |
| `wijzigingen.diff` | alle wijzigingen ten opzichte van het origineel (`git apply`-formaat) |
| `RAPPORT.md` | dit document |

Uitleg per gewijzigd bestand: `flask_deployement/docs/CML_FREE.md`.

## Fase 1 – Audit

**Bronrepo** `Unluckydodo/infracloud-2026-2027`, map `devnet/`, branch `main`, commit `b6fa30a`
(16/12/2026): 61 bestanden, ± 313 KB.
- `flask_app/` (HTTP 5050: datum/tijd, weer via Open-Meteo, kaart, `/health`) en `flask_app_login/`
  (HTTPS 5555 self-signed, SQLite, PBKDF2-SHA256). Elk met een Dockerfile en vaste versies:
  Flask 3.1.3, requests 2.34.2, cryptography 51.0.1.
- `labvm/`: scripts voor de laptop (via SSH): `deploy_venv.sh`, `deploy_docker.sh`, `alles_uitvoeren.sh`,
  `nieuw_lab.sh` (CML-API), `status.sh`, `show_db.sh`, `test_e2e.sh` (13 tests) en `test_persistentie.sh`.
- `server/`: scripts die op ubuntu-te draaien (prep, start/stop met PID, Docker, backup, status, herstel).
- `lab/flask_lab.yaml`: de CML-topologie, `router/router-1_nat.txt`, `network/server_netplan.yaml`.
- `cicd/`: Jenkins + Jenkinsfile. `tests/`: 11 unit tests. `docs/`: uitleg, demo en testverslag.
- Geen geheimen in de bron. Wachtwoorden zijn plaatshouders (`__WACHTWOORD__`), en `SECRET_KEY` wordt
  op de server aangemaakt.

**Doelrepo** `MaeZinn/flask_deployement`: **leeg** (geen commits, geen branch). Er zijn dus geen conflicten.
Bij de eerste push wordt `main` aangemaakt.

**DevNet-specifieke punten die niet passen bij CML Free:** vast extern IP 10.10.20.180 met
gateway 10.10.20.254, OpenDNS omdat 1.1.1.1 en 8.8.8.8 daar geblokkeerd waren, een vast IP voor
api.open-meteo.com in `/etc/hosts`, een omweg voor de apt-bron, CML-API op 10.10.20.161 en een VPN.
Alles is aangepast **zonder de topologie te wijzigen**. De vergelijking met het origineel is
automatisch nagekeken: 5 toestellen, 4 links, dezelfde interfaces.

**CML Free en de topologie:** in het lab zitten 4 "echte" nodes (iol-xe, ioll2-xe, desktop en
ubuntu) plus 1 external connector. Dat past binnen de limiet van CML Free (5 nodes). Ik heb **geen
incompatibiliteit gevonden waarvoor de topologie zou moeten veranderen.**

## Tests die ik heb uitgevoerd (lokaal, Windows + Git Bash, Python 3.15)

- `bash -n` op alle 26 scripts: OK.
- Unit tests met de vaste versies: `Ran 11 tests ... OK`.
- Beide apps lokaal gestart, daarna `test_e2e.sh localhost 5050 5555`: **13 geslaagd, 0 mislukt**.
- `config.sh`: zonder ROUTER_IP stopt het script met uitleg. `config.local.sh` wordt ingelezen
  en staat in `.gitignore`.
- Lab-YAML: topologie identiek aan het origineel.

Niet getest: alles wat de echte CML-omgeving nodig heeft (Docker, router en server). Daarvoor
dienen de vragen hieronder.

## Fase 2 – Open vragen (voor de deployment op de echte server)

1. **Bevat jouw CML Free-lab dezelfde 5 toestellen?** (ext-conn-1, router-1, **SW2**, **client-1**,
   ubuntu-te). Je beschrijving noemt alleen router-1 en ubuntu-te. Ontbreken SW2 of client-1, dan
   wijk ik niet af van de topologie zonder jouw akkoord.
2. **Welke Python-apps draaien nu al op 5050 en 5555?** Draaien ze vanuit de oude scripts
   (`~/flask_data/run/*.pid`), dan stoppen de nieuwe scripts ze netjes, en blijft de database in
   `~/flask_data` bewaard. Is het iets anders, dan weigert `start_venv.sh` te starten in plaats van
   ze af te sluiten.
3. **Is Docker al geïnstalleerd op ubuntu-te?** Nodig voor deel 2. `prep_docker.sh` installeert
   `docker.io` als het ontbreekt.
4. **Hoe gebruik je deze scripts: vanaf de Windows-laptop (Git Bash) of vanaf een Linux-VM?**
   Bereikt die machine 192.168.113.x rechtstreeks (VMware-NAT-netwerk)?
5. **Wat is het IP van de CML Free-VM?** Alleen nodig voor `labvm/nieuw_lab.sh` (nieuw lab via de API).

**Diagnose (alleen lezen, verandert niets):**

| # | Machine | Commando | Verwacht | Waarom |
|---|---|---|---|---|
| D1 | router-1 (console) | `show ip interface brief` | E0/0 = huidig DHCP-adres, E0/1 = 10.123.0.1 | ROUTER_IP voor de scripts |
| D2 | router-1 | `show running-config \| include nat` | inside/outside, overload, 5 static-regels | NAT bevestigen (niets wijzigen) |
| D3 | ubuntu-te | `bash diagnose_cml_free.sh` (zie hieronder) | poorten, processen, DNS, Docker, ufw | vraag 2 en 3 beantwoorden zonder iets te veranderen |
| D4 | ubuntu-te | `cat ~/flask_data/run/*.pid 2>/dev/null; ls ~` | PID's van de oude scripts, of niets | zien of de apps op 5050/5555 van deze scripts zijn |

D3 uitvoeren vanaf de laptop, in de map `flask_deployement`:
```
scp -P 2222 server/diagnose_cml_free.sh cisco@<ROUTER_IP>:
ssh -t -p 2222 cisco@<ROUTER_IP> bash diagnose_cml_free.sh
```

## Fase 3 – Plan (wat nog moet gebeuren, alleen met jouw akkoord)

1. **GitHub (jij beslist):** de inhoud van `flask_deployement/` in de root van je repo zetten.
   Committen en pushen naar `main` doe je zelf, of doe ik op je uitdrukkelijke vraag. Geen bestanden
   worden overschreven, want de repo is leeg.
2. **Op de laptop:** `echo 'ROUTER_IP=<DHCP-adres>' > labvm/config.local.sh` en daarna
   `bash labvm/setup_ssh_key.sh`.
3. **Op de server:** eerst D3. Daarna `bash labvm/deploy_venv.sh` en `deploy_docker.sh`. De router
   blijft zoals hij is: er is geen enkel router-commando nodig, want de NAT-regels staan er al.
4. **Tests:** `test_e2e.sh <ROUTER_IP> 50505 55555`, `test_persistentie.sh` en `status.sh`. Daarna
   controleren dat SSH via 2222, `show ip nat translations` en `resolvectl status` nog in orde zijn.

**Gevolgen voor SSH, NAT en DNS:** er komt geen enkele wijziging op de router. DNS wordt nooit
aangepast door de scripts. ufw wordt niet aangezet als hij uit staat. De iptables-omleiding
443→5555 gebeurt alleen met `FIX_OPTIES=--redirect-443`.
