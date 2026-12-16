# Uitleg: Automated Deployment of Flask Applications

> **CML Free:** `<ROUTER_IP>` = het DHCP-adres van Ethernet0/0 van router-1 (bv. 192.168.113.133, niet vast).
> De passages over de DevNet-sandbox (OpenDNS, vaste gateway 10.10.20.254, VPN) gelden niet meer in CML Free:
> daar komt de default route uit DHCP en werkt DNS 1.1.1.1 / 8.8.8.8 gewoon. Zie [CML_FREE.md](CML_FREE.md).

Dit document is in eenvoudig Nederlands geschreven, zodat je alles live kan tonen en uitleggen.

**Afspraken in dit document:**
- `LABVM$` betekent: typ dit op LABVM of in Git Bash op je laptop, in de map `~/flask_deployement`.
- `server$` betekent: typ dit op ubuntu-te. Dat kan in de CML-console, of na `ssh -p 2222 cisco@<ROUTER_IP>`.
- `router-1#` betekent: typ dit in de console van router-1.

**Je echte waarden:**

| Wat | Waarde |
|---|---|
| Router-1 extern IP (E0/0) | <ROUTER_IP> (CML Free: via DHCP, nu bv. 192.168.113.133, gateway 192.168.113.2) |
| Router-1 intern (E0/1) | 10.123.0.1/24 |
| Server ubuntu-te | 10.123.0.254, gebruiker `cisco` |
| Interne client | client-1 (Alpine) 10.123.0.253 |
| flask_app | server 5050, extern 50505 (HTTP) |
| flask_app_login | server 5555, extern 55555 (HTTPS) |
| SSH naar de server | extern 2222, server 22 |
| GitHub | https://github.com/MaeZinn/flask_deployement (inhoud van `devnet` in de root) |

---

## 1. Het hele project in 10 zinnen

1. Ik heb twee Flask-apps: `flask_app` (datum, weer, kaart en versienummer) en `flask_app_login` (registreren en inloggen met een SQLite-database).
2. De code staat op GitHub, zodat elke server dezelfde versie kan ophalen.
3. Vanaf LABVM start ik met één script de volledige deployment op de CML-server ubuntu-te, via SSH.
4. In deel 1 krijgt elke app een eigen Python virtual environment (venv) en draait ze met `nohup` op de achtergrond.
5. In deel 2 bouw ik met een Dockerfile per app een image, en start ik er een container van met `docker run`.
6. Mijn scripts zijn opgesplitst: wat in `labvm/` staat, draait op LABVM en stuurt via SSH de scripts in `server/` aan, die op de server draaien.
7. Elk script gebruikt `set -e`: bij een fout stopt het meteen, zodat er nooit een half geïnstalleerde app start.
8. Router-1 doet Dynamic NAT (PAT), zodat de server internet heeft (GitHub, apt, pip, Docker Hub), en Static PAT, zodat buitenstaanders de apps bereiken op <ROUTER_IP>:50505 en :55555.
9. De login-database staat buiten de code (venv) of in een Docker-volume, zodat accounts een nieuwe deployment overleven.
10. Een wijziging (bv. "Versie 1.1" → "Versie 1.2") rol ik uit met `git commit`, `git push` en `bash labvm/deploy_docker.sh`, en ik bewijs het met `curl` en door de commit-ID's te vergelijken.

---

## 2. Netwerkpad (ASCII-schema)

```
 externe client (laptop/LABVM, in het netwerk van ext-conn-1)
        |  http://<ROUTER_IP>:50505
        v
 +---------------------------- router-1 ----------------------------+
 | E0/0 <ROUTER_IP>  "ip nat outside"                              |
 |   Static PAT: tcp <ROUTER_IP>:50505  <->  10.123.0.254:5050     |
 |               tcp <ROUTER_IP>:55555  <->  10.123.0.254:5555     |
 |               tcp <ROUTER_IP>:2222   <->  10.123.0.254:22       |
 |   PAT overload (access-list): 10.123.0.0/24 -> <ROUTER_IP>:x    |
 | E0/1 10.123.0.1   "ip nat inside"                                |
 +------------------------------------------------------------------+
        |  bestemming nu 10.123.0.254:5050
        v
 ubuntu-te 10.123.0.254
        |  poort 5050 van de server
        |    venv  : het Python-proces luistert zelf op 0.0.0.0:5050
        |    Docker: docker-proxy/iptables "-p 5050:5050"
        v
 container flask-app (eigen IP, bv. 172.17.0.2), poort 5050
        v
 Flask (app.run host=0.0.0.0 port=5050)  ->  antwoord gaat dezelfde weg terug
```

**Waarom `0.0.0.0` en niet `127.0.0.1`?**
`127.0.0.1` (localhost) is alleen bereikbaar van binnen dezelfde machine. In een container is dat zelfs alleen de container zelf. Verkeer dat via `-p` binnenkomt, komt binnen op de netwerkkaart van de container (172.17.0.x) en niet op 127.0.0.1. De app zou het dan nooit zien. Met `0.0.0.0` luistert de app op alle netwerkkaarten.

---

## 3. De scripts, blok per blok

### Algemeen
- **`#!/bin/bash`** (de "shebang"): bepaalt met welk programma het script draait als je `./script.sh` doet.
- **`set -e`**: als een commando mislukt (exitcode niet 0), stopt het script meteen.
  Test: `bash -c 'set -e; false; echo "dit zie je niet"'`. Je ziet niets en `echo $?` geeft `1`.
- **Twee mappen:**
  - `labvm/` = de "afstandsbediening". Daar draaien alleen `ssh`, `scp`, `curl` en `git ls-remote`.
  - `server/` = het echte werk (apt, venv, pip, nohup, docker). Die scripts worden op de server uitgevoerd met `ssh ... "bash ~/flask_deployement/server/xxx.sh"`.
- **`labvm/config.sh`**: alle IP's en poorten op één plaats. De andere scripts lezen het in met `source`.
  - `ssh_srv` = ssh naar de server.
  - `ssh_tty` = idem met `-t`, zodat `sudo` een wachtwoord kan vragen.

### `labvm/setup_ssh_key.sh` (één keer)
1. `ssh-keygen -t ed25519` maakt een sleutelpaar: de privé-sleutel blijft op LABVM, de publieke sleutel gaat naar de server.
2. `ssh-copy-id` zet de publieke sleutel in `~/.ssh/authorized_keys` op de server. Daarvoor typ je één keer het wachtwoord.
3. Test met `ssh -o BatchMode=yes`: dat vraagt nooit om een wachtwoord, dus het lukt alleen als de sleutel werkt.

