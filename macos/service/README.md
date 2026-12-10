# L'agent qui lance le service Gulliver

Dossier propre au fork pour macOS. Il installe un **agent launchd** qui lance le service Gulliver à
l'ouverture de session et le relance quand il s'arrête **mal**, sans jamais annuler un arrêt voulu.

Avant lui, rien ne relançait le service : un arrêt — voulu ou non — laissait le site
`gulliver.tortuetech.com` répondre **502 Bad Gateway** jusqu'à un relancement à la main, parce que le
tunnel Cloudflare arrive bien jusqu'au Mac mais ne trouve plus personne sur le port de l'accès réseau.

## Ce que l'agent fait, et ce qu'il ne fait pas

| Ce qui arrive | Ce que l'agent fait |
|---|---|
| Vous arrêtez le service (`kill -TERM`, `launchctl bootout`) | **rien** : votre arrêt est respecté |
| Le service plante, ou est tué (`kill -KILL`, manque de mémoire) | **il le relance**, dans la minute |
| Le service manque son démarrage (port pris, disque absent) | **il réessaie**, une fois par minute |
| Le Mac redémarre et la session s'ouvre | **il le lance** |
| Vous cliquez « Appliquer et redémarrer » dans la page | **rien** : le service se relance lui-même |

La distinction tient à une seule ligne du plist, `KeepAlive` / `SuccessfulExit` à `false` : launchd relance
un programme sorti **mal**, et laisse tranquille un programme sorti **bien**. Or le service sort avec le
code 0 quand il reçoit `SIGTERM`, `SIGINT` ou `SIGHUP` (`host/main.cpp`), et avec le code 1 quand il n'a pas
réussi à démarrer après trois essais. Un redémarrage demandé depuis la page ne passe pas par launchd du
tout : le service se réexécute lui-même par `execv`.

## Les commandes

```bash
bash macos/service/install.sh            # installe l'agent et lance le service
bash macos/service/install.sh --retirer  # retire l'agent et arrête le service
```

Une fois installé :

```bash
launchctl list | grep fr.fork.gulliver.service                 # l'agent est-il chargé ?
launchctl print "gui/$(id -u)/fr.fork.gulliver.service"        # son état en détail
launchctl kickstart -k "gui/$(id -u)/fr.fork.gulliver.service" # le redémarrer tout de suite
lsof -nP -iTCP:8444 -sTCP:LISTEN                               # qui écoute sur le port du tunnel
tail -f build/gulliver-home/logs/console.log                   # ce que le service écrit
```

## Arrêter le service

- **Pour un moment** : `kill -TERM <pid>`, ou le bouton d'arrêt de la page. L'agent ne le relancera pas.
- **Pour de bon** : `bash macos/service/install.sh --retirer`. Un simple `kill -TERM` ne suffit pas pour
  un arrêt durable, parce que `RunAtLoad` relancera le service à la **prochaine ouverture de session**.

## Trois choses à savoir

- **Le service démarre tout seul à l'ouverture de session**, et charge alors ses modèles : plusieurs
  gigaoctets de mémoire pris sans qu'on ait rien demandé. C'est voulu — c'est le but de l'agent — mais
  c'est nouveau, et cela peut surprendre un jour où l'on voulait la machine libre. Dans ce cas, retirer
  l'agent.
- **Le programme est dans `build/`**, que git ignore. Si l'on efface `build/macos-gulliver/`, l'agent
  échouera une fois par minute jusqu'à une nouvelle construction ; le journal le dira (« the port … is in
  use or cannot be opened », ou le programme absent). `install.sh` refuse d'installer un agent qui désigne
  un programme qui n'existe pas.
- **On n'installe pas l'agent pendant que le service tourne** : launchd ne sait pas reprendre un processus
  existant, et le port resterait pris. `install.sh` le vérifie et refuse, plutôt que d'arrêter un service
  en train d'écrire une réponse.

## Ce qui a été éprouvé

Sur un agent d'essai (`fr.fork.gulliver.service-essai`), avec son propre dossier de données et son propre
port, pour ne pas toucher au service en service :

| Essai | Attendu | Constaté |
|---|---|---|
| `kill -TERM` | rien ne revient | rien après 95 s |
| `kill -KILL` | relancé sous un autre numéro | relancé en moins de 75 s |
| port déjà pris | une tentative par minute, pas plus | relance 60 s après le démarrage précédent, trois essais internes du service dedans |
