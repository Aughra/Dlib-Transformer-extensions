# Plan de codage — la relance qui survit à tout (`macos/relance/`)

Demande de l'humain du 2026-12-06 : une relance du travail qui ne dépende pas d'une session ouverte, « comme ceux
qui font déjà tourner l'agent du lundi, la mesure hebdomadaire et le surveillant », **et qui ne perde aucune idée**.
Plan relu trois fois ; ce que chaque relecture a changé est dit à la fin. Non envoyé en relecture, comme le veut la
règle « avancer sans s'arrêter ».

## Pourquoi un LaunchAgent, et pas l'outil de tâches de la session

Les tâches planifiées d'une session Claude vivent **dans sa mémoire** : elles ne sont écrites nulle part et meurent
avec elle. Elles ne protègent donc que d'une interruption pendant que la session reste ouverte (une limite d'usage,
par exemple), jamais d'une fermeture, d'un plantage ou d'un redémarrage du Mac. Un LaunchAgent est un fichier sur le
disque que `launchd` relit à chaque ouverture de session du Mac : il survit à tout, et c'est déjà la convention du
fork (`fr.fork.gulliver.surveillance`, `…bench-hebdo`, `…modeles-semaine`).

## Les pièces

| Fichier | Rôle |
|---|---|
| `macos/relance/relance.sh` | Le script : verrous, garde-fous, lancement, journal. |
| `macos/relance/consigne.md` | La consigne envoyée à la session, **versionnée** (elle se relit et se corrige). |
| `macos/relance/fr.fork.gulliver.relance.plist` | Le LaunchAgent, quatre fois par jour. |
| `macos/relance/install.sh` | Pose et charge l'agent, comme `macos/surveillance/install.sh`. |
| `macos/relance/README.md` | Mode d'emploi, et comment l'arrêter. |

## Le déroulé de `relance.sh`

