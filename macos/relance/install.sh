#!/bin/bash
# Copyright (C) 2026  papy cyber
# License: Boost Software License   See LICENSE.txt for the full license.
#
# Installe (ou retire, avec --retirer) la relance du travail (fork pour macOS, 2026-12-06) : quatre fois par jour,
# launchd lance macos/relance/relance.sh, qui ouvre une séance Claude Code non interactive sur le chantier en cours.
# Agent de l'utilisateur seulement (~/Library/LaunchAgents), sans droit d'administrateur.
#
# Pas de RunAtLoad : une séance de deux heures qui s'ouvrirait pendant que l'humain allume son Mac le gênerait.
LABEL=fr.fork.gulliver.relance
PLIST=$HOME/Library/LaunchAgents/$LABEL.plist
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SCRIPT=$ROOT/macos/relance/relance.sh
[ "$1" = "--retirer" ] || [ -r "$SCRIPT" ] || { echo "manque : $SCRIPT"; exit 1; }

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
if [ "$1" = "--retirer" ]; then rm -f "$PLIST"; echo "agent retiré"; exit 0; fi

mkdir -p "$HOME/Library/LaunchAgents" "$ROOT/build/relance"
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$SCRIPT</string></array>
  <key>StartCalendarInterval</key>
  <array>
    <dict><key>Hour</key><integer>0</integer><key>Minute</key><integer>41</integer></dict>
    <dict><key>Hour</key><integer>6</integer><key>Minute</key><integer>41</integer></dict>
    <dict><key>Hour</key><integer>12</integer><key>Minute</key><integer>41</integer></dict>
    <dict><key>Hour</key><integer>18</integer><key>Minute</key><integer>41</integer></dict>
  </array>
  <key>StandardOutPath</key><string>$ROOT/build/relance/launchd.log</string>
  <key>StandardErrorPath</key><string>$ROOT/build/relance/launchd.log</string>
  <key>ProcessType</key><string>Background</string>
  <key>AbandonProcessGroup</key><true/>
</dict>
</plist>
PL

launchctl bootstrap "gui/$(id -u)" "$PLIST" || { echo "chargement impossible"; exit 1; }
echo "agent installé : $LABEL (0 h 41, 6 h 41, 12 h 41, 18 h 41)"
echo "journal : $ROOT/build/relance/relance.log"
echo "pour l'arrêter : bash $0 --retirer"
