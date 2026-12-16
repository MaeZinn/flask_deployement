#!/bin/bash
# ============================================================
# show_db.sh - toont de gebruikers in de login-database
# Waar:   LABVM (via SSH naar de server)
# Start:  bash labvm/show_db.sh            (vanuit de root van de repo)
# Toont:  de venv-database (~/flask_data/login/users.db) en de database in de
#         container (volume flask_login_data, /app/data/users.db).
#
# Over de hash: we bewaren NOOIT het wachtwoord zelf, alleen een hash
# (PBKDF2-SHA256 met een willekeurige salt). Een hash is een "vingerafdruk"
# in één richting: je kan controleren of een wachtwoord klopt, maar je kan het
# wachtwoord niet terugrekenen. We tonen hier ook maar de eerste 12 tekens.
# ============================================================
set -e
source "$(dirname "$0")/config.sh"

# Klein Python-programma (sqlite3 zit standaard in Python; de slim-image heeft
# geen sqlite3-programma, daarom Python i.p.v. het commando "sqlite3").
TOON='import sqlite3,sys
db = sqlite3.connect(sys.argv[1])
rijen = db.execute("SELECT USERNAME, HASH, ACCOUNT_CREATED, LAST_LOGIN, NUM_LOGINS FROM USER_HASH").fetchall()
print("      %-15s %-15s %-20s %-20s %s" % ("gebruiker", "hash (begin)", "aangemaakt", "laatste login", "logins"))
for u, h, a, l, n in rijen:
    print("      %-15s %-15s %-20s %-20s %s" % (u, h[:12] + "...", a, l or "-", n))
print("      totaal: %d gebruiker(s)" % len(rijen))'

titel "venv-versie: ~/flask_data/login/users.db"
ssh_srv "if [ -f ~/flask_data/login/users.db ]; then python3 -c '$TOON' ~/flask_data/login/users.db;
         else echo '      (nog geen venv-database)'; fi"

titel "Docker-versie: container flask-app-login, volume flask_login_data"
ssh_tty "if [ -n \"\$(sudo docker ps -q -f name=^flask-app-login\$)\" ]; then
            sudo docker exec flask-app-login python3 -c '$TOON' /app/data/users.db;
         else echo '      (container flask-app-login draait niet)'; fi"
