#!/bin/bash
# Copyright (C) 2026  papy cyber
# Installe (ou retire, avec --retirer) l'agent qui lance le service Gulliver (fork pour macOS, 2026-12-10) :
# le service est lancé à l'ouverture de session, et relancé s'il s'arrête **mal** (plantage, processus tué,
# démarrage manqué).  Un arrêt voulu est respecté : le service sort alors avec le code 0, et launchd le
# laisse tranquille (KeepAlive / SuccessfulExit false).  Agent de l'utilisateur seulement
# (~/Library/LaunchAgents), sans droit d'administrateur.
#
#   bash macos/service/install.sh              installe l'agent
#   bash macos/service/install.sh --retirer    le retire (le service en cours est arrêté)
#
# Variables : GULLIVER_AGENT_LABEL et GULLIVER_AGENT_HOME servent aux essais (agent et données à part).
set -u
LABEL=${GULLIVER_AGENT_LABEL:-fr.fork.gulliver.service}
PLIST=$HOME/Library/LaunchAgents/$LABEL.plist
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
HOME_DIR=${GULLIVER_AGENT_HOME:-$ROOT/build/gulliver-home}
PROGRAM=$ROOT/build/macos-gulliver/bin/gulliver-service

if [ "${1:-}" = "--retirer" ]; then
  launchctl bootout "gui/$(id -u)/$LABEL" 2> /dev/null
  rm -f "$PLIST"
  echo "agent retiré : $LABEL"
  exit 0
fi

[ -x "$PROGRAM" ] || { echo "manque : $PROGRAM (construire Gulliver d'abord)"; exit 1; }
[ -d "$HOME_DIR" ] || { echo "manque : $HOME_DIR (les données du service)"; exit 1; }

# Le port qu'on vérifie : celui de l'accès réseau quand il est ouvert (c'est lui que le tunnel Cloudflare
# joint), sinon le port local.  plutil lit le JSON des réglages, aucun outil de plus n'est nécessaire.
lire() { plutil -extract "$1" raw -o - -- "$HOME_DIR/settings.json" 2> /dev/null; }
if [ "$(lire lan)" = true ]; then PORT=$(lire lan_port); else PORT=$(lire port); fi
[ -n "${PORT:-}" ] || PORT=18443

# launchd ne sait pas adopter un processus déjà lancé : un service qui tourne garderait son port, et
# l'agent échouerait une fois par minute.  On refuse plutôt que d'arrêter un service qui écrit peut-être
# une réponse.
if /usr/sbin/lsof -nP -iTCP:"$PORT" -sTCP:LISTEN > /dev/null 2>&1 \
   && ! launchctl print "gui/$(id -u)/$LABEL" > /dev/null 2>&1; then
  echo "le service tourne déjà sur le port $PORT, lancé à la main."
  echo "attendez qu'il soit au repos, arrêtez-le (kill -TERM <pid>), puis relancez ce script :"
  echo "  launchd ne sait pas reprendre un processus existant, et son port resterait pris."
  exit 1
fi

launchctl bootout "gui/$(id -u)/$LABEL" 2> /dev/null
mkdir -p "$HOME/Library/LaunchAgents" "$HOME_DIR/logs"
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$PROGRAM</string><string>--console</string></array>
  <key>EnvironmentVariables</key>
  <dict><key>GULLIVER_HOME</key><string>$HOME_DIR</string></dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key>
  <dict><key>SuccessfulExit</key><false/></dict>
  <key>ThrottleInterval</key><integer>60</integer>
  <key>StandardOutPath</key><string>$HOME_DIR/logs/console.log</string>
  <key>StandardErrorPath</key><string>$HOME_DIR/logs/console.log</string>
  <key>ProcessType</key><string>Standard</string>
</dict>
</plist>
PL
plutil -lint "$PLIST" > /dev/null || { echo "plist invalide"; exit 1; }
launchctl bootstrap "gui/$(id -u)" "$PLIST" || { echo "launchctl a refusé l'agent"; exit 1; }
echo "agent installé : $LABEL"
echo "  données : $HOME_DIR"
echo "  relancé s'il s'arrête mal ; un arrêt voulu (kill -TERM) est respecté"
