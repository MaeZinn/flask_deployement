# Demo-spiekbrief (evaluatie)

## Vooraf klaarzetten (30 min. op voorhand)

1. **CML-sandbox:** reserveer de sandbox, verbind de VPN en start het lab. Router-1 moet `10.10.20.180` hebben. Test met `ping 10.10.20.180` vanaf de laptop.
2. **Terminal 1 (Git Bash, laptop = LABVM):**
   ```bash
   cd ~/infracloud-2026-2027/devnet && git pull
   bash labvm/setup_ssh_key.sh       # alleen als het een nieuwe sandbox is (1x wachtwoord)
   bash labvm/deploy_docker.sh       # images al gebouwd, alles draait
   bash labvm/status.sh              # alles groen?
   ```
3. **Terminal 2:** SSH-sessie op de server: `ssh -p 2222 cisco@10.10.20.180`.
4. **CML-tabblad:** console van router-1 (`enable`) en van client-1 (Alpine).
5. **Browser:** `http://10.10.20.180:50505` en `https://10.10.20.180:55555` (certificaatwaarschuwing al aanvaard), en de GitHub-repo.
6. **Testaccount:** maak er één aan via `/signup` (bv. `demo` / `Geheim12345`).

> Nieuwe sandbox? Doe dan de sandbox-fixes uit de README: E0/0-adres en route op router-1, DNS (OpenDNS) en `/etc/hosts` voor open-meteo op ubuntu-te.

## Volgorde van de demo (± 10 min.)

| # | Toon | Commando | Zeg |
|---|---|---|---|
| 1 | Repo | GitHub-pagina `devnet/` | "Alles om te installeren staat hier: code, templates, static, requirements met vaste versies, Dockerfiles, scripts." |
| 2 | Router | `router-1# show running-config \| include nat` | "PAT overload geeft de server internet; Static PAT 50505→5050 en 55555→5555." |
| 3 | Deel 1 | `bash labvm/deploy_venv.sh` | "LABVM doet alleen ssh. Op de server: git pull, prep-script, backup, stoppen via PID, nohup-start, testen, commit vergelijken." |
| 4 | Processen | `bash labvm/status.sh` | "Hier zie je welke PID op welke poort luistert, de logs, en dezelfde commit als GitHub." |
| 5 | Deel 2 | `bash labvm/deploy_docker.sh` | "Dezelfde aanpak met images en containers; de 2e uitvoering geeft geen fout." |
| 6 | Docker | server: `sudo docker ps`, `sudo docker port flask-app`, `sudo docker volume ls` | "`-p` koppelt de serverpoort aan de containerpoort; EXPOSE is alleen documentatie." |
| 7 | Extern | `sh labvm/test_e2e.sh 10.10.20.180 50505 55555` | "13 tests via de router: beide apps en een geldige en ongeldige login." |
| 8 | Persistentie | `bash labvm/show_db.sh` → `bash labvm/test_persistentie.sh` | "Het account overleeft een nieuwe deployment dankzij het volume flask_login_data." |
| 9 | Update | versie 1.1→1.2 in `flask_app/flask_app.py`, `git commit -am "versie 1.2" && git push`, `bash labvm/deploy_docker.sh`, browser verversen | "De wijziging komt via GitHub; de pip-laag kwam uit de cache." |

## Snelle antwoorden

- **set -e:** `bash -c 'set -e; false; echo "dit zie je niet"'`. Het script stopt bij de eerste fout, zodat de app nooit half geïnstalleerd start.
- **nohup / & / $!:**
  - `nohup` laat het proces doorlopen na het sluiten van SSH.
  - `&` zet het op de achtergrond.
  - `$!` is de PID, die in `~/flask_data/run/<app>.pid` bewaard wordt.
- **Eén app stoppen:** `bash ~/infracloud-2026-2027/devnet/server/stop_venv.sh flask_app`. Opnieuw starten doe je met `start_venv.sh flask_app`.
- **Container weg?**
  - `sudo docker ps -a` toont ook gestopte containers.
  - `sudo docker inspect -f '{{.State.Status}} {{.State.ExitCode}}' flask-app` toont status en exitcode.
  - `sudo docker logs flask-app` toont de fout.
- **Extern werkt niet:** zoek van binnen naar buiten:
  1. `curl localhost:5050`
  2. `ss -lntp` (0.0.0.0?)
  3. ufw
  4. client-1
  5. `show ip nat translations`
  6. route
