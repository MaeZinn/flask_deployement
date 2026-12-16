# ============================================================
# Dockerfile voor flask_app_login (registreren/inloggen, HTTPS op 5555)
# Bouwen (op de CML-server, in deze map):
#     sudo docker build -t flask-app-login-image .
# Starten (database in het named volume flask_login_data):
#     sudo docker run -d --name flask-app-login -p 5555:5555 \
#        -v flask_login_data:/app/data -e DATABASE_PATH=/app/data/users.db \
#        -e SECRET_KEY=... flask-app-login-image
# Wordt automatisch gedaan door labvm/deploy_docker.sh
# ============================================================

# Basis-image: Debian "slim" met Python 3.12 al geïnstalleerd
FROM python:3.12-slim

# Logs meteen tonen in "docker logs"; standaardpad van de database
ENV PYTHONUNBUFFERED=1 \
    DATABASE_PATH=/app/data/users.db

# Werkmap in de container
WORKDIR /app

# Eerst requirements (build-cache: deze laag wordt hergebruikt als ze niet wijzigt)
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Dan de code (app, templates, static, testscripts)
COPY . .

# Gewone gebruiker + map voor de database die van die gebruiker is.
# Een nieuw named volume neemt de eigenaar van deze map over,
# zodat appuser er users.db in mag schrijven.
RUN useradd --create-home appuser && mkdir -p /app/data && chown appuser /app/data
USER appuser

# Hier staat de database: Docker bewaart deze map in een volume (buiten de container)
VOLUME ["/app/data"]

# Documentatie: de app luistert in de container op poort 5555 (HTTPS)
EXPOSE 5555

# Gezondheidscontrole (self-signed certificaat -> niet verifiëren)
HEALTHCHECK CMD python -c "import ssl,urllib.request; urllib.request.urlopen('https://127.0.0.1:5555/health', context=ssl._create_unverified_context())" || exit 1

# Startcommando van de container
CMD ["python", "-u", "flask_app_login.py"]
