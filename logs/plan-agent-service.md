# Plan — un agent launchd qui relance le service Gulliver

> Écrit le 2026-12-10, après le 502 du jour. Relu trois fois ci-dessous.
> Demande de l'humain : « oui, écris-en un », après le constat qu'aucun agent ne relance le service et
> qu'un arrêt redonne un 502 jusqu'à un relancement à la main.

## Ce que l'agent doit faire, et surtout ne pas faire

Le 502 du jour venait d'un arrêt **voulu** : l'humain avait demandé l'arrêt du service le 2026-12-08 à
3 h 23. Un agent qui relance tout, toujours, lui aurait enlevé la possibilité d'arrêter son service — le
contraire d'un service rendu. La conception tient donc entièrement à cette distinction :

| Ce qui arrive | Ce que l'agent doit faire |
|---|---|
| L'humain arrête le service (`kill -TERM`, `launchctl bootout`) | **rien** : l'arrêt est respecté |
| Le service plante, ou est tué (`kill -KILL`, manque de mémoire) | **le relancer** |
| Le service manque son démarrage (port pris, disque absent) | **réessayer**, sans s'acharner |
| Le Mac redémarre, la session s'ouvre | **le lancer** |
| L'humain clique « Appliquer et redémarrer » dans la page | **rien** : le service se relance lui-même |

Les faits du code qui rendent cela possible, vérifiés avant d'écrire une ligne :

- `host/main.cpp` : `SIGINT`, `SIGTERM` et `SIGHUP` passent par `request_stop()` et le programme sort avec
  le **code 0** ; un démarrage manqué trois fois de suite sort avec le **code 1** ; un tué par signal est
  vu par launchd comme une sortie anormale.
- `POST /gulliver/v1/restart` ne fait pas sortir le processus : `run_console` réexécute le programme par
  `execv` sur lui-même. launchd ne voit rien, et n'a rien à faire.

D'où le réglage : **`KeepAlive` avec `SuccessfulExit: false`**, qui dit à launchd « relance-le s'il est
sorti mal, laisse-le tranquille s'il est sorti bien ». Avec `ThrottleInterval 60`, un démarrage qui échoue
est retenté une fois par minute, non en boucle serrée.

## Les fichiers, dans l'ordre

1. **`macos/service/install.sh`** (neuf), sur le modèle de `macos/surveillance/install.sh` : label
   `fr.fork.gulliver.service`, programme `build/macos-gulliver/bin/gulliver-service --console`,
   `GULLIVER_HOME` par `EnvironmentVariables`, `RunAtLoad`, `KeepAlive {SuccessfulExit: false}`,
   `ThrottleInterval 60`, journaux ajoutés à `build/gulliver-home/logs/console.log`, et `--retirer`.
   **Vérifiable** : `bash -n` passe, et `plutil -lint` valide le plist écrit.
2. **`macos/service/README.md`** (neuf, en français) : installer, retirer, voir l'état, arrêter pour de
   bon, et le tableau ci-dessus.
3. **`docs/memo-portage-macos-arm64.md`** : la commande de lancement à la main gagne l'agent à côté.
4. **`CLAUDE.md`**, puce « Service d'Gulliver » : l'agent existe, et comment on arrête.
5. **`logs/journal-modifications.md`**, **`logs/reprise.md`**.

## Ce qui s'éprouve, et comment

L'essai porte sur le **comportement de launchd**, non sur le service : si le réglage est faux, soit l'agent
ne relance jamais rien, soit il empêche tout arrêt. Les deux fautes sont invisibles à la lecture du plist.

- **Un agent d'essai**, label `fr.fork.gulliver.service-essai`, sur une copie des données et un autre port,
  pour ne pas toucher au service dont l'humain se sert :
  - tué par `kill -KILL` → **un nouveau PID écoute dans la minute** ;
  - arrêté par `kill -TERM` → **rien ne revient après 90 secondes** ;
  - puis `launchctl kickstart` le remet, et l'agent d'essai est retiré.
