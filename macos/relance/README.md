# La relance du travail

Quatre fois par jour — 0 h 41, 6 h 41, 12 h 41, 18 h 41 —, `launchd` ouvre une séance Claude Code non interactive
qui lit `logs/reprise.md` et avance d'une sous-étape du chantier en cours, puis s'arrête. Demande de l'humain du
2026-12-06 : une relance qui survive à tout, et qui ne perde aucune idée.

## Pourquoi un agent sur le disque

Les tâches planifiées d'une session Claude vivent dans sa mémoire : rien n'est écrit, et elles meurent avec elle.
Elles ne protègent donc que d'une coupure survenue **pendant** que la session reste ouverte — une limite d'usage,
par exemple. Un LaunchAgent est un fichier que `launchd` relit à chaque ouverture de session du Mac : il survit à
la fermeture d'une session, à un plantage et à un redémarrage. C'est déjà la façon de faire du fork pour le
surveillant, l'agent du lundi et la mesure hebdomadaire.

## Installer, arrêter, suivre

```
bash macos/relance/install.sh            # pose l'agent et le charge
bash macos/relance/install.sh --retirer  # l'arrête et retire le fichier
launchctl list | grep fr.fork.gulliver.relance
```

| Fichier | Quoi |
|---|---|
| `build/relance/relance.log` | le journal : abstentions, séances, durées, **commits produits** |
| `build/relance/derniere.log` | tout ce que la dernière séance a écrit |
| `build/relance/launchd.log` | ce que `launchd` lui-même rapporte |

Pour voir ce qu'il ferait sans ouvrir de séance :

```
bash macos/relance/relance.sh --essai
```

## Trois abstentions, qui valent mieux qu'un dégât

La relance ne fait rien, et le journalise, dans trois cas :

1. **Une relance tourne déjà** — un verrou (`build/relance/verrou`, créé par `mkdir`, donc atomique). Un verrou de
   plus de six heures vient d'une séance tuée : il est repris.
2. **Une session travaille sur le dépôt** — une transcription de `~/.claude/projects/…` a été touchée dans les
   trente dernières minutes. Deux agents qui commitent le même dépôt se marcheraient dessus.
3. **Le dépôt n'est pas propre** — `git status` n'est pas vide. Commiter le travail de quelqu'un d'autre, ou
   l'écraser, serait pire que de ne rien faire.

Pour éprouver les garde-fous 1 et 3 pendant qu'une session tourne : `RELANCE_RECENT=0`, qui lève le deuxième. À
n'employer que pour des essais.

## La consigne

`macos/relance/consigne.md`, versionnée avec le code — elle se relit et se corrige. Son exigence principale répond
à la demande de l'humain : **rien ne doit rester dans la seule mémoire de la séance**. Toute idée nouvelle va dans
`docs/feuille-de-route.md`, tout état de chantier et tout problème ouvert dans `logs/reprise.md`, tout ce qui a été
fait dans `logs/journal-modifications.md`, et une décision prise seule s'écrit avec sa raison. Une séance sans
personne en face n'a aucun autre endroit où les mettre.

Elle interdit aussi explicitement ce qui appartient à l'humain : redémarrer son vrai service, installer ou valider
un modèle, pousser vers `upstream`, employer `--force`, créer un workflow GitHub Actions.

## Ce que l'agent ne fait pas

- Il ne démarre pas à l'ouverture de session (`RunAtLoad` absent) : une séance de deux heures qui s'ouvrirait
  pendant que l'humain allume son Mac le gênerait.
- Il ne défait rien après coup. La séance commite et pousse elle-même ; un `git checkout` d'après-coup effacerait
  du travail valide et ne pourrait rien contre ce qui est déjà poussé. Le garde-fou est en amont, dans la consigne :
  chaque sous-étape compile et se teste avant d'être commitée.
- Il ne coupe pas une séance avant deux heures (`timeout 120m`), et note dans le journal quand la limite est
  atteinte.

Plan de codage et décisions tranchées : [`logs/plan-relance-launchd.md`](../../logs/plan-relance-launchd.md).