1. **Un environnement complet.** `launchd` démarre avec presque rien : le script pose son `PATH`
   (`/opt/homebrew/bin` d'abord, pour `claude`, `cmake`, `ninja`, `gh`) et se place dans le dépôt.
2. **Un verrou, pour ne jamais tourner en double.** `mkdir build/relance/verrou`, qui est atomique : si le dossier
   existe déjà, une relance tourne encore et celle-ci s'arrête. Un verrou de plus de six heures est tenu pour
   périmé (séance tuée) et reprise. Libéré par un `trap`, même en cas d'échec.
3. **Ne pas marcher sur les pieds d'une session vivante.** Si une transcription de ce dépôt
   (`~/.claude/projects/-Users-…-Dlib-Transformer-extensions/*.jsonl`) a été modifiée dans les trente dernières
   minutes, quelqu'un travaille : on s'abstient et on le journalise. Deux agents qui commitent le même dépôt se
   marcheraient dessus.
4. **Un dépôt propre, ou rien.** Si `git status --short` n'est pas vide, on s'abstient. Lancer un agent sur un
   chantier en cours risquerait de commiter le travail de quelqu'un d'autre, ou de l'écraser : ne rien faire est
   toujours préférable.
5. **La séance.** `timeout 120m claude -p --permission-mode bypassPermissions --allow-dangerously-skip-permissions
   --output-format text < consigne.md`, la sortie dans `build/relance/derniere.log`.
6. **Le compte rendu.** Le journal reçoit l'heure, la durée, le code de sortie et **les commits produits**
   (`git log --oneline <avant>..HEAD`) : on peut toujours savoir ce qu'une séance de nuit a fait.
7. **Pas de défaire automatique.** Contrairement au script des affiches de l'autre projet, on ne remet rien en
   l'état après coup : ici la séance commite et pousse elle-même, et défaire à l'aveugle serait plus dangereux que
   le mal. Le garde-fou est en amont : la consigne exige que chaque sous-étape compile et se teste avant d'être
   commitée, et le journal garde la trace de tout.

## Ce que la consigne exige (et c'est la réponse à « je ne veux pas perdre d'idée »)

- Lire `logs/reprise.md` en premier, puis continuer le chantier en cours selon `docs/feuille-de-route.md`.
- **Toute idée, piste, question ou réserve soulevée pendant la séance s'écrit sur le disque avant de rendre la
  main** — dans `docs/feuille-de-route.md` si c'est une piste de travail, dans `logs/reprise.md` si c'est l'état du
  chantier ou un problème ouvert, dans le journal pour ce qui a été fait. Rien ne doit rester seulement dans la
  session : une séance non interactive n'a personne à qui parler, donc ce qu'elle ne note pas est perdu pour de bon.
- S'arrêter proprement quand une sous-étape est finie, plutôt que d'entamer la suivante à la hâte.
- Ne jamais redémarrer le vrai service de l'humain, ne jamais installer ni valider un modèle, ne pas pousser vers
  `upstream`, jamais de `--force`.

## Décisions tranchées seul

| Question | Décision | Raison |
|---|---|---|
| Rythme | quatre fois par jour, à 0 h 41, 6 h 41, 12 h 41, 18 h 41 | six heures, comme demandé ; une minute qui n'est ni 0 ni 30 |
| Restriction d'heure | aucune | sa décision du 2026-11-24 : « enlève toutes les limites d'heure pour tout » |
| Durée maximale | 120 minutes | de quoi faire une sous-étape, pas de quoi partir en vrille |
| Dépôt sale | s'abstenir | ne rien faire vaut mieux que commiter le travail d'un autre |
| Session vivante | s'abstenir | deux agents sur un dépôt se marchent dessus |
| Au démarrage du Mac | **non** (`RunAtLoad` à faux) | une séance de deux heures qui s'ouvre pendant qu'il allume son Mac le gênerait |

## Critères vérifiables

1. `bash macos/relance/relance.sh --essai` affiche ce qu'il ferait et ne lance aucune séance.
2. Lancé deux fois de suite, le second s'arrête sur le verrou et le journalise.
3. Lancé pendant que cette session travaille, il s'abstient (transcription récente) et le journalise.
4. Lancé sur un dépôt sali exprès (un fichier modifié), il s'abstient et le journalise.
5. `launchctl list | grep fr.fork.gulliver.relance` montre l'agent chargé après `install.sh`.
6. Une séance réelle laisse dans `build/relance/relance.log` l'heure, la durée, le code de sortie et les commits.

---

## Les trois relectures

**Première relecture — ce qu'elle a supprimé.** Le plan prévoyait d'abord un `annuler()` qui défaisait les
modifications en cas d'échec, copié du script des affiches. Supprimé : là-bas la séance ne touche qu'un fichier JSON
et ne commite pas, ici elle commite et pousse — un `git checkout -- .` après coup effacerait du travail valide, et
ne pourrait rien contre ce qui est déjà poussé. Le garde-fou remonte en amont, dans la consigne. Supprimé aussi
`RunAtLoad`, qui aurait ouvert une séance de deux heures au moment où l'humain allume son Mac.

**Deuxième relecture — ce qu'elle a ajouté.** Deux abstentions. D'abord la détection d'une session vivante par la
date des transcriptions : sans elle, une relance de 12 h 41 se mettrait à commiter pendant que je travaille, et nos
deux `git` se marcheraient dessus. Ensuite le refus de tourner sur un dépôt sale. Ajouté aussi le point qui répond
vraiment à sa demande : la consigne **oblige à écrire toute idée sur le disque avant de rendre la main**, puisqu'une
séance sans personne en face n'a aucun autre endroit où la mettre.

**Troisième relecture — ce qu'elle a changé.** Le compte rendu. Le journal ne devait garder que l'heure et le code
de sortie ; il garde maintenant **les commits produits**, parce qu'un code de sortie à zéro ne dit pas ce qui a été
fait, et qu'une séance de nuit dont on ne peut pas lire le travail au matin ne vaut rien. Changé aussi le verrou :
un simple fichier devenait un piège après un `kill` (il restait et bloquait tout), d'où le dossier atomique avec
péremption à six heures.
