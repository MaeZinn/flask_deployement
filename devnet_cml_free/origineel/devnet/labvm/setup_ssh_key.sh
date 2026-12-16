#!/bin/bash
# ============================================================
# setup_ssh_key.sh - één keer uitvoeren: inloggen op de server zonder wachtwoord
# Waar:   LABVM (of laptop met Git Bash)
# Start:  bash labvm/setup_ssh_key.sh       (vraagt ÉÉN keer het serverwachtwoord)
# Waarom: de deployscripts maken meerdere SSH-verbindingen. Met een sleutelpaar
#         (privé-sleutel blijft op LABVM, publieke sleutel gaat naar de server)
#         hoef je niet telkens het wachtwoord te typen -> echte automatisering.
# ============================================================
set -e
source "$(dirname "$0")/config.sh"

# 1. Sleutelpaar maken als het nog niet bestaat (-N "": zonder wachtwoordzin)
if [ ! -f ~/.ssh/id_ed25519 ]; then
    ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519
fi

# 2. Publieke sleutel op de server zetten (in ~/.ssh/authorized_keys)
ssh-copy-id -i ~/.ssh/id_ed25519.pub -p "$SSH_PORT" "$SSH_USER@$SERVER"

# 3. Test: BatchMode = nooit om een wachtwoord vragen
ssh -o BatchMode=yes -p "$SSH_PORT" "$SSH_USER@$SERVER" 'echo "OK: inloggen zonder wachtwoord werkt op $(hostname)"'
ssh -o BatchMode=yes -p "$SSH_PORT" "$SSH_USER@$SERVER" 'sudo -n true 2>/dev/null && echo "sudo vraagt geen wachtwoord" || echo "sudo vraagt WEL een wachtwoord (de scripts gebruiken ssh -t, dan kan je het typen)"'
