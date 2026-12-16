# Aanpassing voor Cisco Modeling Labs (CML) Free

Dit project komt uit de map `devnet` van
[Unluckydodo/infracloud-2026-2027](https://github.com/Unluckydodo/infracloud-2026-2027/tree/main/devnet)
(commit `b6fa30a`, 16/12/2026). Het is gemaakt voor de **Cisco DevNet-sandbox** en hier aangepast voor **CML Free**.

## Wat bleef hetzelfde

**De topologie is strikt ongewijzigd** (automatisch nagekeken: `lab/flask_lab.yaml` heeft dezelfde 5 toestellen,
dezelfde node-types, dezelfde interfaces en dezelfde 4 links als het origineel):

| Toestel | Type (node_definition) | Gebruikte interface(s) | Verbonden met |
|---|---|---|---|
| ext-conn-1 | external_connector (System Bridge) | port | router-1 E0/0 |
| router-1 | iol-xe | E0/0 (outside), E0/1 (inside) | ext-conn-1, SW2 E0/0 |
| SW2 | ioll2-xe | E0/0, E0/2, E0/3 | router-1, client-1, ubuntu-te |
| client-1 | desktop (Alpine) | eth0 – 10.123.0.253 | SW2 E0/2 |
| ubuntu-te | ubuntu | ens2 – 10.123.0.254 | SW2 E0/3 |

Ook ongewijzigd: het LAN 10.123.0.0/24, gateway 10.123.0.1, alle Static PAT-regels
(2222→22, 8080→80, 8443→443, 50505→5050, 55555→5555), de NAT-overload, de apps zelf
(`flask_app`, `flask_app_login`, templates, Dockerfiles, vaste versies in requirements.txt),
de mappen op de server (`~/venvs`, `~/flask_data`) en alle functies (venv-deployment, Docker-deployment,
persistentie, backup, status, Jenkins, 13 end-to-end-tests, 11 unit tests).

## Wat is aangepast

| Bestand | Origineel (DevNet-sandbox) | CML Free |
|---|---|---|
| *(structuur)* | alles in `devnet/` | inhoud van `devnet/` in de **root** van `flask_deployement` |
| `labvm/config.sh` | `ROUTER_IP=10.10.20.180` vast, repo Unluckydodo, `CODE_DIR=~/infracloud-2026-2027/devnet` | `ROUTER_IP` **verplicht** (DHCP), uit omgeving of `labvm/config.local.sh` (in `.gitignore`); repo `MaeZinn/flask_deployement`; `CODE_DIR=~/flask_deployement` |
| `lab/flask_lab.yaml` | E0/0 vast `__ROUTER_IP__/24` + `ip route ... 10.10.20.254`; OpenDNS; `/etc/hosts`-regel voor open-meteo; apt-bron omzetten | E0/0 `ip address dhcp` (default route uit DHCP); DNS 1.1.1.1 / 8.8.8.8 op ubuntu-te en client-1; geen open-meteo-hack, geen apt-hack. **Nodes/links ongewijzigd.** |
| `router/router-1_nat.txt` | vast IP + statische default route | `ip address dhcp`, eerst controleren (in jouw router staat alles al), Static PAT volgt `interface Ethernet0/0` |
| `network/server_netplan.yaml` | DNS 8.8.8.8, 1.1.1.1 | DNS 1.1.1.1, 8.8.8.8 (zoals op ubuntu-te) |
| `server/fix_sandbox.sh` | zette OpenDNS als DNS faalde | **wijzigt DNS nooit meer**, alleen controle; apt-bron enkel als security.ubuntu.com onbereikbaar is; open-meteo en `--redirect-443` enkel op verzoek |
| `labvm/alles_uitvoeren.sh` | weer-API-IP opzoeken + `--redirect-443` altijd | alleen controle; extra stap 0d toont wie 5050/5555 gebruikt; `FIX_OPTIES=--redirect-443` om het oude gedrag te krijgen |
| `labvm/nieuw_lab.sh` | CML op 10.10.20.161, router-IP vooraf vast | `CML=<IP CML Free-VM>` verplicht; router-IP na de start via de CML-API (`layer3_addresses`) of handmatig |
| `server/start_venv.sh` | startte altijd | stopt met uitleg als 5050/5555 al bezet is door een **onbekend** proces (geen PID-bestand van deze scripts) – niets wordt zomaar afgesloten |
| `server/prep_venv.sh`, `prep_docker.sh` | `ufw --force enable` altijd | ufw al actief → alleen 22/5050/5555 openzetten; ufw uit → ongemoeid (aanzetten met `UFW_ENABLE=1`) |
| `server/herstel_op_server.sh` | OpenDNS + vast meteo-IP, repo in submap | alleen controle, repo-root = code-map |
| `cicd/Jenkinsfile` | `APP_DIR=devnet` | `APP_DIR=.`, Script Path `cicd/Jenkinsfile` |
| `server/diagnose_cml_free.sh` | – | **nieuw**, alleen lezen: netwerk, DNS, poorten + processen, Docker, ufw, iptables |
| docs, README | 10.10.20.180, VPN, OpenDNS | `<ROUTER_IP>` (DHCP), uitleg CML Free. `TESTRESULTATEN.md` blijft het originele DevNet-verslag |

## Eerste gebruik in CML Free

```bash
git clone https://github.com/MaeZinn/flask_deployement.git
cd flask_deployement
# 1. huidig DHCP-adres van router-1 (console: show ip interface brief)
echo 'ROUTER_IP=192.168.113.133' > labvm/config.local.sh
# 2. eerst kijken wat er al draait op de server (wijzigt niets)
scp -P 2222 server/diagnose_cml_free.sh cisco@192.168.113.133:
ssh -t -p 2222 cisco@192.168.113.133 bash diagnose_cml_free.sh
# 3. SSH-sleutel, daarna deployen
bash labvm/setup_ssh_key.sh
bash labvm/deploy_venv.sh        # of: bash labvm/deploy_docker.sh
sh labvm/test_e2e.sh 192.168.113.133 50505 55555
```

## Tests in CML Free

| # | Test | Waar | Status |
|---|---|---|---|
| L1 | `bash -n` op alle scripts | laptop | OK (16/12/2026) |
| L2 | Unit tests (`python -m unittest discover -s tests -v`) met de vaste versies | laptop | OK: `Ran 11 tests ... OK` |
| L3 | Beide apps lokaal + `sh labvm/test_e2e.sh localhost 5050 5555` | laptop | OK: 13 geslaagd, 0 mislukt |
| L4 | Topologie lab-YAML vergeleken met origineel | laptop | OK: identiek |
| L5 | `config.sh` zonder ROUTER_IP stopt; met `config.local.sh` wordt het ingelezen | laptop | OK |
| C1 | `diagnose_cml_free.sh` op ubuntu-te | server | nog uit te voeren |
| C2 | `deploy_venv.sh` + `test_e2e.sh <ROUTER_IP> 50505 55555` | laptop → server | nog uit te voeren |
| C3 | `deploy_docker.sh` + e2e + `test_persistentie.sh` | laptop → server | nog uit te voeren |
| C4 | SSH (2222), NAT (`show ip nat translations`), DNS (`resolvectl status`) nog in orde na de deployment | router + server | nog uit te voeren |
