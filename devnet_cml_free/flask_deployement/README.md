# Automated Deployment of Flask Applications

> **Versie voor Cisco Modeling Labs (CML) Free.** Overgenomen uit de map `devnet` van
> [Unluckydodo/infracloud-2026-2027](https://github.com/Unluckydodo/infracloud-2026-2027/tree/main/devnet)
> en aangepast voor CML Free: router-1 krijgt zijn externe adres via **DHCP**, de DNS van de server is
> gewoon 1.1.1.1 / 8.8.8.8, en de inhoud van `devnet/` staat in de root van deze repo.
> De **topologie is ongewijzigd**. Alle aanpassingen: [docs/CML_FREE.md](docs/CML_FREE.md).

Twee Flask-apps die vanuit GitHub **automatisch** gedeployed worden op de Linux-server **ubuntu-te** (10.123.0.254) in Cisco CML:

- **Deel 1:** met een Python virtual environment (venv), gestart met `nohup`.
- **Deel 2:** met Docker-containers (`docker build` en `docker run`).

De login-database blijft bij elke nieuwe deployment bewaard: bij venv staat ze buiten de repo, bij Docker in een named volume.

Gebaseerd op de cursus *Python VENV, Flask & Docker Experiments* en op [yroosel/PythonExperiments](https://github.com/yroosel/PythonExperiments/tree/main/flask_app).

> Uitleg in eenvoudig Nederlands en de 31 evaluatievragen: [docs/UITLEG.md](docs/UITLEG.md).
> Demo-volgorde: [docs/DEMO_SPIEKBRIEF.md](docs/DEMO_SPIEKBRIEF.md). Testen: [docs/TESTRESULTATEN.md](docs/TESTRESULTATEN.md).

## De apps

| App | Poort op de server | Extern (router, Static PAT) | Wat doet ze? |
|---|---|---|---|
| `flask_app` | 5050 (HTTP) | **50505** | De startpagina toont datum/tijd, weer (Open-Meteo), een kaart en **"Versie x"**. Pagina's: `/`, `/time`, `/map`, `/weather`, `/health` |
| `flask_app_login` | 5555 (HTTPS, self-signed) | **55555** | Registreren en inloggen. Webpagina's: `/signup`, `/login`, `/account`, `/password`, `/logout`. API: `/signup/v2`, `/login/v2` (salted hash) en `/signup/v1`, `/login/v1` (plaintext, alleen als lesvoorbeeld), plus `/health` |

Login-database: SQLite, tabel `USER_HASH` met de kolommen USERNAME, SALT, HASH, ACCOUNT_CREATED, LAST_LOGIN en NUM_LOGINS. Wachtwoorden worden gehasht met PBKDF2-SHA256, elk met een eigen salt. Het pad komt uit de omgevingsvariabele `DATABASE_PATH` (standaard `data/users.db`).

## Netwerk

```
laptop / LABVM ── ext-conn-1 ── E0/0 <ROUTER_IP> (DHCP)  router-1  Dynamic NAT (PAT) + Static PAT
                                    E0/1 10.123.0.1/24
                                         │ SW2
                    client-1 10.123.0.253 (Alpine)    ubuntu-te 10.123.0.254 (Flask / Docker)
```

| Extern | Intern | Waarvoor |
|---|---|---|
| `<ROUTER_IP>:50505` | `10.123.0.254:5050` | flask_app (extern 50505, omdat 5050 in CML gereserveerd is) |
| `<ROUTER_IP>:55555` | `10.123.0.254:5555` | flask_app_login (HTTPS) |
| `<ROUTER_IP>:2222` | `10.123.0.254:22` | SSH voor de deployment |

De router-commando's staan met uitleg in [router/router-1_nat.txt](router/router-1_nat.txt).

**Specifiek voor CML Free:**
- E0/0 van router-1 krijgt zijn adres **en** de default route via DHCP (`ip address dhcp`). `<ROUTER_IP>` is dat DHCP-adres (bv. 192.168.113.133) en is **niet vast**: kijk het na met `show ip interface brief` op router-1.
- Zet het adres één keer in `labvm/config.local.sh` (staat niet in git): `echo 'ROUTER_IP=192.168.113.133' > labvm/config.local.sh`.
- ubuntu-te gebruikt gewoon 1.1.1.1 en 8.8.8.8 (systemd-resolved). De scripts **controleren** DNS, maar wijzigen hem nooit.
- De Static PAT-regels gebruiken `interface Ethernet0/0`, dus ze blijven werken als het DHCP-adres verandert.
- Voor de oude DevNet-sandbox (OpenDNS, vast IP 10.10.20.180) zie de oorspronkelijke repo.

## Mappenstructuur

```
flask_deployement/             (= inhoud van de oorspronkelijke map devnet/)
├── flask_app/                 app 1 (HTTP 5050)
│   ├── flask_app.py           code (APP_VERSION = versienummer)
│   ├── templates/  static/    HTML, CSS, afbeeldingen
│   ├── requirements.txt       vaste versies (flask==3.1.3, requests==2.34.2)
│   ├── Dockerfile             image flask-app-image
│   └── .dockerignore
├── flask_app_login/           app 2 (HTTPS 5555, SQLite-database)
│   ├── flask_app_login.py
│   ├── templates/  static/
│   ├── requirements.txt       flask==3.1.3, cryptography==51.0.1
│   ├── Dockerfile             image flask-app-login-image
│   └── .dockerignore
├── labvm/                     draait op LABVM (of je laptop met Git Bash), praat via SSH met de server
│   ├── config.sh              IP's, poorten, repo-URL (door alle scripts ingelezen)
│   ├── setup_ssh_key.sh       eenmalig: inloggen zonder wachtwoord
│   ├── deploy_venv.sh         DEEL 1: volledige deployment met venv
│   ├── deploy_docker.sh       DEEL 2: volledige deployment met Docker
│   ├── status.sh              alles in één oogopslag
│   ├── show_db.sh             gebruikers in de login-database
│   ├── test_e2e.sh            13 tests van beide apps (ook bruikbaar op Alpine)
│   └── test_persistentie.sh   bewijs: account blijft na een nieuwe deployment
├── server/                    draait OP ubuntu-te (wordt door labvm/ aangeroepen)
│   ├── prep_venv.sh           pakketten, mappen, venvs, pip install
│   ├── start_venv.sh <app>    nohup python -u app.py > log 2>&1 &  +  PID ($!)
│   ├── stop_venv.sh <app|all> één app stoppen via het PID-bestand
│   ├── prep_docker.sh         Docker installeren/starten/testen
│   ├── backup_db.sh           backup van users.db (venv + container)
│   ├── stop_containers.sh     oude containers verwijderen (alleen als ze bestaan)
│   ├── run_containers.sh      docker run -d --restart unless-stopped -p ... -v ...
│   └── status_server.sh       server-deel van status.sh
├── router/router-1_nat.txt    Cisco IOS: NAT/PAT + controlecommando's
├── network/server_netplan.yaml  netwerkconfig van ubuntu-te (ter info)
├── docs/                      UITLEG, TESTRESULTATEN, DEMO_SPIEKBRIEF
├── .gitignore                 wat NIET in git mag
└── README.md
```

**Op de server** (alles buiten de repo, dus een `git pull` raakt het niet aan):

| Wat | Waar |
|---|---|
| kopie van de repo | `~/flask_deployement` |
| venvs | `~/venvs/flask_app`, `~/venvs/flask_app_login` |
| login-database (venv) | `~/flask_data/login/users.db` |
| logs en PID's (venv) | `~/flask_data/logs/<app>.log`, `~/flask_data/run/<app>.pid` |
| geheime sleutel | `~/flask_data/secret_key` (chmod 600, nooit in git) |
| backups | `~/flask_data/backup/users_<venv/docker>_<datum>.db` |
| login-database (Docker) | named volume `flask_login_data` → `/app/data/users.db` in de container |

## Eén keer klaarzetten (LABVM of laptop met Git Bash)

```bash
git clone https://github.com/MaeZinn/flask_deployement.git
cd flask_deployement
echo 'ROUTER_IP=192.168.113.133' > labvm/config.local.sh   # HUIDIG DHCP-adres van router-1 E0/0
bash labvm/setup_ssh_key.sh      # vraagt één keer het wachtwoord van cisco@ubuntu-te
```

Zit LABVM rechtstreeks in het lab-LAN in plaats van achter de router? Gebruik dan `SERVER=10.123.0.254 SSH_PORT=22 bash labvm/...`, of pas `labvm/config.sh` aan.

## Installatie met venv (deel 1)

**Automatisch** (vanaf LABVM):
```bash
bash labvm/deploy_venv.sh
```
Dit doet: code ophalen (`git clone` of `git pull`), `server/prep_venv.sh`, backup, oude versie stoppen, beide apps starten met `nohup`, testen met `curl` en de commit vergelijken met GitHub.

**Manueel** (op een willekeurige Linux-machine):
```bash
cd flask_app
python3 -m venv venv
source venv/bin/activate
python -m pip install -r requirements.txt
python flask_app.py                 # http://localhost:5050
deactivate

cd ../flask_app_login
python3 -m venv venv && source venv/bin/activate
python -m pip install -r requirements.txt
DATABASE_PATH=~/flask_data/login/users.db SECRET_KEY=iets-geheims python flask_app_login.py   # https://localhost:5555
```

## Installatie met Docker (deel 2)

**Automatisch** (vanaf LABVM):
```bash
bash labvm/deploy_docker.sh
```
Dit doet: `server/prep_docker.sh` (via scp), `git pull`, `docker build` van beide images, de venv-apps stoppen, backup en de oude containers verwijderen, nieuwe containers starten, en controleren met `docker ps`, `docker port` en `curl`.

**Manueel** (op de server):
```bash
cd ~/flask_deployement
sudo docker build -t flask-app-image       flask_app
sudo docker build -t flask-app-login-image flask_app_login
sudo docker run -d --name flask-app --restart unless-stopped -p 5050:5050 flask-app-image
sudo docker run -d --name flask-app-login --restart unless-stopped -p 5555:5555 \
     -v flask_login_data:/app/data -e DATABASE_PATH=/app/data/users.db \
     -e SECRET_KEY="$(cat ~/flask_data/secret_key)" flask-app-login-image
```

## Persistente data

- **Het probleem:** bij een nieuwe deployment wordt de code opnieuw opgehaald en wordt de container verwijderd. Stond de database in de code-map of in de container zelf, dan zou je alle accounts kwijt zijn.
- **venv:** `DATABASE_PATH=~/flask_data/login/users.db` staat buiten de repo. `git pull` en het herstarten van de app laten dit bestand ongemoeid.
- **Docker:** het named volume `flask_login_data` wordt gemount op `/app/data`. `docker rm` verwijdert alleen de container. Het volume blijft bestaan, tot je `docker volume rm flask_login_data` doet.
- **Bewijs:** `bash labvm/test_persistentie.sh` maakt een account aan, deployt opnieuw en logt daarna weer in. Met de optie `--met-volume-rm` wordt het volume ook verwijderd en de backup daarna teruggezet.
- **Bekijken:** `bash labvm/show_db.sh`, plus `sudo docker volume ls` en `sudo docker volume inspect flask_login_data` op de server.

## Tests

```bash
sh labvm/test_e2e.sh <ROUTER_IP> 50505 55555    # extern, via de router
sh labvm/test_e2e.sh 10.123.0.254                # intern (client-1 Alpine: eerst apk add curl)
bash labvm/status.sh                             # overzicht van alles
```

## Geen geheimen in git

`.gitignore` houdt `*.db`, `data/`, `venv/`, `.venv/`, `__pycache__/`, `*.log`, `*.pid`, `.env` en `secret_key` buiten git. De `SECRET_KEY` wordt op de server aangemaakt (`~/flask_data/secret_key`) en meegegeven via een omgevingsvariabele (`-e SECRET_KEY=...`).
