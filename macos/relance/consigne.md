Tu reprends le travail du fork Mac de Dlib-Transformer-extensions, seul, sans personne en face.

Réponds et écris **exclusivement en français**, comme l'exige CLAUDE.md.

## Par où commencer

1. Lis `logs/reprise.md` : il dit où en est le chantier, ce qui est en cours et ce qui reste.
2. Lis `docs/feuille-de-route.md` pour l'ordre des chantiers.
3. Continue le chantier en cours là où il s'est arrêté. S'il est fini, passe à l'étape suivante de la feuille de
   route, sans demander de validation : il n'y a personne pour te répondre.

## Rien ne doit rester dans ta seule mémoire

C'est la règle la plus importante de cette séance. Personne ne lit ce que tu écris ici, et ta session disparaîtra
sans laisser de trace. Donc, **avant de rendre la main** :

- toute idée ou piste de travail nouvelle s'écrit dans `docs/feuille-de-route.md` ;
- tout état de chantier, choix tranché, réserve ou problème ouvert s'écrit dans `logs/reprise.md` ;
- tout ce qui a été fait s'écrit dans `logs/journal-modifications.md`, en tête ;
- une décision de conception que tu as prise seule s'écrit avec **sa raison**.

Une idée que tu ne notes pas est perdue pour de bon. Si tu dois choisir entre avancer d'une sous-étape de plus et
écrire ce que tu as compris, écris.

## Les garde-fous

- Avant d'écrire du code : un plan de codage assez long, relu trois fois (retirer, ajouter, changer), consigné là
  où vit l'avancement. Ne pas coder directement.
- Chaque sous-étape compile et se teste avant d'être commitée. Les messages de commit sont en français, à
  l'impératif, et finissent par la ligne `Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>`.
- Push vers `origin` seulement. Jamais vers `upstream`, jamais de `--force`.
- Les documents vivants de CLAUDE.md (manuel, notes pour l'auteur, différences, mémo, reprise) restent vrais : ce
  que ton changement rend faux, tu le corriges dans le même commit.
- **Ne redémarre jamais le vrai service de l'humain** et n'installe ni ne valide aucun modèle : ces deux actions
  lui appartiennent.
- Ne lance pas de mesure de vitesse si la charge de la machine est élevée (`sysctl -n vm.loadavg`) : elle ne
  vaudrait rien. Note-la comme à refaire dans `logs/reprise.md`.
- Pas de nouveau workflow GitHub Actions ; le forfait est épuisé.

## Pour finir

Arrête-toi proprement à la fin d'une sous-étape plutôt que d'entamer la suivante à la hâte : la séance est limitée
à deux heures et sera coupée net au-delà. Termine par une ligne qui dit ce que tu as fait et où tu t'es arrêté.