- **Database:**
  - venv: `~/flask_data/login/users.db`.
  - Docker: volume `flask_login_data` op `/app/data`.
  - `docker rm` laat de data staan, `docker volume rm` wist ze. Daarom eerst `backup_db.sh`.
- **Waar staat wat:**
  - `labvm/` draait op LABVM (alleen ssh, scp, curl).
  - `server/` draait op ubuntu-te.
  - De volledige uitleg staat in `docs/UITLEG.md`.

## Fouten die de evaluator kan geven (en de oplossing)

| Fout | Zie je | Oplossing |
|---|---|---|
| `sudo docker stop flask-app` | extern geen antwoord, `docker ps -a`: Exited | `sudo docker start flask-app` |
| Verkeerde poort `-p 5051:5050` | `docker port` toont 5051 | `sudo docker rm -f flask-app` + `bash server/run_containers.sh` (of `deploy_docker.sh`) |
| Static PAT-regel weg | `show ip nat translations` zonder 50505 | `ip nat inside source static tcp 10.123.0.254 5050 interface Ethernet0/0 50505` |
| venv-app gekilled | `ss` toont 5050 niet | `bash server/start_venv.sh flask_app` |
| Pakket ontbreekt | log: `ModuleNotFoundError` | toevoegen aan `requirements.txt`, prep-script opnieuw / herbouwen |

## Alles in één keer (ook op een gewiste sandbox)
Op de LABVM (Ubuntu), eenmalig: `git clone https://github.com/Unluckydodo/infracloud-2026-2027.git`
```bash
cd ~/infracloud-2026-2027/devnet
git pull
bash labvm/alles_uitvoeren.sh --pauze           # wacht op Enter na elke stap (handig tijdens de demo)
bash labvm/alles_uitvoeren.sh --met-volume-rm   # ook volume verwijderen + backup terugzetten
bash labvm/alles_uitvoeren.sh 10.10.20.181      # als router-1 een ander extern IP heeft
```
Stap 0 maakt een gewiste of nieuwe sandbox automatisch klaar (`server/fix_sandbox.sh`):
- **server bereikbaar?** Zo niet: VPN, lab gestart en IP controleren.
- **SSH-sleutel:** een oude host-sleutel wordt vergeten. Staat er nog geen sleutel op de server, dan typ je één keer het wachtwoord van cisco.
- **DNS:** 1.1.1.1 en 8.8.8.8 zijn geblokkeerd in de sandbox, dus het script stelt OpenDNS in. Anders werken git clone, apt en pip niet.
- **apt:** security.ubuntu.com wordt vervangen door archive.ubuntu.com.
- **Weer-API:** OpenDNS blokkeert api.open-meteo.com, dus het echte IP komt in /etc/hosts.
- **Geen router-regel voor 55555?** De login-app werkt dan via de standaard-NAT van het lab: https://10.10.20.180:8443 (router 8443 → server 443 → iptables → 5555). Het script toont dan ook de router-commando's voor 55555.

Daarna volgen de stappen: venv-deployment, test, Docker-deployment, test, persistentie, database tonen en status (± 4 minuten). Op het einde staat "ALLES GESLAAGD" en de twee URL's.

## Lab verwijderd? Nieuw lab maken + alles installeren
```bash
cd ~/infracloud-2026-2027/devnet
git pull
bash labvm/nieuw_lab.sh            # of: bash labvm/nieuw_lab.sh --pauze
```
1. Draait er al een lab op 10.10.20.180? Dan maakt het script geen nieuw lab en start het meteen `alles_uitvoeren.sh`.
2. Anders vraagt het je **CML-gebruiker en -wachtwoord** (van je sandbox-reservering) en een **nieuw wachtwoord voor cisco** in het lab. Je typt ze zelf; ze komen niet in git.
3. Het vult `lab/flask_lab.yaml` in met het IP, het wachtwoord, de SSH-sleutel van deze LABVM en het IP van de weer-API.
4. Het importeert het lab in CML en start het: router-1 (NAT + Static PAT 2222/50505/55555/8080/8443), SW2, client-1 (Alpine) en ubuntu-te.
5. Het wacht tot de server via de router bereikbaar is en voert daarna `alles_uitvoeren.sh` uit.
