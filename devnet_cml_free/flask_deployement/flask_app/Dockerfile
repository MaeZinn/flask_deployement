# ============================================================
# Dockerfile voor flask_app (microweb-app: datum/tijd, weer, kaart)
# Bouwen (op de CML-server, in deze map):
#     sudo docker build -t flask-app-image .        <- let op het puntje
# Starten:
#     sudo docker run -d --name flask-app -p 5050:5050 flask-app-image
# Wordt automatisch gedaan door labvm/deploy_docker.sh
# ============================================================

# Basis-image: Debian "slim" met Python 3.12 al geïnstalleerd (klein image)
FROM python:3.12-slim

# Python-uitvoer niet bufferen: print/log verschijnt meteen in "docker logs"
ENV PYTHONUNBUFFERED=1

# Werkmap in de container; alle volgende commando's draaien hier
WORKDIR /app

# EERST enkel requirements.txt kopiëren en installeren.
# Docker bewaart elke stap als laag (build-cache): zolang requirements.txt niet
# wijzigt, wordt de pip-stap hergebruikt en gaat een nieuwe build veel sneller.
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# DAN pas de rest van de code (app, templates, static). .dockerignore houdt
# venv/, databases, logs en geheimen buiten het image.
COPY . .

# Niet als root draaien (veiliger): gewone gebruiker "appuser"
RUN useradd --create-home appuser
USER appuser

# Documentatie: de app luistert in de container op poort 5050.
# EXPOSE opent zelf GEEN poort naar buiten; dat doet pas "docker run -p".
EXPOSE 5050

# Docker test zelf of de app gezond is (status "healthy" in docker ps)
HEALTHCHECK CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:5050/health')" || exit 1

# Commando dat draait bij het STARTEN van de container (niet bij het bouwen)
CMD ["python", "-u", "flask_app.py"]