### `server/prep_venv.sh`
| Blok | Wat | Bij een 2e uitvoering |
|---|---|---|
| 1 | `dpkg -s` controleert git, curl, python3, python3-pip en python3-venv; alleen wat ontbreekt wordt geïnstalleerd met `apt-get install` | "alles is al aanwezig", er wordt niets geïnstalleerd |
| 2 | `mkdir -p ~/venvs ~/flask_data/{login,logs,run,backup}` | `-p` geeft geen fout als de map al bestaat |
| 3 | geheime sleutel `~/flask_data/secret_key` (chmod 600) | bestaat al → hergebruikt (anders zou iedereen uitgelogd worden) |
| 4 | `python3 -m venv ~/venvs/<app>` als `bin/python` nog niet bestaat | "venv bestaat al", die wordt niet opnieuw gemaakt |
| 5 | `~/venvs/<app>/bin/python -m pip install -r requirements.txt` | pip ziet dat de versies al geïnstalleerd zijn ("Requirement already satisfied") en installeert alleen wat gewijzigd is in requirements.txt |
| 6 | `ufw allow 22, 5050, 5555` | regels bestaan al → geen verandering |

### `server/start_venv.sh <app>`
- Draait de app al (het PID-bestand bestaat en `kill -0 PID` lukt)? Dan wordt ze niet opnieuw gestart.
- Voor de login-app worden twee omgevingsvariabelen gezet: `DATABASE_PATH=~/flask_data/login/users.db` en `SECRET_KEY=$(cat ~/flask_data/secret_key)`.
- `nohup ~/venvs/<app>/bin/python -u <app>.py > ~/flask_data/logs/<app>.log 2>&1 < /dev/null &`
  - `nohup`: het proces negeert het "hangup"-signaal, dus het blijft draaien als SSH sluit.
  - `-u`: geen buffering, dus de log wordt meteen gevuld.
  - `> log 2>&1`: stdout (1) gaat naar de log, en stderr (2) gaat naar dezelfde plaats als 1. Zo komen foutmeldingen in hetzelfde bestand.
  - `&`: het proces draait op de achtergrond.
- `echo $! > ~/flask_data/run/<app>.pid`: `$!` is de PID van het laatste achtergrondproces.

### `server/stop_venv.sh <app|all>`
Leest de PID, controleert met `kill -0` of het proces bestaat en doet dan `kill PID`. Het stopt alleen die ene app; de andere blijft draaien.

### `labvm/deploy_venv.sh` (deel 1)
1. **SSH-test:** `ssh_srv "hostname"`.
2. **Code:** bestaat `~/infracloud-2026-2027/.git`? Dan `git pull --ff-only`, anders `git clone`.
3. **Prep:** `ssh -t ... bash .../server/prep_venv.sh`.
4. **Backup en stoppen:** eerst `backup_db.sh`, dan `stop_venv.sh all`, en daarna `stop_containers.sh`, want Docker-containers van deel 2 bezetten dezelfde poorten.
5. **Starten:** `start_venv.sh flask_app` en `start_venv.sh flask_app_login`.
6. **Testen:** `curl` op de server (localhost) en van buitenaf (<ROUTER_IP>:50505/55555). Daarna `git rev-parse HEAD` (server) vergelijken met `git ls-remote` (GitHub).

### `server/prep_docker.sh`
1. `mkdir -p ~/flask_data/{backup,logs}`.
2. `command -v docker` controleert of Docker er is. Zo niet: `apt-get install -y docker.io`.
3. `systemctl enable --now docker`: `enable` = automatisch starten bij het booten, `--now` = meteen starten.
4. `docker info` en `docker run --rm hello-world` controleren of Docker echt werkt (`--rm` verwijdert de testcontainer meteen).
5. De geheime sleutel en de ufw-regels.

### `labvm/deploy_docker.sh` (deel 2)
1. `scp` kopieert `prep_docker.sh` naar de server, want bij de allereerste keer staat de repo er nog niet. Daarna wordt het uitgevoerd.
2. `git pull` of `git clone`.
3. `sudo docker build -t flask-app-image .` en `-t flask-app-login-image .`.
4. `stop_venv.sh all`, want de venv-apps bezetten 5050/5555.
5. `backup_db.sh`, daarna `stop_containers.sh`. Dat doet `docker container inspect` (bestaat hij?) en dan pas `docker rm -f`. Zo geeft een tweede uitvoering geen fout.
6. `run_containers.sh`: `docker run -d --restart unless-stopped -p ...` (zie hieronder).
7. `docker ps`, `docker port`, `curl` intern en extern.

### `server/run_containers.sh`
- **flask-app:** `docker run -d --name flask-app --restart unless-stopped -p 5050:5050 flask-app-image`.
- **flask-app-login:** dezelfde opbouw, plus:
  - `-v flask_login_data:/app/data`
  - `-e DATABASE_PATH=/app/data/users.db`
  - `-e SECRET_KEY=...`
- **Opties:**
  - `-d` = op de achtergrond.
  - `--restart unless-stopped` = opnieuw starten na een crash of reboot, behalve als je hem zelf stopte.
  - `-p SERVER:CONTAINER` = poortkoppeling.
- **Sandbox-extra (niet nodig in CML Free):** `--add-host api.open-meteo.com:<IP>` alleen als die naam met de hand in `/etc/hosts` staat.

### `server/backup_db.sh`
- Venv: `cp ~/flask_data/login/users.db ~/flask_data/backup/users_venv_<datum>.db`.
- Docker: `docker cp flask-app-login:/app/data/users.db ~/flask_data/backup/users_docker_<datum>.db`.

### `labvm/status.sh` en `server/status_server.sh`
Ze tonen:
- de commit op de server en op GitHub;
- `ps` en `sudo ss -lntp`;
- `docker images`, `docker ps -a`, `docker port` en `docker volume ls`;
- de laatste 10 logregels (logbestand en `docker logs --tail 10`);
- een `curl`-test, intern en extern;
- het aantal gebruikers.

Er staat geen `set -e` in `status_server.sh`: een overzicht moet alles tonen, ook als één deel faalt.

### `labvm/show_db.sh`
Draait een kort Python-programma met `sqlite3`. Op de server is dat `python3 -c ...`, in de container `docker exec flask-app-login python3 -c ...`, want de slim-image heeft geen `sqlite3`-programma. Van de hash worden alleen de eerste 12 tekens getoond.

**Hash:** een hash is een vingerafdruk die maar één richting uitgaat. Bij het inloggen hash je het getypte wachtwoord met dezelfde salt en vergelijk je de twee hashes. Uit de hash kan je het wachtwoord niet terugrekenen.
- De **salt** is willekeurig per gebruiker. Daardoor geven twee gelijke wachtwoorden toch een andere hash, en zijn voorbereide tabellen (rainbow tables) nutteloos.
- Lekt de database ooit uit, dan heeft de aanvaller dus geen wachtwoorden in klare tekst.

### `labvm/test_e2e.sh`
13 tests met `curl`:
- flask_app: bereikbaar, datum/weer, kaart.
- Login-API: signup/login v1 en v2, en een fout wachtwoord.
- Webformulieren: signup, login met account, wachtwoord wijzigen, account zonder login wordt geweigerd.

Het script werkt met `sh`, dus ook op Alpine. Het gebruikt bewust geen `set -e`, omdat het alle tests wil tellen.

