#!/bin/bash
# ============================================================
# show_db.sh - toont de gebruikers in de login-database
# Waar:   OP DE SERVER ubuntu-te (console of SSH)
# Start:  cd ~/infracloud-2026-2027/devnet && git pull && bash server/show_db.sh
# Toont:  de venv-database (~/flask_data/login/users.db) en de database in de
#         container flask-app-login (volume flask_login_data, /app/data/users.db).
# We bewaren nooit het wachtwoord zelf, alleen een hash (PBKDF2-SHA256 met salt).
# Daarom tonen we alleen het begin van de hash.
# ============================================================

# Klein Python-programma: sqlite3 zit standaard in Python (ook in de container)
TOON='import sqlite3,sys
db = sqlite3.connect(sys.argv[1])
rijen = db.execute("SELECT USERNAME, ACCOUNT_CREATED, LAST_LOGIN, NUM_LOGINS, HASH FROM USER_HASH").fetchall()
print("   %d gebruiker(s)" % len(rijen))
print("   %-15s %-20s %-20s %-7s %s" % ("gebruiker", "aangemaakt", "laatste login", "logins", "hash (begin)"))
for u, a, l, n, h in rijen:
    print("   %-15s %-20s %-20s %-7s %s" % (u, a, l or "-", n, h[:12] + "..."))'

echo "== venv-versie: ~/flask_data/login/users.db"
if [ -f ~/flask_data/login/users.db ]; then
    python3 -c "$TOON" ~/flask_data/login/users.db
else
    echo "   (nog geen database)"
fi

echo
echo "== Docker-versie: container flask-app-login, /app/data/users.db"
if [ -n "$(sudo docker ps -q -f name=^flask-app-login$)" ]; then
    sudo docker exec flask-app-login python3 -c "$TOON" /app/data/users.db
else
    echo "   (container flask-app-login draait niet)"
fi