- Ensuite seulement, l'agent réel, et la vérification que le service répond 200 sur son port réseau.

## Ce qui pourrait casser ailleurs

- **Le service tourne déjà** quand on installe : launchd ne sait pas adopter un processus existant, et le
  port serait pris. `install.sh` **refuse** alors, et dit quoi faire, plutôt que de couper une réponse en
  cours (règle connue : ne jamais couper une réponse de l'humain).
- **`build/` est ignoré par git** : si l'humain l'efface, le programme n'existe plus et l'agent échouerait
  une fois par minute. `install.sh` vérifie la présence du programme, et le README le dit.
- **Mes tests** (`test_macos_copie.sh`, `page_test.sh`) lancent des services d'essai sur d'autres ports et
  d'autres dossiers : aucune interaction avec l'agent.
- **Un arrêt voulu ne survit pas au redémarrage du Mac** : `RunAtLoad` relancera le service à l'ouverture
  de session suivante. Pour un arrêt durable, il faut retirer l'agent. À dire clairement.

---

## Première relecture

**Ajouté** — ce que l'agent change pour la mémoire du Mac : à l'ouverture de session, le service charge ses
modèles (ici `qwen3-vl-30b-a3b-thinking`, `granite-4.2-8b` et l'embedding, plusieurs gigaoctets). Ce n'était
pas le cas avant, où rien ne démarrait tout seul. À signaler à l'humain, et à écrire dans le README : c'est
le genre d'effet qu'on découvre un mois plus tard sans comprendre d'où il vient.

**Ajouté** — `launchctl kickstart -k gui/<uid>/fr.fork.gulliver.service` comme façon officielle de
redémarrer le service, à documenter : elle passe outre `ThrottleInterval`.

**Changé** — `ProcessType`. Le surveillant est en `Background`, qui plafonne la priorité processeur et les
entrées-sorties : ce serait un mauvais choix pour un service qui fait tourner un moteur de langage. Ce sera
`Standard`.

---

## Deuxième relecture

**Retiré** — la ligne dans `docs/manuel-gulliver.md`. Le manuel est écrit pour l'usage de Gulliver, non pour
son installation sur ce Mac ; l'agent appartient au mémo du portage et au README du dossier. À vérifier
avant de ne rien y écrire, plutôt que d'y écrire pour rien.

**Ajouté** — le **sommaire du carnet** (`macos/site-docs/sommaire.json`) ne liste que `metal-sonde` et
`site-docs` parmi les dossiers de `macos/` : les README des trois agents existants n'y sont pas. Celui-ci
n'y va donc pas non plus, par cohérence.

**Ajouté** — la **version de Gulliver ne bouge pas** : un plist et un script d'installation ne sont ni le
service, ni la page, ni le moteur, comme les commits qui ne touchent que la documentation. Le dire dans le
journal, pour qu'on ne cherche pas la section manquante des notes de version.

---

## Troisième relecture

**Changé** — l'essai de l'arrêt voulu. Vérifier « rien ne revient après 90 secondes » **avant** l'essai de
la relance serait plus sûr : si `SuccessfulExit: false` était mal compris et que launchd relançait tout,
l'essai du `KILL` réussirait quand même et ne dirait rien. L'ordre devient : **d'abord `TERM`** (le cas qui
peut faire du tort à l'humain s'il est faux), **ensuite `KILL`**.

**Ajouté** — un troisième essai, qui manquait : **le démarrage manqué**. Lancer l'agent d'essai avec son
port déjà pris, et vérifier que launchd ne tourne pas en boucle serrée (au plus une tentative par minute
dans le journal). C'est le cas qui, mal réglé, remplirait un disque de journaux et chaufferait le Mac — ce
que le surveillant finirait par signaler, un dimanche.

**Ajouté** — rendre le service à l'état où l'humain l'attend **à la fin**, et le dire : il tourne, il
répond, et le tunnel le joint. Un plan qui finit sur un essai réussi mais un service arrêté serait un plan
qui a oublié à quoi il servait.