### `labvm/test_persistentie.sh`
- **A:** account aanmaken → `deploy_docker.sh` → opnieuw inloggen lukt → `docker volume ls` en `inspect`.
- **B** (met `--met-volume-rm`): backup → `docker rm` en `docker volume rm` → inloggen lukt niet meer → backup terugzetten met `docker cp` en `chown` → inloggen lukt weer.

---

## 4. De Dockerfiles, regel per regel

| Regel | Bouwen of starten? | Uitleg |
|---|---|---|
| `FROM python:3.12-slim` | bouwen | Basis-image: een kleine Debian met Python 3.12 |
| `ENV PYTHONUNBUFFERED=1` | beide | Python buffert de uitvoer niet, dus logs verschijnen meteen in `docker logs` |
| `ENV DATABASE_PATH=/app/data/users.db` (login) | starten | Standaardpad van de database in de container |
| `WORKDIR /app` | bouwen | Werkmap; volgende commando's draaien hier (map wordt aangemaakt) |
| `COPY requirements.txt .` | bouwen | Eerst alleen de lijst met pakketten kopiëren |
| `RUN pip install --no-cache-dir -r requirements.txt` | bouwen | Pakketten installeren; `--no-cache-dir` = kleiner image |
| `COPY . .` | bouwen | De rest van de code; `.dockerignore` houdt venv/, *.db, logs en .env buiten |
| `RUN useradd ... appuser` (+ `mkdir/chown /app/data` bij login) | bouwen | Gewone gebruiker aanmaken: niet als root draaien is veiliger |
| `USER appuser` | starten | De app draait als appuser |
| `VOLUME ["/app/data"]` (login) | starten | Documenteert dat deze map data bevat die buiten de container bewaard moet worden |
| `EXPOSE 5050` / `5555` | — (documentatie) | Zegt alleen op welke poort de app in de container luistert |
| `HEALTHCHECK ...` | starten | Docker test regelmatig `/health`; `docker ps` toont dan "healthy" |
| `CMD ["python", "-u", "flask_app.py"]` | starten | Het commando dat draait als de container start |

**Waarom eerst `requirements.txt` en dan pas `COPY . .`?**
Elke regel is een laag in de **build-cache**. Wijzig je alleen de code (bv. het versienummer), dan blijft de pip-laag geldig en wordt ze hergebruikt ("CACHED"). De build duurt dan enkele seconden in plaats van een minuut. Kopieer je alles eerst, dan maakt elke codewijziging de pip-stap ongeldig.

**Bouwen en starten:**
- `docker build`: voert `FROM`, `COPY` en `RUN` uit en maakt een **image**. Een image is een sjabloon dat je niet kan wijzigen.
- `docker run`: maakt van dat image een **container** (een draaiend proces) en voert `CMD` uit.

**`EXPOSE` versus `-p`:**
- `EXPOSE 5050` is alleen documentatie en opent niets.
- `-p 5050:5050` maakt echt een koppeling: poort 5050 van de server → poort 5050 van de container. Zonder `-p` is de app van buiten de server niet bereikbaar, ook niet met EXPOSE.

**`.gitignore` versus `.dockerignore`:**
- `.gitignore` bepaalt wat **niet in git/GitHub** komt.
- `.dockerignore` bepaalt wat **niet in het Docker-image** gekopieerd wordt (bij `COPY . .`). Het is de "build context".

Ze lijken op elkaar (geen venv, db, logs of .env), maar ze werken voor een ander programma. Zo staan `Dockerfile` en `.dockerignore` wel in git, maar hoeven ze niet in het image.

---

## 5. venv versus container

| | venv | container |
|---|---|---|
| Wat wordt geïsoleerd? | alleen de Python-pakketten | ook het besturingssysteem, de bestanden, de processen en het netwerk |
| Python-versie | die van de server (python3 van Ubuntu) | die uit het image (3.12), los van de server |
| Wat moet op de server staan? | python3, python3-venv, pip, git | Docker Engine (`docker.io`), git |
| Starten | `nohup python -u app.py > log 2>&1 &` | `docker run -d ...` |
| Stoppen | `kill PID` (PID-bestand) | `docker stop` / `docker rm -f` |
| Logs | `~/flask_data/logs/app.log` | `docker logs <container>` |
| Herstart na reboot | nee (behalve als je een extra mechanisme toevoegt) | ja, met `--restart unless-stopped` |
| Data | bestand buiten de repo | named volume |
| Reproduceerbaar op een andere server | ongeveer (hangt af van de OS-versie) | exact hetzelfde image |
| Grootte en snelheid | licht, start meteen | iets zwaarder (image ~200 MB), start ook snel |

---

## 6. De 5 reflectievragen

**1. Wat is het verschil tussen een virtual environment en een container?**
Een venv is een aparte map met eigen Python-pakketten. Ze isoleert alleen de bibliotheken, en het proces draait gewoon op de server. Een container isoleert het hele runtime-pakket: een eigen bestandssysteem (OS-laag, Python, pakketten, code), eigen processen en een eigen netwerk. Hij deelt alleen de kernel van de server.

**2. Welke voordelen biedt Docker voor een reproduceerbare deployment?**
Het image bevat alles (OS-laag, Python-versie, pakketten, code), dus het draait op elke server met Docker identiek. "Bij mij werkt het" geldt dan overal. Verder:
- Bouwen gaat snel dankzij de build-cache.
- Vervangen gaat makkelijk (`docker rm -f` en `docker run`).
- Teruggaan naar een oud image is eenvoudig.
- `--restart` en healthchecks zitten ingebouwd.
- Volumes houden de data los van de code.

**3. Welke software moet op de Linux-server staan?**
- **venv:** python3, python3-venv, python3-pip, git (en curl om te testen).
- **Docker:** Docker Engine (`docker.io`) en git. Python hoeft niet op de server, dat zit in het image.
- **Beide:** een SSH-server (voor de automatisering) en eventueel ufw.

**4. Hoe loopt het verkeer van een externe client tot de Flask-app in een container?**
1. De client verbindt naar <ROUTER_IP>:50505.
2. Router-1 (E0/0 outside) vindt de Static PAT-regel en vertaalt de bestemming naar 10.123.0.254:5050. Hij stuurt het pakket via E0/1 (inside) naar de server.
3. Op de server stuurt Docker (`-p 5050:5050`, met iptables/docker-proxy) het door naar de container (172.17.0.x:5050).
4. Flask luistert daar op 0.0.0.0:5050.
5. Het antwoord gaat dezelfde weg terug, en de router vertaalt het bronadres terug naar <ROUTER_IP>:50505.

**5. Welke methode kies je om meerdere apps op meerdere servers te deployen?**
Docker. Je bouwt één keer een image en start het overal identiek. Je hebt per server alleen Docker nodig, geen Python-versies of pakketten per app. Poorten, volumes en instellingen geef je mee bij `docker run`. Voor tien servers zou je de images in een registry zetten (bv. Docker Hub), zodat de servers ze met `docker pull` ophalen in plaats van zelf te bouwen. Met een script, zoals mijn `deploy_docker.sh` in een lus over de servers, rol je alles uit.

