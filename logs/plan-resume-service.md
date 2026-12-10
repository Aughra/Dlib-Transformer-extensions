# Plan — le résumé des longues discussions calculé par le service

> Morceau 8 du chantier « Vider le JavaScript du navigateur » ([docs/inventaire-javascript.md](../docs/inventaire-javascript.md)),
> demande de l'humain du 2026-11-27. Les titres (7.35.0) et la mémoire (7.36.0) sont passés au service ;
> **restent les résumés**. Écrit le 2026-12-10, avant toute ligne de code, selon la règle de CLAUDE.md du
> 2026-12-06. Relu trois fois ; ce que chaque relecture a changé est dit à la fin.

## Ce que la page fait aujourd'hui, et ce qui se déplace

Quand une discussion devient trop longue pour le contexte du modèle, ses échanges les plus anciens sont
remplacés par un **résumé**, que le modèle de fond réécrit à chaque fois. Tout cela se passe aujourd'hui dans
le navigateur (`web/js/context.js`, `web/js/background.js`).

Deux choses très différentes s'y mêlent, et une seule se déplace maintenant :

| Ce que c'est | Où c'est | Ce qu'on en fait |
|---|---|---|
| **Décider quand compresser** : compter les tokens de la discussion avec son message système et ses outils, voir si elle dépasse sa part, choisir jusqu'où couper (`compactInBackground`, `nextStart`, `keptTokens`) | `background.js` | **Reste dans la page** : cela dépend de l'assemblage du prompt, qui est le **morceau 9** de l'inventaire. |
| **Écrire le résumé** : découper les échanges en parties qui tiennent dans le contexte du modèle de fond, lui faire réécrire le résumé partie par partie, nettoyer ce qu'il rend (`compact`, `summarize`, `transcriptOf`, `keepEnd`, `distinctLines`) | `context.js` | **Passe au service.** |

C'est exactement le partage qu'ont fait les titres : la page décide **quand** un titre est nécessaire, le
service **l'écrit**. On ne cherche pas à faire mieux à cette étape ; on déplace à l'identique, et on le prouve.

## Les pièces à porter, et leur état

| Pièce | Ce qu'elle fait | Déjà portée ? |
|---|---|---|
| `keepStart(text, max)` | le début d'un texte, coupé à une fin de phrase | **oui**, `keep_start` de `host/titles.h` |
| `js_trim`, `js_length` | la `trim` et la longueur de JavaScript (UTF-16) | **oui**, `host/titles.h`, `host/js_text.swift` |
| `keepEnd(text, max)` | la fin d'un texte, reprise à un début de phrase, précédée de « … » | non |
| `transcriptOf(messages)` | les échanges en texte brut : questions avec leurs images nommées et leurs documents, réponses sans leur raisonnement, résultats d'outils abrégés à 600 caractères | non |
| `distinctLines(text)` | les lignes répétées d'un modèle qui a bouclé, gardées une fois | non |
| `summaryInstructions(words)` | la consigne envoyée au modèle | non |
| `compact` / `summarize` | la boucle des parties et les appels au modèle | non |

Les deux premières lignes sont la raison pour laquelle ce morceau vient après les titres : la moitié
délicate du travail (compter comme JavaScript, couper aux phrases comme JavaScript) est **déjà faite et déjà
prouvée identique**. `host/titles.h` est le bon endroit pour `keep_end` : il tient déjà `keep_start`, et les
deux sont la même famille. `transcriptOf`, `distinctLines` et la consigne vont dans un fichier neuf,
`host/summary.{h,cpp,swift}`, sur le modèle exact de `titles` et de `memory`.

## Les étapes, dans cet ordre

### Étape 1 — les fonctions pures, et la preuve qu'elles sont identiques

1. `host/titles.h` et `host/titles.swift` : `keep_end`, jumelle de `keepEnd`, avec la même expression de fin
   de phrase (`sentenceBreak`) que `keep_start` emploie déjà.
