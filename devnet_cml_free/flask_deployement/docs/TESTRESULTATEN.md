# Testresultaten

> **Let op:** de tabel hieronder is het **oorspronkelijke** verslag uit de DevNet-sandbox
> (router 10.10.20.180) en is ongewijzigd overgenomen. De tests voor CML Free staan in
> [CML_FREE.md](CML_FREE.md), deel "Tests in CML Free", en moeten nog uitgevoerd worden.

**Status op 15 december:**
- Tests 1–9 en 25 zijn lokaal uitgevoerd op de laptop (Windows, Git Bash, Python 3.13).
- Tests 11–23 zijn uitgevoerd in de DevNet CML-sandbox (nieuwe reservering, lab "Flask App 001": router 10.10.20.180, server ubuntu-te 10.123.0.254), met de scripts van deze repo, vanaf de laptop als LABVM.
- Twee keer haperde de VPN-verbinding even (verbinding afgebroken). De scripts gaven toen een fout en stopten (`set -e`). Na een herstart van het commando lukte alles.

| # | Test | Commando | Verwacht | Werkelijk | OK? |
|---|---|---|---|---|---|
| 1 | Syntax van alle scripts | `for f in labvm/*.sh server/*.sh cicd/*.sh; do bash -n $f; done` | geen uitvoer | geen fouten | OK |
| 2 | `set -e`-test | `bash -c 'set -e; false; echo "dit zie je niet"'; echo $?` | niets geprint, exitcode 1 | niets geprint, exitcode 1 | OK |
| 3 | venv lokaal: pakketten | `python -m venv ...; python -m pip install -r requirements.txt` | Flask 3.1.3 geïnstalleerd | Flask 3.1.3 in beide venvs | OK |
| 4 | Beide apps lokaal (venv), 13 tests | `sh labvm/test_e2e.sh localhost 5050 5555` | 13 geslaagd | 13 geslaagd, 0 mislukt | OK |
| 5 | `debug=False` | log van de app | `Debug mode: off` | `Debug mode: off` (beide apps) | OK |
| 6 | Database via `DATABASE_PATH` | app starten met `DATABASE_PATH=.../users.db` | users.db wordt daar aangemaakt | map + users.db aangemaakt | OK |
| 7 | Login geldig / ongeldig | `curl -sk -F username=... -F password=... https://localhost:5555/login/v2` | geldig: successful, fout: Invalid | "V2 login successful", "Invalid username or password" | OK |
| 8 | Persistentie lokaal (app herstart) | account → app stoppen → starten → login | login lukt nog | login lukt na herstart | OK |
| 9 | show_db-programma | snippet uit `labvm/show_db.sh` | tabel, hash ingekort | 3 gebruikers, hash 12 tekens + "..." | OK |
| 10 | Docker lokaal | `docker build` / `docker run` | images bouwen | Docker staat niet op de laptop; getest op de server (16–22) | n.v.t. |
| 11 | SSH zonder wachtwoord | `ssh -o BatchMode=yes -p 2222 cisco@10.10.20.180 hostname` | geen wachtwoordvraag | `ubuntu-te`, ook `sudo -n` OK (publieke sleutel via cloud-init van het lab; `setup_ssh_key.sh` doet hetzelfde met ssh-copy-id) | OK |
| 12 | Deployment venv | `bash labvm/deploy_venv.sh` | blokken 1–6 zonder fout, HTTP 200, commit gelijk | HTTP 200 intern (5050/5555) en extern (50505/55555), "OK: de server draait de laatste versie van GitHub" | OK |
| 13 | 2e uitvoering venv | `bash labvm/deploy_venv.sh` (nog eens) | geen fouten | exitcode 0; "alles is al aanwezig", "venv bestaat al", "sleutel bestaat al"; apps gestopt en opnieuw gestart | OK |
| 14 | Extern venv | `sh labvm/test_e2e.sh 10.10.20.180 50505 55555` | 13 geslaagd | 13 geslaagd, 0 mislukt | OK |
| 15 | Eén app stoppen | `server/stop_venv.sh flask_app` + `sudo ss -lntp` | alleen 5555 luistert nog | alleen 5555 luisterde, login-app gaf nog HTTP 200; na `start_venv.sh flask_app` weer beide | OK |
| 16 | Deployment Docker | `bash labvm/deploy_docker.sh` | images gebouwd, 2 containers, `docker port` correct, HTTP 200 | hello-world OK, 2 containers Up, `5050/tcp -> 0.0.0.0:5050`, `5555/tcp -> 0.0.0.0:5555`, HTTP 200 intern en extern; venv-apps eerst gestopt | OK |
| 17 | 2e uitvoering Docker | `bash labvm/deploy_docker.sh` (nog eens) | geen fout, containers vervangen | exitcode 0; backups venv- en Docker-DB, containers "gestopt en verwijderd" en opnieuw gestart; build uit cache (CACHED) | OK |
| 18 | Extern Docker | `sh labvm/test_e2e.sh 10.10.20.180 50505 55555` | 13 geslaagd | 13 geslaagd, 0 mislukt | OK |
| 19 | Intern (binnen het lab) | `sh ~/test_e2e.sh 10.123.0.254` op ubuntu-te | 13 geslaagd | 13 geslaagd, 0 mislukt (op client-1 Alpine: `apk add curl` + zelfde commando) | OK |
| 20 | Persistentie Docker | `bash labvm/test_persistentie.sh` | "OK: account is bewaard gebleven", volume getoond | login vóór en na redeploy "successful", "OK: account is bewaard gebleven", volume `flask_login_data`, Mountpoint `/data/docker/volumes/flask_login_data/_data` | OK |
| 21 | Volume verwijderen + backup terug | `bash labvm/test_persistentie.sh --met-volume-rm` | na volume rm: Invalid; na restore: successful | "Invalid username or password" → backup terug → "V2 login successful". (1e poging faalde: naamconflict flask-app; script aangepast om `stop_containers.sh` te gebruiken) | OK |
| 22 | Update 1.1 → 1.2 | versie aanpassen, commit, `git push`, `bash labvm/deploy_docker.sh` | `"version":"1.2"`, login werkt nog | vóór `1.1`, na deployment "Versie 1.2" op de pagina; login van het testaccount nog "successful" | OK |
| 23 | Status | `bash labvm/status.sh` | commit gelijk | server en GitHub allebei `0732556` → "gelijk" | OK |
| 24 | Router NAT | op de router-console: `show ip nat translations` / `show ip nat statistics` | 3+ static-regels + dynamische bij verkeer | config bevat static PAT 22→2222, 5050→50505, 5555→55555 (+8080/8443); extern bereikbaar (tests 14/18). Console-uitvoer zelf nog te tonen | deels |
| 25 | Unit tests | `python -m unittest discover -s tests -v` | alle tests OK | `Ran 11 tests ... OK` | OK |
| 26 | Jenkins-pipeline | `bash cicd/start_jenkins.sh` + Build Now | alle stages groen | nog niet uitgevoerd (deel 2, in de les) | NOG UITVOEREN |
| 27 | Volledig nieuw lab uit `lab/flask_lab.yaml` | oud lab gestopt, nieuw lab geïmporteerd via de CML-API en gestart, daarna `bash labvm/alles_uitvoeren.sh` | alles werkt vanaf nul | CML-import zonder waarschuwingen, SSH via de router na ± 140 s. Script: git clone, pip- en venv-pakketten geïnstalleerd, docker.io geïnstalleerd, venv 13/13, Docker 13/13, persistentie OK, commit gelijk, "ALLES GESLAAGD" in 302 s, router 55555 meteen OK. (Dezelfde API-aanroepen als `nieuw_lab.sh`, maar uitgevoerd vanuit de CML-webpagina.) | OK |