---

## 7. De 31 evaluatievragen

Per vraag vind je:
- **(a)** de commando's;
- **(b)** wat je moet zien;
- **(c)** de uitleg;
- **(d)** een mogelijke bijvraag met antwoord.

### Linux en serverbeheer

#### 1. Start flask_app en flask_app_login manueel in LABVM. Hoe toon je aan dat beide werken (ook de login)?
**(a)**
```bash
LABVM$ cd flask_app && python3 -m venv venv && source venv/bin/activate
LABVM$ python -m pip install -r requirements.txt && python flask_app.py &
LABVM$ cd ../flask_app_login && python3 -m venv venv && source venv/bin/activate
LABVM$ python -m pip install -r requirements.txt && DATABASE_PATH=/tmp/users.db python flask_app_login.py &
LABVM$ curl http://localhost:5050/health
LABVM$ sh ../labvm/test_e2e.sh localhost 5050 5555
```
Open ook `https://localhost:5555/signup`, maak een account aan en log in.

**(b)**
- `{"app":"flask_app","status":"ok","version":"1.1"}`
- `Resultaat: 13 geslaagd, 0 mislukt`
- In de browser: de accountpagina met num_logins.

**(c)** Elke app krijgt haar eigen venv met haar eigen requirements. `&` zet ze op de achtergrond, zodat ik beide in dezelfde terminal kan starten. De login bewijs ik met een geldige login (accountpagina) en een ongeldige ("Ongeldige gebruikersnaam of wachtwoord").

**(d)** *Waarom HTTPS bij de login-app?* Dan gaat het wachtwoord versleuteld over het netwerk. Het certificaat is self-signed ("adhoc"), daarom geeft de browser een waarschuwing en heeft `curl` de optie `-k` nodig.

#### 2. Welk proces luistert op de poort van elke app (PID, `ps`, `ss -lntp`)? Waar vind je de foutmeldingen?
**(a)**
```bash
server$ sudo ss -lntp | grep -E ':(5050|5555) '
server$ cat ~/flask_data/run/flask_app.pid ; ps -o pid,cmd -p $(cat ~/flask_data/run/flask_app.pid)
server$ tail -n 20 ~/flask_data/logs/flask_app.log            # venv
server$ sudo docker logs --tail 20 flask-app                    # Docker
```

**(b)**
- Venv: `LISTEN 0.0.0.0:5050 users:(("python",pid=1234,...))`. Bij Docker zie je `docker-proxy`.
- De PID uit het bestand is dezelfde.

**(c)**
- `ss -lntp`: `l` = luisterend, `n` = nummers, `t` = TCP, `p` = proces (heeft sudo nodig).
- Foutmeldingen staan bij venv in het logbestand (`2>&1`), bij Docker in `docker logs`.

**(d)** *Waarom zie je bij Docker niet "python" maar "docker-proxy"?* Op de server luistert Docker zelf op 5050 en stuurt door naar de container. Het Python-proces draait binnen de container: `sudo docker top flask-app`.

#### 3. Waar staat je script en welke rechten heeft het (`ls -l`)? Hoe voer je het uit zonder uitvoerrecht? Verschil tussen `./script.sh` en `bash script.sh`?
**(a)**
```bash
server$ ls -l ~/flask_deployement/server/
server$ cp ~/flask_deployement/server/status_server.sh ~/test.sh   # testkopie
server$ ls -l ~/test.sh ; ~/test.sh          # -rw-r--r-- -> "Permission denied"
server$ bash ~/test.sh                       # werkt WEL zonder x-recht
server$ chmod u+x ~/test.sh ; ls -l ~/test.sh ; ~/test.sh    # -rwxr--r-- -> werkt nu ook zo
server$ rm ~/test.sh
```

**(b)** Je ziet `-rw-r--r--` (geen x) of `-rwxr-xr-x` na `chmod +x`.

**(c)** `bash script.sh` start bash en geeft het bestand als invoer, dus er is geen uitvoerrecht nodig. `./script.sh` voert het bestand zelf uit. Daarvoor zijn het x-recht en de shebang (`#!/bin/bash`) nodig. Mijn scripts worden altijd met `bash ...` aangeroepen, zodat ze ook werken na een `git clone` vanaf Windows.

**(d)** *Wat betekent `rwxr-xr-x`?* De eigenaar mag lezen, schrijven en uitvoeren. De groep en alle anderen mogen lezen en uitvoeren.

#### 4. Hoe maak je de poort van een venv-app vrij voor Docker zonder de andere app te onderbreken? Daarna de beginsituatie herstellen.
**(a)**
```bash
server$ bash ~/flask_deployement/server/stop_venv.sh flask_app
server$ sudo ss -lntp | grep -E ':(5050|5555) '             # 5050 vrij, 5555 draait nog
server$ cd ~/flask_deployement && sudo docker build -t flask-app-image flask_app
server$ sudo docker run -d --name flask-app -p 5050:5050 flask-app-image
server$ curl -s localhost:5050/health ; curl -sk https://localhost:5555/health
# herstellen:
server$ sudo docker rm -f flask-app
server$ bash ~/flask_deployement/server/start_venv.sh flask_app
```

**(b)** Na de stop staat alleen 5555 nog in `ss`. Daarna antwoorden beide apps.

**(c)** `stop_venv.sh` leest alleen de PID van flask_app en doet `kill` op dat ene proces. Twee programma's kunnen niet tegelijk op dezelfde poort luisteren ("Address already in use"), daarom moet de venv-app eerst weg.

**(d)** *Wat als je het PID-bestand kwijt bent?* Zoek de PID met `sudo ss -lntp | grep :5050` of `pgrep -f flask_app.py` en doe `kill <PID>`.

#### 5. Genereer een HTTP-aanvraag en zoek die terug in de serverlog. Hoe komen foutmeldingen in hetzelfde bestand?
**(a)**
```bash
LABVM$ curl -s http://<ROUTER_IP>:50505/time > /dev/null
server$ grep '/time' ~/flask_data/logs/flask_app.log | tail -1      # venv
server$ sudo docker logs flask-app 2>&1 | grep '/time' | tail -1    # Docker
```

**(b)** `10.123.0.1 - - [15/Dec/2026 10:12:03] "GET /time HTTP/1.1" 200 -`: het IP, de tijd, het pad en de statuscode 200.

**(c)** `> app.log 2>&1` stuurt stdout naar het bestand en stuurt stderr (2) naar dezelfde plaats als stdout (1). De Flask-toegangslog en tracebacks komen zo samen in één bestand. Het bron-IP is 10.123.0.1 of het IP van de client, afhankelijk van de NAT.

**(d)** *Waarom `2>&1` achteraan?* De volgorde telt. Eerst wordt 1 naar het bestand gestuurd, daarna wordt 2 een kopie van 1. Met `2>&1 > log` zou stderr nog naar de terminal gaan.

### GitHub en Python venv