2. `host/summary.h`, `host/summary.swift`, `host/summary.cpp` (neufs) : `transcript_of(messages)`,
   `distinct_lines(text)`, `summary_instructions(words)`. Les textes passent par `NSString`, comme dans
   `titles.swift`, et les expressions par `NSRegularExpression` : c'est la seule façon d'obtenir les mêmes
   coupes que le navigateur sur un emoji ou une lettre accentuée.
3. `gulliver/CMakeLists.txt` : `host/summary.swift` dans `gulliver_swift`, `host/summary.cpp` dans le service.
4. `gulliver/tests/test_summary.cpp` (neuf) : quelques contrôles en dur, **et** le mode « cas JSON » des deux
   tests précédents (`test_summary cas.json` écrit ses résultats, qu'un script compare à ceux de la page).
5. `gulliver/tools/page_test/` : le script qui exécute les fonctions de `context.js` sur les mêmes cas et
   compare, comme il l'a fait pour les titres et la mémoire. **Critère chiffré** : zéro écart sur au moins
   1 000 cas tirés des discussions réelles de `build/gulliver-home` (et le nombre exact est écrit au journal,
   comme « identique à la page sur 3 890 cas » l'a été pour les titres).

**Pourquoi d'abord les fonctions pures** : elles n'ont besoin d'aucun modèle, se comparent exactement, et un
écart s'y voit tout de suite. Si cette étape ne passe pas, rien de ce qui suit n'a de sens.

### Étape 2 — la route, et la boucle des parties

1. `host/summary.h` : `summary_parts(messages, from, to, room, limit, scale, previous_length)`, la boucle de
   découpage de `compact`, **sans** les appels au modèle : elle rend la liste des bornes `[i, j)` et la
   transcription coupée de chaque partie. La séparer ainsi la rend testable sans modèle, ce que `compact` ne
   permet pas aujourd'hui.
2. `host/server.cpp` : `POST /gulliver/v1/summary`, sur le modèle de `/gulliver/v1/title` :
   - entrée `{messages, from, to, previous, room, scale}` ; `messages` est le tableau de la discussion tel
     que la page le tient, borné à 4 Mo et 4 096 messages ;
   - le service calcule `most` et `limit` comme la page (`summarySeconds` = 60, `summaryShare` = 0,15, le
     débit et le contexte du modèle de fond, qu'il connaît mieux qu'elle), appelle `background_chat` partie
     par partie, nettoie par `distinct_lines` et, si la réponse a été arrêtée par sa longueur, par
     `keep_start` ;
   - sortie `{summary, parts}` (`parts` pour le journal et les mesures, non pour la page) ;
   - erreurs : celles de `background_chat` par `send_background_failure`, comme la route du titre ; un résumé
     vide est une erreur, comme dans la page (`throw new Error('empty summary')`).
3. `web/openapi.json` : la route décrite dans le même commit, et `test_openapi` au vert.
4. **L'abandon** : la page annule un résumé en cours (`AbortController`, suppression d'une discussion). La
   route doit s'arrêter quand le client part : `client_left(req)`, comme `memory/update` le fait déjà.

### Étape 3 — la page appelle le service

1. `web/js/context.js` : `compact` appelle la route et ne garde que l'application du résultat ;
   `summarize`, `summaryInstructions`, `transcriptOf`, `keepEnd`, `distinctLines` partent, sauf ce dont
   d'autres modules se servent encore (`distinctLines` est exportée : vérifier ses appelants avant de la
   retirer, et la garder si l'un d'eux reste).
2. Le banc de la page (`bash gulliver/tools/page_test/page_test.sh`) : ESLint et les scénarios dans Chrome.
3. **Contrôle de bout en bout** : une discussion assez longue pour déclencher la compression, avant et après
   le changement, avec le même modèle de fond et la même graine ; le résumé doit être **le même texte**.
   C'est le contrôle qui compte, et il n'est possible que parce que le modèle de fond écrit à température
   fixée par la route.

### Étape 4 — la documentation et la version

