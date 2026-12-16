#!/bin/sh
# End-to-end test van beide Flask-apps (werkt met sh, ook op Alpine/client-1).
#
#   Intern (client-1 / ubuntu-te):   sh test_e2e.sh 10.123.0.254
#   Extern (LABVM, via Static PAT):  sh test_e2e.sh <router-extern-IP> 50505 55555
#
# Alpine: eerst  sudo apk add curl
set -u
HOST="${1:?Gebruik: sh test_e2e.sh <host> [app-poort] [login-poort]}"
APP_PORT="${2:-5050}"
LOGIN_PORT="${3:-5555}"
APP="http://$HOST:$APP_PORT"
LOGIN="https://$HOST:$LOGIN_PORT"
C="curl -sk --max-time 10"
PASS=0; FAIL=0
check() { if eval "$2" >/dev/null 2>&1; then echo "OK   - $1"; PASS=$((PASS+1)); else echo "FAIL - $1"; FAIL=$((FAIL+1)); fi; }

echo "Test $APP  en  $LOGIN"
echo "Versie flask_app: $($C $APP/health)"

# flask_app
check "flask_app bereikbaar ($APP_PORT)"   "$C -f $APP/health"
check "flask_app: datum/tijd + weer"       "$C $APP/ | grep -q 'Weerbericht'"
check "flask_app: landkaart"               "$C $APP/map | grep -q 'leaflet'"

# flask_app_login - API v1/v2
check "flask_app_login bereikbaar ($LOGIN_PORT, HTTPS)" "$C -f $LOGIN/health"
U="e2e$$"
check "signup v1"         "$C -F username=$U -F password=Geheim123 $LOGIN/signup/v1 | grep -q successful"
check "login v1"          "$C -F username=$U -F password=Geheim123 $LOGIN/login/v1  | grep -q successful"
check "signup v2"         "$C -F username=$U -F password=Geheim123 $LOGIN/signup/v2 | grep -q successful"
check "login v2"          "$C -F username=$U -F password=Geheim123 $LOGIN/login/v2  | grep -q successful"
check "login v2 fout pw"  "$C -F username=$U -F password=fout      $LOGIN/login/v2  | grep -q Invalid"

# flask_app_login - webformulieren met sessie
JAR="/tmp/e2e_jar_$$"; J2="/tmp/e2e_jar2_$$"; W="web$$"
check "web signup" "$C -c $JAR -b $JAR -L -d 'username=$W&password=Geheim123!&confirm=Geheim123!' $LOGIN/signup | grep -q 'Account aangemaakt'"
check "web login + account (num_logins)" "$C -c $JAR -b $JAR -L -d 'username=$W&password=Geheim123!' $LOGIN/login | grep -q 'num_logins'"
check "wachtwoord wijzigen" "$C -c $JAR -b $JAR -L -d 'old_password=Geheim123!&new_password=Nieuw12345&confirm=Nieuw12345' $LOGIN/password | grep -q 'Wachtwoord gewijzigd'"
check "account zonder login geweigerd" "$C -c $J2 -b $J2 -L $LOGIN/account | grep -q 'Log eerst in'"
rm -f "$JAR" "$J2"

echo "Resultaat: $PASS geslaagd, $FAIL mislukt"
[ "$FAIL" -eq 0 ]