#### 6. Welke bestanden heeft iemand nodig om je apps op een nieuwe server te installeren?
**(a)** Toon op GitHub `README.md`, `flask_app/` (`flask_app.py`, `templates/`, `static/`, `requirements.txt`, `Dockerfile`) en `flask_app_login/` (idem).

**(b)** Alle bestanden staan erin. Er staat geen `venv/`, `*.db` of `secret_key` in.

**(c)** De code, templates en static zijn de app zelf. `requirements.txt` zegt welke pakketten (met vaste versies) nodig zijn. De README legt de installatie uit. De venv en de database maak je op de server zelf aan, die horen niet in git.

**(d)** *Waarom vaste versies (`flask==3.1.3`)?* Zo installeert elke server exact dezelfde versie. Een nieuwe Flask-versie kan de app niet onverwacht breken.

#### 7. Code de eerste keer ophalen versus een bestaande kopie bijwerken. Toon welke commit op de server staat en vergelijk met GitHub.
**(a)**
```bash
server$ git clone https://github.com/MaeZinn/flask_deployement.git   # eerste keer
server$ git -C ~/infracloud-2026-2027 pull                                    # daarna
server$ git -C ~/infracloud-2026-2027 rev-parse HEAD
LABVM$ git ls-remote https://github.com/MaeZinn/flask_deployement.git refs/heads/main
LABVM$ bash labvm/status.sh        # eerste blok vergelijkt ze automatisch
```

**(b)** Twee identieke commit-ID's (40 tekens), of "-> gelijk".

**(c)**
- `git clone` maakt een nieuwe kopie met de volledige geschiedenis.
- `git pull` haalt alleen de nieuwe commits op en voegt ze samen.
- Mijn script kiest automatisch: bestaat de `.git`-map, dan pull, anders clone.

**(d)** *Waarom `--ff-only`?* Dan doet `pull` alleen een "fast-forward". Heeft iemand op de server iets gewijzigd, dan stopt het met een fout in plaats van stilletjes te mergen. Door `set -e` stopt de deployment dan ook.

#### 8. Maak een venv. Hoe bewijs je dat je de juiste Python gebruikt?
**(a)**
```bash
server$ python3 -m venv ~/test_venv && source ~/test_venv/bin/activate
server$ which python ; python -c "import sys; print(sys.executable)"
server$ deactivate ; which python3
server$ ~/venvs/flask_app/bin/python -c "import sys, flask; print(sys.executable, flask.__version__)"
```

**(b)** `/home/cisco/test_venv/bin/python` in de venv, `/usr/bin/python3` na `deactivate`. Voor de app-venv: `/home/cisco/venvs/flask_app/bin/python 3.1.3`.

**(c)** `activate` zet de `bin`-map van de venv vooraan in `$PATH`, waardoor `python` naar de venv wijst. Mijn scripts activeren niets: ze roepen direct `~/venvs/<app>/bin/python` aan, en dat is altijd de juiste.

**(d)** *Waarom de venv buiten de repo (`~/venvs`)?* Een venv hoort niet in git, en zo kan een `git pull` er nooit iets aan veranderen.

#### 9. Hoe installeert je script de dependencies? Hoe herken je een ontbrekende module?
**(a)**
```bash
server$ grep pip ~/flask_deployement/server/prep_venv.sh
server$ ~/venvs/flask_app/bin/python -m pip list | grep -i -E 'flask|requests'
server$ python3 -m venv /tmp/leeg && /tmp/leeg/bin/python ~/flask_deployement/flask_app/flask_app.py
```

**(b)** De laatste regel geeft `ModuleNotFoundError: No module named 'requests'`.

**(c)** Het script doet `~/venvs/<app>/bin/python -m pip install -r requirements.txt`. Met `python -m pip` van de venv installeer je zeker in die venv. De fout ontstaat als een `import` een pakket zoekt dat niet in de venv staat. Bij een deployment staat ze in de log (`~/flask_data/logs/<app>.log`).

**(d)** *Oplossing?* Voeg het pakket toe aan `requirements.txt`, push het, en deploy opnieuw (of `pip install` in de venv).

#### 10. Toon de installatie-instructies voor beide methodes. Welke bestanden laat je buiten de Docker-build en waarom?
**(a)** `README.md` (secties "Installatie met venv" en "Installatie met Docker"), en verder:
```bash
LABVM$ cat flask_app_login/.dockerignore ; cat .gitignore
```

**(b)** De lijst: `*.db`, `data/`, `venv/`, `.venv/`, `__pycache__/`, `*.log`, `*.pid`, `.env`, `.git/`.

**(c)** `.dockerignore` houdt bestanden uit de build context, dus uit `COPY . .`. Dat geeft een kleiner image, geen lokale database of venv (met paden van een andere machine) in het image, en geen geheimen. `.gitignore` doet hetzelfde voor GitHub.

**(d)** *Wat als `venv/` toch in het image zou komen?* Het image wordt groter, en die venv werkt niet in de container (andere paden en Python-versie). Hij zou alleen verwarring geven.

### Scripting en automatisering

#### 11. Voer het prep-script opnieuw uit. Wat gebeurt er met bestaande mappen, de venv en de pakketten?
**(a)** `server$ bash ~/flask_deployement/server/prep_venv.sh` (twee keer na elkaar)

**(b)** "alles is al aanwezig", "venv bestaat al", "sleutel bestaat al", en geen fouten.

**(c)**
- `mkdir -p` geeft geen fout bij bestaande mappen.
- De venv wordt alleen gemaakt als `bin/python` ontbreekt.
- pip ziet dat alles al geïnstalleerd is ("Requirement already satisfied") en doet alleen updates als requirements.txt gewijzigd is.

Een script dat je zonder schade meermaals kan draaien, noemt men *idempotent*.

**(d)** *Wat als je de venv wil vernieuwen?* `rm -rf ~/venvs/flask_app` en het prep-script opnieuw draaien.

#### 12. Start de deployment vanuit LABVM. Welke commando's draaien lokaal en welke op de CML-server?
**(a)** `LABVM$ bash labvm/deploy_venv.sh` (of `deploy_docker.sh`)

**(b)** Je ziet de blokken "===== 1." tot "===== 6." en op het einde "OK: de server draait de laatste versie van GitHub".

**(c)**
- **Lokaal:** `ssh`, `scp`, `curl` naar <ROUTER_IP> en `git ls-remote`.
- **Op de server:** alles binnen de aanhalingstekens van `ssh_srv "..."`/`ssh_tty "..."`. Dat zijn `git pull`, de scripts in `server/` (apt, venv, pip, nohup, docker build en run) en `curl localhost`.

**(d)** *Waarom `ssh -t` bij sommige stappen?* `-t` geeft een terminal, zodat `sudo` het wachtwoord kan vragen.

#### 13. Waar stopt je script als een installatiecommando mislukt? Toon `set -e` met een kleine test.
**(a)**
```bash
LABVM$ bash -c 'set -e; false; echo "dit zie je niet"'; echo "exitcode: $?"
LABVM$ bash -c 'false; echo "zonder set -e zie je dit WEL"'
```