Version `minor` (le service gagne une route, donc une fonction) ; `common/version.h` par `bump_version`,
`web/changelog.md`, la ligne « Version décrite » du manuel, et la ligne du morceau 8 de
`docs/inventaire-javascript.md` marquée faite. `docs/securite-anssi-pa-119.md` : le texte des échanges passe
désormais par le service et non plus seulement par le navigateur — vérifier si une recommandation sur le
traitement des données de l'utilisateur change de statut. Le journal et la reprise.

## Ce qui peut casser ailleurs

| Endroit | Risque | Garde-fou |
|---|---|---|
| Les discussions déjà compressées | Leur résumé est dans `c.summary` avec `upTo` : la route doit lire `previous` et le réécrire, jamais repartir de zéro, sinon l'historique ancien est perdu. | Le test de bout en bout part d'une discussion **déjà** compressée. |
| `distinctLines` | Exportée et peut-être employée ailleurs (les descriptions d'images l'emploient, d'après son commentaire). | Chercher ses appelants avant de la retirer de la page. |
| Le bail entre onglets (`exclusive`) | Deux onglets ne doivent pas compresser la même discussion. Il reste dans la page, mais la route devient appelable par n'importe qui. | Un verrou par discussion côté service, comme `memory/update` en a un par profil (`busy`). |
| Une réponse en cours | La page applique le résumé à la discussion telle qu'elle est **après** l'écriture (`g.compaction`). | Cette logique reste dans la page ; la route ne touche à rien. |
| Le modèle de fond absent ou occupé | La page sait déjà traiter l'échec (`catch (() => {})`). | `send_background_failure`, comme la route du titre. |
| Les images et les documents | `transcriptOf` les nomme (`[Image: nom]`, `(documents: …)`). Un nom absent ou nul en JavaScript donne « undefined » ; en C++, une chaîne vide. | Les cas JSON de l'étape 1 doivent contenir des messages sans nom, avec un nom vide et avec un nom nul. |

## Ce que je n'écrirai pas

- **Pas** la décision de compresser (le comptage des tokens, le message système, les outils) : c'est le
  morceau 9, et l'y mêler ferait un changement qu'on ne saurait plus vérifier.
- **Pas** de résumé lancé par le service de lui-même (une tâche de fond qui compresserait les discussions sans
  qu'on le lui demande) : ce serait une fonction nouvelle, pas un déplacement, et elle toucherait aux données
  de l'humain sans qu'il l'ait demandé.
- **Pas** d'amélioration du résumé lui-même (meilleure consigne, meilleur découpage) tant que l'identité n'est
  pas prouvée : on déplace d'abord, on améliore ensuite, et séparément.

## Les trois relectures

**Passe 1.** *Ajouté* le tableau qui sépare « décider quand » de « écrire le résumé », parce que ma première
version embarquait `compactInBackground` — c'est-à-dire tout l'assemblage du prompt, le morceau 9 — dans un
morceau censé être le 8. *Ajouté* le relevé de ce qui est **déjà porté** (`keep_start`, `js_trim`,
`js_length`), qui change l'estimation du travail : la moitié délicate est faite et prouvée.

**Passe 2.** *Ajouté* l'étape 1 comme étape à part, avec son critère chiffré (zéro écart sur 1 000 cas réels)
et le mode « cas JSON » des tests précédents : sans elle, un écart de coupe sur un emoji ne se verrait qu'à
la fin, dans un résumé différent, sans qu'on sache d'où il vient. *Ajouté* la séparation de `summary_parts`
(la boucle) des appels au modèle, pour que le découpage soit testable sans modèle — ce que la page ne permet
pas. *Changé* la sortie de la route pour qu'elle rende aussi le nombre de parties, qui dira au journal
combien d'appels un résumé coûte.

**Passe 3.** *Ajouté* le tableau « ce qui peut casser ailleurs », qui a fait apparaître quatre points que je
n'avais pas vus : une discussion **déjà** compressée doit réécrire son résumé et non repartir de zéro (et le
test de bout en bout doit donc partir de ce cas) ; `distinctLines` est exportée et sert peut-être ailleurs ;
le bail entre onglets devient insuffisant dès que la route est appelable par n'importe qui, donc il faut un
verrou par discussion côté service ; et les noms d'images absents donnent « undefined » en JavaScript, ce qui
doit figurer dans les cas d'essai. *Ajouté* l'abandon (`client_left`) à l'étape 2 : la page annule un résumé
en cours, et une route qui ne s'arrête pas laisserait le modèle de fond travailler pour rien.
*Ajouté* la ligne du guide de l'ANSSI à l'étape 4, parce que le texte des échanges change de chemin.
*Ajouté* la section « ce que je n'écrirai pas », pour que le refus de lancer les résumés depuis le service
soit un choix écrit : il toucherait aux données de l'humain sans demande.

---

## Révision après l'étape 1 (2026-12-10)

La lecture de `background_chat`, de `memory/update` et du test de la passerelle corrige quatre points de
l'étape 2.

**Retiré** — « le service calcule `most` et `limit` comme la page (le débit et le contexte du modèle de fond,
qu'il connaît mieux qu'elle) ». Il ne les connaît pas mieux : `backgroundRates().write` et
`backgroundContext()` de `web/js/status.js` sont tirés du statut que la page a reçu
(`loadedModel(id).generation_tokens_per_second`), avec les arrondis et les bornes de `web/js/context.js`
(`workingContext`, `writeRate`). Les retrouver côté service serait une deuxième source de vérité pour la
même grandeur. Et le précédent existe : `POST /gulliver/v1/profile/memory/update` prend `context` et
`read_rate` dans son corps, parce que la page les tient. La route du résumé prend donc `context` et
`write_rate` de la même façon, et calcule `most`, `limit` et le rabat de `room` avec eux, exactement comme
`compact`.

**Ajouté** — `background_chat` jette la raison d'arrêt. Elle est pourtant dans l'événement final
(`engine.cpp:3267`, `done["finish_reason"]`), et la page s'en sert :
`finish === 'length' ? keepStart(text, text.length - 1) : text`. Sans elle, un résumé arrêté par sa
longueur garderait sa dernière phrase coupée au milieu — une différence visible, sur les discussions les
plus longues justement. `background_chat` gagne donc un paramètre de sortie facultatif
(`std::string* finish = nullptr`), rempli depuis `done["finish_reason"]` ; les deux appels existants
(titre, mémoire) ne le passent pas et ne changent pas.

**Ajouté** — le classement de la route dans `cloudflare/lib/routes.js`. `cloudflare/test/routes.test.mjs`
(« chaque route de l'interface du service est classée ») parcourt `web/openapi.json` et échoue sur toute
route qui n'est ni permise ni dans sa liste de refus. Le résumé rejoint le groupe « calcul », avec le titre
et `markdown` : la discussion en ligne compacte ses longues discussions comme celle du Mac, et la route ne
lit ni n'écrit aucune donnée du service. `node --test cloudflare/test/` dans la même sous-étape.

**Changé** — le verrou. Il ne peut pas porter sur le profil : la route n'en demande pas, comme celle du
titre, parce qu'elle ne lit rien de la base — tout ce qu'elle résume est dans son corps. Il porte donc sur
`conversation`, une chaîne facultative du corps : deux onglets ouverts sur la même discussion ne lancent pas
deux résumés concurrents. Sans `conversation`, pas de verrou ; c'est une protection contre l'accident, pas
contre un client hostile, et c'est bien son rôle (le moteur a déjà `engine_busy`, et la page a `exclusive`).

**Trouvé en relecture, après l'étape 3** — un défaut que le plan n'avait pas vu, et qui n'aurait pas échoué
aux essais. `json::operator[]` **ajoute** une clé absente : une référence prise sur un champ du corps peut
donc être invalidée par la lecture d'un champ suivant qui manque. La route de `markdown` porte déjà cet
avertissement dans un commentaire. Le premier jet prenait `const json& messages = body["messages"]` puis
lisait `from`, `to`, `room`… : un corps sans `from` suffisait à rendre la référence pendante. Toutes les
valeurs scalaires sont désormais lues d'abord, la référence prise après, et le commentaire renvoie à la
route de `markdown`. Les essais ne l'auraient pas vu : ils envoyaient toujours tous les champs.
