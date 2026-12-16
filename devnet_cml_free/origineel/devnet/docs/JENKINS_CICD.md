# Deel 2 (16 december): CI/CD-pipeline met Jenkins en unit tests

Dit is lab 6.3.6 *Build a CI/CD Pipeline Using Jenkins*, toegepast op mijn eigen apps in plaats van `sample_app`.

## Begrippen
- **CI (Continuous Integration):** bij elke wijziging op GitHub wordt de code automatisch opgehaald, getest en gebouwd.
- **CD (Continuous Delivery/Deployment):** daarna wordt de nieuwe versie ook automatisch (test-)gedeployed.
- **Unit test:** een kleine, snelle test van één stukje code. Hij draait zonder server en zonder netwerk, via de test client van Flask.
- **End-to-end test:** test de volledige keten (netwerk, router, container, app) met `curl`, zoals `labvm/test_e2e.sh`.
- **Jenkins:** een automatisatieserver die "jobs" en "pipelines" uitvoert.
- **Jenkinsfile:** de pipeline als code, met stages die na elkaar lopen. Faalt een stage, dan stopt de pipeline.

## Unit tests (map `tests/`)

| Bestand | Test |
|---|---|
| `tests/test_flask_app.py` | `/health` geeft de versie; "Versie x" staat op de pagina; de kaart werkt; een onbekende pagina geeft 404 |
| `tests/test_flask_app_login.py` | de database staat op `DATABASE_PATH`; signup en een geldige login; een ongeldige login geeft 401; een dubbele gebruiker wordt geweigerd; het wachtwoord staat niet in klare tekst (hash van 64 tekens); hetzelfde wachtwoord geeft een andere hash (salt); `/account` vraagt eerst een login |

Zo start je ze (in een venv met de requirements van beide apps):
```bash
cd devnet
python -m unittest discover -s tests -v       # Resultaat: Ran 11 tests ... OK
```
De weer-API wordt in de test vervangen door een vaste waarde (`mock.patch`), want een unit test mag niet van internet afhangen.

## Jenkins starten

Waar: op een machine met Docker, dus LABVM/DEVASC VM of ubuntu-te in CML.
```bash
cd ~/infracloud-2026-2027/devnet
bash cicd/start_jenkins.sh                 # op LABVM: http://localhost:8080
HOSTPOORT=80 bash cicd/start_jenkins.sh    # op ubuntu-te: extern http://10.10.20.180:8080
                                           # (router: Static PAT 8080 -> 10.123.0.254:80)
```
Het script:
- start `jenkins/jenkins:lts` met het volume `jenkins-data` en `/var/run/docker.sock`;
- kopieert de Docker-CLI van de host in de container;
- toont het eerste admin-wachtwoord.

**In de browser:**
1. Plak het admin-wachtwoord om Jenkins te ontgrendelen.
2. Kies "Install suggested plugins".
3. Maak je admin-gebruiker aan. Kies zelf het wachtwoord en noteer het niet in git.

## Pipeline maken
1. **New Item** → naam `FlaskPipeline` → **Pipeline** → OK.
2. Onder **Pipeline**:
   - Definition: *Pipeline script from SCM*
   - SCM: *Git*
   - Repository URL: `https://github.com/Unluckydodo/infracloud-2026-2027.git`
   - Branch: `*/main`
   - Script Path: `devnet/cicd/Jenkinsfile`
3. Klik **Save** en daarna **Build Now**.
4. Bekijk het resultaat in de **Stage View** of in de **Console Output**.

## De stages van `cicd/Jenkinsfile`

| Stage | Wat | Waarom |
|---|---|---|
| Preparation | oude CI-containers `flask-app-ci`/`flask-app-login-ci` verwijderen (`catchError`: geen fout als ze niet bestaan) | een tweede build geeft geen naamconflict |
| Unit tests | `python -m unittest` in een tijdelijke `python:3.12-slim`-container (`--volumes-from jenkins_server` geeft toegang tot de workspace) | kapotte code wordt gestopt vóór er een image gebouwd wordt |
| Build | `docker build` van beide images (`-ci`) | hetzelfde als in de deployment |
| Deploy (test) | containers op 5060 en 5565 (niet 5050/5555, zodat de echte deployment blijft draaien) | testomgeving naast productie |
| Results | `curl` van `/health`, plus een signup, een geldige login en een ongeldige login via `172.17.0.1` (de Docker-host gezien vanuit Jenkins) | end-to-end controle |

**Demo "fout opvangen":**
1. Bouw een fout in: verander in `flask_app_login/flask_app_login.py`, functie `login_v2`, de regel `return "Invalid username or password\n", 401` in `return "Invalid username or password\n", 200`.
2. Commit en push de wijziging.
3. Klik **Build Now**. De stage *Unit tests* wordt rood (`test_ongeldige_login: 200 != 401`) en de pipeline stopt, dus er wordt niets gebouwd of gedeployed.
4. Draai de wijziging terug (`git revert HEAD` en `git push`): de pipeline wordt weer groen.

## Mogelijke vragen
- **Waarom zit Docker-in-Docker via `docker.sock`?** Jenkins draait zelf in een container. Via de socket gebruikt het de Docker-engine van de host, zodat de gebouwde containers naast Jenkins draaien en niet erin.
- **Verschil tussen een job en een pipeline?** Een job (freestyle) is één taak. Een pipeline zet meerdere stages in volgorde, als code (Jenkinsfile) in git, dus met versiebeheer.
- **Wat als een stage faalt?** De volgende stages worden overgeslagen en de build wordt rood (FAILURE). Het principe is hetzelfde als `set -e` in een Bash-script.
- **Waarom unit tests én end-to-end tests?** Unit tests zijn snel en tonen precies wélke functie fout is. End-to-end tests tonen dat het geheel werkt (netwerk, poorten, container).