**(b)** Bij de eerste zie je alleen "exitcode: 1". Bij de tweede zie je de echo wel.

**(c)** Met `set -e` stopt het script bij het eerste commando met een exitcode verschillend van 0. Mislukt bv. `apt-get install` of `pip install`, dan worden de volgende stappen (apps starten) niet uitgevoerd. Een app starten zonder haar pakketten zou crashen of, erger, een oude versie laten draaien zonder dat je het merkt.

**(d)** *Hoe laat je één commando toch mislukken zonder te stoppen?* Met `|| true` of `|| echo "waarschuwing"`. Dat doe ik bij `apt-get update`, omdat de sandbox één mirror blokkeert.

#### 14. Hoe start je script de app op de achtergrond en bewaart het de PID? Wat gebeurt er na `deactivate` en na het sluiten van SSH?
**(a)**
```bash
server$ grep -n 'nohup\|\$!' ~/flask_deployement/server/start_venv.sh
server$ cat ~/flask_data/run/flask_app.pid ; ps -p $(cat ~/flask_data/run/flask_app.pid)
# SSH sluiten, opnieuw inloggen, opnieuw ps -> proces leeft nog
```

**(b)** Na het opnieuw inloggen bestaat het proces nog, met dezelfde PID.

**(c)**
- `nohup` negeert het hangup-signaal dat komt wanneer de SSH-sessie sluit.
- `&` zet het proces op de achtergrond, en `$!` geeft de PID van dat proces. Die wordt in een bestand bewaard, zodat het stop-script precies dat proces kan stoppen.
- `deactivate` verandert alleen het `$PATH` van je eigen shell. Een proces dat al draait, heeft zijn Python al gekozen en draait gewoon door.

**(d)** *En na een reboot?* Dan draait de venv-app niet meer: je moet opnieuw deployen. Docker-containers met `--restart unless-stopped` starten wel automatisch.

#### 15. Hoe vervangt je script een bestaande container? Hoe voorkom je conflicten bij een tweede uitvoering?
**(a)**
```bash
LABVM$ cat server/stop_containers.sh
LABVM$ bash labvm/deploy_docker.sh && bash labvm/deploy_docker.sh      # 2x na elkaar
```

**(b)** Beide keren succes, met "container flask-app gestopt en verwijderd" en daarna "gestart".

**(c)** Een containernaam moet uniek zijn. Daarom kijkt het script eerst met `docker container inspect` of de container bestaat, en doet alleen dan `docker rm -f` (stoppen en verwijderen). Daarna maakt `docker run` een nieuwe container van het nieuwe image. Het volume blijft bestaan.

**(d)** *Wat zou de fout zijn zonder die controle?* `docker: Error response from daemon: Conflict. The container name "/flask-app" is already in use`.

### Netwerk en NAT/PAT

#### 16. Toon dat de CML-server GitHub kan bereiken. Welke routerinstellingen maken dat mogelijk?
**(a)**
```bash
server$ ping -c 3 8.8.8.8 ; curl -sI https://github.com | head -1
server$ ip route ; resolvectl status | grep 'DNS Servers'
router-1# show running-config | include nat
router-1# show ip route
```

**(b)**
- De ping lukt, en `HTTP/2 200` voor GitHub.
- De server heeft `default via 10.123.0.1`.
- De router heeft een default route uit DHCP (`S* 0.0.0.0/0 [254/0] via 192.168.113.2`) en de overload-regel.

**(c)** Vijf zaken zorgen samen voor internet op de server:
- de gateway van de server = router-1 E0/1 (10.123.0.1);
- de default route op de router (uit de DHCP-lease van E0/0);
- `ip nat inside` op E0/1 en `ip nat outside` op E0/0;
- de PAT-overload-regel: alle interne adressen delen <ROUTER_IP>;
- DNS op de server: 1.1.1.1 en 8.8.8.8 (systemd-resolved, stub 127.0.0.53).

**(d)** *Waarom is PAT nodig?* 10.123.0.0/24 is een privénetwerk dat op internet niet gerouteerd wordt. De router vervangt het bronadres door zijn eigen extern adres.

#### 17. Genereer uitgaand verkeer op de server. Welke vertaling zie je?
**(a)**
```bash
server$ git -C ~/infracloud-2026-2027 fetch ; ping -c 20 8.8.8.8 &
router-1# show ip nat translations
router-1# show ip nat statistics
```

**(b)**
- Translations: regels zoals `icmp <ROUTER_IP>:5  10.123.0.254:5  8.8.8.8:5  8.8.8.8:5` en `tcp <ROUTER_IP>:1035  10.123.0.254:44312  140.82.121.4:443`, plus de 3 vaste static-regels.
- Statistics: het aantal "Total active translations", stijgende "Hits", en "Outside interfaces: Ethernet0/0" / "Inside interfaces: Ethernet0/1".

**(c)** Kolommen van links naar rechts: Inside global (extern adres en poort) – Inside local (server) – Outside local – Outside global (bestemming). Bij PAT krijgt elke verbinding een eigen poort op <ROUTER_IP>, zo weet de router welk antwoord naar wie moet.

**(d)** *Verschil static/dynamic in de tabel?* Static-regels blijven altijd staan. Dynamische regels verdwijnen na een time-out.

#### 18. Open beide apps vanaf een externe client. Waarom kunnen externe en interne poort verschillen?
**(a)** Open in de browser van de laptop `http://<ROUTER_IP>:50505` en `https://<ROUTER_IP>:55555`. Of:
```bash
LABVM$ sh labvm/test_e2e.sh <ROUTER_IP> 50505 55555
```

**(b)** De pagina met "flask_app — Versie 1.1" en de loginpagina. In de test: 13 geslaagd.

**(c)** Static PAT vertaalt niet alleen het IP-adres maar ook de poort. De client kent alleen <ROUTER_IP>:50505, de router maakt er 10.123.0.254:5050 van. In CML is 5050 extern gereserveerd, daarom 50505. Zo kan je ook meerdere interne servers met dezelfde poort achter één extern IP zetten.

**(d)** *Waarom werkt 10.123.0.254:5050 niet vanaf de laptop?* Dat is een privé-adres achter de router. De laptop heeft er geen route naartoe, alleen naar <ROUTER_IP>.

#### 19. Volg één externe aanvraag tot in de container. Welke adressen en poorten gebruikt elke stap?
**(a)**
```bash
LABVM$ curl -s http://<ROUTER_IP>:50505/health
router-1# show ip nat translations | include 50505
server$ sudo docker port flask-app ; sudo docker inspect -f '{{.NetworkSettings.IPAddress}}' flask-app
server$ sudo docker logs --tail 3 flask-app
```

**(b)**
- `tcp <ROUTER_IP>:50505  10.123.0.254:5050  <laptop-IP>:<poort>`
- `5050/tcp -> 0.0.0.0:5050`
- `172.17.0.2`
- Een logregel `"GET /health HTTP/1.1" 200`.

