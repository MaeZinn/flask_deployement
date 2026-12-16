#!/bin/bash
# ============================================================
# status.sh - alles in één oogopslag
# Waar:   LABVM (via SSH naar de server)
# Start:  bash labvm/status.sh            (vanuit de root van de repo)
# Toont:  commit server vs GitHub, venv-processen + poorten, Docker-images,
#         containers, poorten en volumes, laatste logregels, curl-test
#         (op de server én extern via de router), aantal gebruikers.
# ============================================================
set -e
source "$(dirname "$0")/config.sh"

titel "Commit op de server vs. GitHub"
SERVER_COMMIT=$(ssh_srv "git -C $REPO_DIR rev-parse HEAD" || echo "?")
GITHUB_COMMIT=$(git ls-remote "$REPO_URL" "refs/heads/$BRANCH" | cut -f1)
echo "      server: $SERVER_COMMIT"
echo "      GitHub: $GITHUB_COMMIT"
[ "$SERVER_COMMIT" = "$GITHUB_COMMIT" ] && echo "      -> gelijk" || echo "      -> VERSCHILLEND (opnieuw deployen?)"

# Het server-gedeelte (ps, ss, docker, logs, database) draait op de server
ssh_tty "bash $CODE_DIR/server/status_server.sh"

titel "curl-test extern via router-1 ($ROUTER_IP)"
curl -s  -m 10 -o /dev/null -w "      http://$ROUTER_IP:$EXT_APP_PORT/   -> HTTP %{http_code}\n" "http://$ROUTER_IP:$EXT_APP_PORT/"   || echo "      flask_app extern niet bereikbaar"
curl -sk -m 10 -o /dev/null -w "      https://$ROUTER_IP:$EXT_LOGIN_PORT/  -> HTTP %{http_code}\n" "https://$ROUTER_IP:$EXT_LOGIN_PORT/" || echo "      flask_app_login extern niet bereikbaar"