**(c)**
1. Laptop (bv. 192.168.x.x:51234) → <ROUTER_IP>:50505.
2. De router vertaalt de bestemming naar 10.123.0.254:5050.
3. Docker (`-p 5050:5050`) → 172.17.0.2:5050.
4. Flask op 0.0.0.0:5050 antwoordt, en de weg terug wordt omgekeerd vertaald.

**(d)** *Welk bron-IP ziet Flask?* Bij Docker meestal de bridge-gateway 172.17.0.1, omdat docker-proxy de verbinding doorgeeft. Het echte client-IP zie je in de router-NAT-tabel.

#### 20. Je wijzigt alleen de externe poort van één app. Welke instelling pas je aan en hoe test je daarna beide apps?
**(a)**
```
router-1# configure terminal
router-1(config)# no ip nat inside source static tcp 10.123.0.254 5050 interface Ethernet0/0 50505
router-1(config)# ip nat inside source static tcp 10.123.0.254 5050 interface Ethernet0/0 50600
router-1(config)# end
router-1# write memory
```
```bash
LABVM$ curl -s http://<ROUTER_IP>:50600/health ; curl -sk https://<ROUTER_IP>:55555/health
LABVM$ EXT_APP_PORT=50600 bash labvm/status.sh
```

**(b)** Beide geven `{"status":"ok"...}`. Poort 50505 werkt niet meer.

**(c)** Alleen de Static PAT-regel op de router verandert. De app, de container en `-p 5050:5050` blijven gelijk, want intern is de poort nog steeds 5050. In mijn scripts pas ik `EXT_APP_PORT` in `labvm/config.sh` aan.

**(d)** *En als je de interne poort wil wijzigen?* Dan moet je overal aanpassen: `PORT`/`app.run`, `EXPOSE`, `-p`, de ufw-regel en de router-regel (de interne kant).

### Docker en containerbeheer

#### 21. Vergelijk de twee Dockerfiles. Welke instructies lopen bij het bouwen en welk commando start de app?
**(a)**
```bash
LABVM$ diff flask_app/Dockerfile flask_app_login/Dockerfile
```

**(b)**
- Hetzelfde patroon: FROM, ENV, WORKDIR, COPY requirements, RUN pip, COPY . ., useradd, USER, EXPOSE, HEALTHCHECK, CMD.
- Bij login komen daar `DATABASE_PATH`, `mkdir/chown /app/data` en `VOLUME` bij, met poort 5555.

**(c)** Bij het **bouwen** lopen FROM, COPY en RUN, en die maken de lagen van het image. Bij het **starten** gelden CMD, ENV, USER en EXPOSE/HEALTHCHECK. `CMD ["python", "-u", "flask_app.py"]` start de app.

**(d)** *Verschil RUN en CMD?* RUN draait één keer tijdens de build (bv. pip install). CMD draait telkens als een container start.

#### 22. Hoe controleert je script of Docker geïnstalleerd is en of de service werkt?
**(a)**
```bash
server$ grep -n 'command -v docker\|systemctl\|docker info\|hello-world' ~/flask_deployement/server/prep_docker.sh
server$ command -v docker ; systemctl is-active docker ; sudo docker run --rm hello-world
```

**(b)** `/usr/bin/docker`, `active`, "Hello from Docker!".

**(c)** `command -v docker` geeft het pad als het programma bestaat, anders exitcode 1 (dan wordt `docker.io` geïnstalleerd). `systemctl enable --now docker` start de service. `docker info` vraagt de daemon om info, en `hello-world` test de hele keten: image downloaden, container maken en draaien.

**(d)** *Waarom `sudo docker`?* De Docker-daemon draait als root. Een gewone gebruiker moet sudo gebruiken of in de groep `docker` zitten.

#### 23. Toon een image en de bijhorende container. Hoe start je uit hetzelfde image een tweede container?
**(a)**
```bash
server$ sudo docker images | grep flask-app
server$ sudo docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Ports}}'
server$ sudo docker run -d --name flask-app-2 -p 5060:5050 flask-app-image
server$ curl -s localhost:5060/health
server$ sudo docker rm -f flask-app-2                      # opruimen
```

**(b)** Twee containers van hetzelfde image, op 5050 en 5060.

**(c)** Het image is het sjabloon, een container is een draaiende instantie ervan. Elke container heeft een unieke naam en een vrije hostpoort nodig. De containerpoort mag gelijk blijven (5050), want elke container heeft zijn eigen netwerk.

**(d)** *Waarom is 5060 niet extern bereikbaar?* Er is geen Static PAT-regel voor, en ufw laat 5060 niet toe.

#### 24. Toon de poortkoppelingen van beide containers. Verschil tussen `EXPOSE 5050` en `-p 5050:5050`?
**(a)**
```bash
server$ sudo docker port flask-app ; sudo docker port flask-app-login
```

**(b)** `5050/tcp -> 0.0.0.0:5050` en `5555/tcp -> 0.0.0.0:5555`.

**(c)** `EXPOSE` is documentatie in het image ("deze app luistert op 5050") en opent niets. `-p host:container` bij `docker run` maakt de echte koppeling van een serverpoort naar de containerpoort. Alleen daardoor is de app van buiten de server bereikbaar.

**(d)** *Wat doet `-p 8080:5050`?* Dan is de app op de server bereikbaar op 8080. In de container blijft ze op 5050.

#### 25. Stop één container en start hem opnieuw. Hoe controleer je configuratie, logs en bereikbaarheid?
**(a)**
```bash
server$ sudo docker stop flask-app ; sudo docker ps -a --filter name=flask-app
server$ curl -sk https://localhost:5555/health        # login-app werkt nog
server$ sudo docker start flask-app
server$ sudo docker inspect -f '{{.State.Status}} {{.HostConfig.PortBindings}} {{.HostConfig.RestartPolicy.Name}}' flask-app
server$ sudo docker logs --tail 5 flask-app ; curl -s localhost:5050/health
```

**(b)**
- Status `Exited (0)`, daarna `running map[5050/tcp:[{ 5050}]] unless-stopped`.
- Logs met "Running on all addresses".
- De health check antwoordt.

**(c)** `docker stop` stopt alleen dat ene proces. De andere container en het volume blijven. `docker start` start dezelfde container met dezelfde instellingen. Met `inspect` controleer je de configuratie (poorten, restart-policy, volumes, env).

**(d)** *Verschil `docker stop` en `docker rm`?* Na stop bestaat de container nog (`docker ps -a`) en kan je hem opnieuw starten. Na rm is hij weg en moet je hem opnieuw maken met `docker run`.

### Testen en technisch inzicht

#### 26. Een app werkt via localhost maar niet extern. Hoe vind je waar het verkeer vastloopt?
**(a)** Werk van binnen naar buiten:
```bash
server$ curl -s localhost:5050/health                      # 1. app zelf
server$ sudo ss -lntp | grep :5050                         # 2. luistert op 0.0.0.0 (niet 127.0.0.1)?
server$ curl -s 10.123.0.254:5050/health                   # 3. op het LAN-adres
server$ sudo ufw status                                    # 4. firewall laat 5050 toe?
client-1$ curl -s http://10.123.0.254:5050/health          # 5. vanaf de interne client
router-1# show ip nat translations | include 5050          # 6. Static PAT-regel aanwezig?
router-1# show ip interface brief ; show ip route          # 7. interfaces up, route ok?
LABVM$ curl -s http://<ROUTER_IP>:50505/health            # 8. extern
```

**(b)** De eerste stap die faalt, wijst de oorzaak aan.

**(c)** Typische oorzaken:
- De app luistert op 127.0.0.1.
- `-p` ontbreekt.
- ufw blokkeert de poort.
- De Static PAT-regel ontbreekt of heeft een verkeerde poort.
- `ip nat inside/outside` staat verkeerd.
- De default route van de server ontbreekt (antwoorden raken niet terug).

**(d)** *Hoe zie je dat de app op 127.0.0.1 luistert?* In `ss -lntp` staat dan `127.0.0.1:5050` in plaats van `0.0.0.0:5050`.

#### 27. Een container staat niet in `docker ps`. Is hij gestopt, nooit aangemaakt of meteen gecrasht?
**(a)**
```bash
server$ sudo docker ps -a --filter name=flask-app
server$ sudo docker inspect -f '{{.State.Status}} exit={{.State.ExitCode}} {{.State.Error}}' flask-app
server$ sudo docker logs flask-app | tail
```

**(b)**
- **Nooit aangemaakt:** niet in `ps -a`, en inspect geeft "No such object".
- **Gestopt:** `Exited (0)` of `(137)` na `docker stop`/kill.
- **Gecrasht:** `Exited (1)`, en in de logs een traceback (bv. ModuleNotFoundError).

**(c)** `docker ps` toont alleen draaiende containers, `ps -a` toont ze allemaal. De exitcode en de logs vertellen waarom de container stopte.

**(d)** *Wat doet `--restart unless-stopped` bij een crash?* Docker herstart de container automatisch. In `docker ps` zie je dan "Restarting" of een korte uptime.

#### 28. Toon een zichtbare wijziging die je via GitHub hebt uitgerold. Hoe bewijs je dat de externe client de nieuwe versie krijgt?
**(a)**
```bash
LABVM$ sed -i 's/APP_VERSION = "1.1"/APP_VERSION = "1.2"/' flask_app/flask_app.py
LABVM$ git commit -am "flask_app versie 1.2" && git push
LABVM$ bash labvm/deploy_docker.sh
LABVM$ curl -s http://<ROUTER_IP>:50505/health
LABVM$ bash labvm/status.sh | head -8          # commit server = GitHub
```
Ververs daarna de browser op `http://<ROUTER_IP>:50505`.

**(b)**
- `"version":"1.2"`.
- Bovenaan de pagina "flask_app — Versie 1.2".
- De commit-ID's zijn gelijk.
- De login-app blijft werken en het account bestaat nog.

**(c)** De keten is: wijzigen → commit → push naar GitHub → het deploy-script doet `git pull` op de server, bouwt een nieuw image en vervangt de container. Het bewijs komt van buitenaf (via de router), samen met de gelijke commit-ID's.

**(d)** *Waarom ging de build zo snel?* Alleen `flask_app.py` wijzigde, dus de pip-laag kwam uit de build-cache ("CACHED").

#### 29. Toon met testresultaten dat beide apps intern en extern werken. Hoe controleer je de login (geldig en ongeldig)?
**(a)**
```bash
LABVM$ sh labvm/test_e2e.sh <ROUTER_IP> 50505 55555       # extern
client-1$ sh test_e2e.sh 10.123.0.254                      # intern (Alpine; eerst apk add curl)
LABVM$ curl -sk -F username=demo -F password=Geheim12345 https://<ROUTER_IP>:55555/signup/v2
LABVM$ curl -sk -F username=demo -F password=Geheim12345 https://<ROUTER_IP>:55555/login/v2
LABVM$ curl -sk -F username=demo -F password=fout        https://<ROUTER_IP>:55555/login/v2
```
Zie ook `docs/TESTRESULTATEN.md`.

**(b)**
- 13 geslaagd.
- "V2 login successful (secure)" bij het juiste wachtwoord.
- "Invalid username or password" (HTTP 401) bij het foute.

**(c)** De test controleert beide apps, signup, een geldige en een ongeldige login, de sessie (accountpagina) en dat de accountpagina zonder login geweigerd wordt. Intern betekent zonder NAT, extern betekent via Static PAT.

**(d)** *Hoe breng je test_e2e.sh naar client-1?* Met `wget` of `curl` van de raw-URL op GitHub, of door het bestand te kopiëren en te plakken in `vi`.

#### 30. Vergelijk je venv en je container. Welke aanpak kies je voor tien servers en waarom?
**(a)** Toon de tabel in hoofdstuk 5, en verder:
```bash
server$ du -sh ~/venvs/* ; sudo docker images | grep flask-app
```

**(b)** De venv-grootte en de image-grootte (~200 MB).

**(c)** Voor tien servers kies ik Docker: één image, overal identiek, alleen Docker nodig op elke server. Bovendien zitten herstarten, healthchecks en volumes ingebouwd. Met een registry pullen de servers het image, in plaats van het tien keer te bouwen.

**(d)** *Nadeel van Docker?* Je hebt een extra laag en de Docker Engine nodig, images zijn groter, en debuggen loopt via `docker logs`/`exec`.

### Extra (les 16 december): persistente data

#### 31. Waar staat de login-database bij venv en bij Docker? Toon dat een account blijft bestaan na een nieuwe deployment. Wat gebeurt er met de data bij `docker rm` en bij `docker volume rm`?
**(a)**
```bash
LABVM$ bash labvm/show_db.sh
server$ sudo docker volume ls ; sudo docker volume inspect flask_login_data
LABVM$ bash labvm/test_persistentie.sh                    # deploy -> login lukt nog
LABVM$ bash labvm/test_persistentie.sh --met-volume-rm    # ook volume weg -> backup terug
```

**(b)**
- venv: `~/flask_data/login/users.db`.
- Docker: volume `flask_login_data`, met Mountpoint `/var/lib/docker/volumes/flask_login_data/_data`. In de container is dat `/app/data/users.db`.
- "OK: account is bewaard gebleven".
- Na `volume rm`: "Invalid username or password". Na het terugzetten van de backup: weer "successful".

**(c)**
- Bij venv staat de database buiten de repo, dus `git pull` en herstarten raken haar niet.
- Bij Docker schrijft de app in `/app/data`, en dat is een named volume dat los van de container bestaat.
- `docker rm` verwijdert alleen de container; het volume en de data blijven.
- `docker volume rm` verwijdert de data echt. Daarom maakt `backup_db.sh` eerst een backup.

**(d)** *Verschil named volume en bind mount?*
- Een named volume wordt door Docker beheerd (`/var/lib/docker/volumes`).
- Een bind mount (`-v /home/cisco/data:/app/data`) koppelt een map die je zelf kiest.

Beide overleven `docker rm`.
