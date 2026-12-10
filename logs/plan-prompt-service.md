# Plan — le prompt assemblé par le service (morceau 9, étape 1 : le message système)

> Écrit le 2026-12-10, après la fin du morceau 8 (résumés au service, 9.2.0). Relu trois fois
> ci-dessous ; les révisions trouvées en codant s'ajoutent à la fin, comme pour les plans précédents.

## Ce que le morceau 9 contient, et pourquoi il se découpe

L'inventaire le nomme « le prompt entier assemblé par le service » et le marque « le cœur du chantier ».
Ce que la page assemble aujourd'hui, dans `web/js/context.js` :

| Fonction | Ce qu'elle fait | Portable ? |
|---|---|---|
| `systemPrompt` | le message système : projet, documents, jour, règle des données, nom de l'utilisateur, consigne de l'humain, mémoire, consignes d'agent et du web | oui, pure si on lui donne projet et réglages |
| `userContent` | le texte d'une question : jour, documents joints, extraits, texte | oui, pure |
| `sentImages`, `imagePart` | quelles images partent, et sous quelle forme | oui pour le choix, non pour les URL de données |
| `apiMessages` | la liste entière des messages envoyés au moteur | oui, pure si on lui donne la discussion et les images |
| `fitContext` (ailleurs) | l'ajustement aux budgets, qui produit les `cuts` | oui, mais il faut `apiMessages` d'abord |
| `requestMedia` | lit les images depuis le navigateur (Blob → URL de données) | **non** : les données sont là-bas |
| `measureImages` | demande au service les tokens d'une image | déjà au service |

Donc trois étapes, du plus net au plus enchevêtré, chacune livrée et vérifiée :

1. **le message système** (cette étape) ;
2. `userContent` et `apiMessages`, avec le choix des images ;
3. `fitContext`, puis la décision de l'endroit où tout cela s'appelle.

**Pourquoi le message système d'abord.** C'est la partie que le moteur relit le moins (elle ne change pas
d'une question à la suivante, c'est son but), la seule qui n'a besoin d'aucune image, et celle dont les
entrées sont déjà toutes dans la base du service : le projet, les réglages de la page, la mémoire de la
discussion. Elle se vérifie sans modèle et sans réseau.

**Ce que cette étape ne fait pas.** Aucune route, aucun changement de la page. C'est le patron des trois
morceaux qui ont réussi (titres 7.35.0, mémoire 7.36.0, résumés 9.1.10) : porter les fonctions, prouver
l'identité sur des cas réels, livrer ; brancher ensuite. Le gros du travail est la preuve d'identité, et
elle ne touche à rien.

## Les fonctions à porter, et leurs dépendances

`systemPrompt` appelle, directement ou non :

| Ce qu'il faut | Où c'est | État |
|---|---|---|
| `asData`, `asAttr` | `context.js` | **déjà porté** (`host/spotlight.cpp`, 7.31.0) |
| `dataRule` | `context.js` | constante à recopier |
| `estimateTokens` | `context.js` | à porter (3,6 caractères par token en latin, 0,75 par idéogramme, 2,2 ailleurs) |
| `wholeTokens` | `context.js` | à porter (deux lignes) |
| `knowledgeMode` | `indexing.js` | à porter (appelle les deux précédentes) |
| `dayText` | `composer.js` | à porter (le jour de la semaine en anglais) |
| `agentInstructions` | `tools.js` | constante à recopier |
| `instructions(search)`, `citationInstructions` | `web.js` | à porter (une concaténation à conditions) |

**Pas de Swift pour cette étape.** Les trois morceaux précédents passaient par `NSString` parce qu'ils
coupaient des textes à des longueurs comptées comme en JavaScript et employaient des expressions
régulières d'ICU. Ici il n'y a ni coupe ni expression régulière : de la concaténation, et un comptage de
caractères par plage. `estimateTokens` compte des **unités UTF-16** (`charCodeAt`), ce qui se reproduit en
C++ en décodant l'UTF-8 : un point de code au-delà du BMP compte **deux** unités « latines », exactement
comme la paire de substituts que la page voit. `day_text` n'a besoin que du nom anglais du jour, calculé
sur la date — pas d'`Intl`.

## L'ordre des fichiers, et ce qui se vérifie à chaque pas

### Étape 1a — les fonctions, sans le message système

1. `gulliver/host/prompt.h` : l'en-tête, avec le commentaire qui dit de quelles fonctions de la page
   chacune vient, comme `summary.h` le fait.
2. `gulliver/host/prompt.cpp` : `estimate_tokens`, `whole_tokens`, `knowledge_mode`, `day_text`.
3. `gulliver/tests/test_prompt.cpp` : des contrôles codés en dur sur ces quatre fonctions, et le mode
   `cas.json` (le même que `test_summary` et `test_titles` : un fichier de cas en entrée, un JSON de
   résultats en sortie), pour la comparaison avec la page.
4. `gulliver/CMakeLists.txt` : `host/prompt.cpp` dans les sources du service, cible `test_prompt`.
   **Vérifiable** : `cmake --build` sans erreur, `test_prompt` affiche « all checks passed ».

### Étape 1b — le message système

5. `prompt.cpp` : les trois blocs de consignes (`data_rule`, `agent_instructions`, `web_instructions`,
   `citation_instructions`), recopiés **mot pour mot** de la page ; un écart d'un espace change le prompt.
6. `prompt.cpp` : `system_prompt`, dans l'ordre des parties de la page, assemblées par `"\n\n"`.
   **Vérifiable** : `test_prompt` passe, avec des cas codés en dur qui couvrent les branches (sans projet,
   projet aux documents entiers, projet en recherche, projet d'un seul document, images du projet, nom de
   l'utilisateur, consigne de l'humain, mémoire, agent, web avec et sans recherche, outils arrêtés).

### Étape 1c — la preuve d'identité sur des cas réels

7. Un harnais dans le dossier de travail de la session, hors du dépôt : les fonctions de la page
   **extraites** de leurs fichiers par `sed` dans un module autonome (jamais retranscrites à la main), avec
   un `state` et un `projectById` que le harnais règle pour chaque cas — ainsi c'est bien le code de la page
   qui tourne. Les cas viennent des **vrais projets et discussions** de la base de l'humain, et de cas
   tordus faits exprès (un projet sans nom, un document vide, un texte à emoji, un idéogramme, une mémoire
   longue, un `day` mal formé).
   **Vérifiable** : zéro écart, ou tout écart expliqué et consigné comme l'a été celui des résumés.
   **Ne jamais afficher** le contenu des discussions : seuls des compteurs.

### Étape 1d — la livraison

8. Étape `prompt` dans `gulliver/tools/test_macos.sh`, avant celle de `summary`.
9. Version `patch` (rien de visible ne change, aucune route), notes de version, inventaire du JavaScript,
   journal, reprise. Pas de ligne au tableau des différences : rien ne distingue encore le fork de
   l'original tant que la page n'appelle pas ces fonctions ; la ligne viendra avec le branchement.
   **Vérifiable** : test complet 0 échec, `bump_version patch` accepté (il exige la section du changelog).

## Ce qui pourrait casser ailleurs

- **`host/prompt.cpp` dans les sources du service** mais sans appelant : un compilateur peut avertir d'une
  fonction non utilisée. Les fonctions sont externes (non `static`), donc non. À surveiller tout de même au
  build.
- **`estimate_tokens` existe peut-être déjà ailleurs sous un autre nom** : la route `/gulliver/v1/count`
  compte des tokens, mais par le **tokenizer du modèle**, ce qui est une autre grandeur. Ne pas les
  confondre : l'estimation de la page est un budget, pas un compte.
- **Le nom `prompt`** : `host/` contient déjà `spotlight.cpp` pour les balises et `summary.cpp` pour les
  résumés. `prompt.cpp` est libre (vérifié).
- **La règle des données (`dataRule`)** porte la recommandation R34 du guide ANSSI : la recopier faux
  affaiblirait une protection. Le test doit comparer la constante au texte de la page, caractère pour
  caractère, et non à une transcription.

---

## Première relecture

**Retiré** — rien pour l'instant : le plan ne contient pas d'étape inutile.

**Ajouté** — trois choses manquaient.
1. **Le critère d'arrêt de l'étape 1c.** « Zéro écart » ne dit pas sur combien de cas. Les morceaux
   précédents donnaient un nombre (3 890, 4 541, 1 824) parce qu'il rend la preuve lisible. Objectif
   annoncé d'avance : **au moins 500 cas**, dont **tous les projets** de la base de l'humain et **toutes
   ses discussions** qui ont un projet ou une mémoire, et les deux valeurs de `knowledgeSearch`.
2. **Un contrôle que les constantes ne divergent pas plus tard.** Recopier `dataRule` et
   `agentInstructions` dans du C++ crée deux sources pour un même texte : le jour où la page change sa
   consigne, le service garde l'ancienne, sans que rien ne le dise. Un test doit **lire les fichiers de la
   page** et comparer. `test_openapi` fait déjà ce genre de contrôle (il lit `server.cpp`), et le test de
   la passerelle aussi. À ajouter à `test_prompt` : les constantes extraites de `web/js/` doivent être
   égales à celles du C++.
3. **La casse des plages d'`estimateTokens`.** La page classe `0xd800`–`0xdfff` en « latin », ce qui veut
   dire qu'un emoji compte 2. Mais elle classe aussi `0x3400`–`0x9fff` en « large » : le début des
   idéogrammes est `0x3400`, non `0x4e00`, et l'intervalle `0x3040`–`0x30ff` couvre les deux kana. Le plan
   doit le dire, parce que recopier ces bornes de mémoire est la faute la plus facile ici.

**Changé** — l'ordre de 1a et 1b. `knowledge_mode` n'a d'intérêt que pour `system_prompt` ; mais il faut
`estimate_tokens` et `whole_tokens` d'abord, et ceux-là se testent seuls. L'ordre reste, mais 1a se limite
à `estimate_tokens`, `whole_tokens` et `day_text` ; `knowledge_mode` passe en 1b, avec son seul appelant.

---

## Deuxième relecture

**Retiré** — la phrase « Pas de ligne au tableau des différences » était trop sûre d'elle. Le tableau dit
ce que le fork fait autrement, et porter ces fonctions au service **est** un écart avec l'original, même
sans branchement : les morceaux 7 et 8 ont eu leur ligne dès leur portage. Reformulé : une ligne est
ajoutée, qui dit que le branchement viendra.

**Ajouté** — deux risques que le plan ne nommait pas.
1. **`projectById` peut rendre `null`.** Une discussion dont le projet a été supprimé garde son
   `projectId` ; la page écrit alors le message système **sans** partie de projet. Le C++ doit accepter un
   projet `null` (un objet JSON vide ou nul) et se comporter pareil. Un cas tordu de 1c doit le couvrir.
2. **`c.day || today()`.** Le jour par défaut est **celui de la machine qui assemble**. Si le service
   assemble, c'est le jour du Mac ; si la page assemblait, c'était celui du navigateur. Les deux sont le
   même Mac aujourd'hui, mais pas quand la page tourne sur un téléphone dans un autre fuseau. Décision :
   **le jour reste une entrée**, jamais calculé par le service dans cette fonction ; la page l'envoie. Le
   plan le note comme une règle, non comme un détail.

**Changé** — le critère de 1c. « Toutes ses discussions qui ont un projet ou une mémoire » laisse de côté
les discussions ordinaires, qui sont le cas le plus fréquent et dont le message système est le plus court
(donc celui où un `\n\n` en trop se verrait le moins). Le critère devient : **toutes les discussions**, et
pour chacune les combinaisons d'outils (sans outils, agent, web, web avec recherche, outils arrêtés), ce
qui multiplie les cas par cinq et couvre les branches de fin de fonction.

---

## Troisième relecture

**Retiré** — l'idée que `test_prompt` doive lire les fichiers de la page pour comparer **toutes** les
constantes. `web_instructions` n'est pas une constante mais une fonction à conditions : la comparer ligne
à ligne depuis le JavaScript demanderait d'interpréter du JavaScript dans un test C++. Restreint à ce qui
est vraiment constant et vraiment sensible : `dataRule`, `agentInstructions`, `citationInstructions`. Les
morceaux de `instructions(search)` sont couverts par la comparaison de 1c, qui exécute le vrai code de la
page.

**Ajouté** — l'ordre des deux premières parties du message système. La page écrit le projet **avant** le
jour, et la mémoire **après** la consigne de l'humain ; cet ordre est voulu (le commentaire de la page le
dit : « ce qui reste identique d'une question à la suivante, pour que le moteur le lise une fois »). Le
plan doit l'écrire, parce qu'un ordre différent ne casse aucun test d'identité **si** les cas ne portent
pas les deux à la fois — et le risque est réel. Un cas codé en dur doit porter **toutes** les parties
ensemble, pour fixer l'ordre.

**Changé** — la place du contrôle des constantes. Le mettre dans `test_prompt` oblige ce test à connaître
le chemin des fichiers de la page, ce qu'aucun autre test de `tests/` ne fait (ils tournent depuis le
dossier de build). `test_openapi` le fait, mais il reçoit son chemin en argument. Décision : `test_prompt`
prend le dossier de la page en **argument facultatif** ; sans lui, il saute ce contrôle et le dit, comme
les étapes du test complet sautent celles dont le modèle manque. Le test complet le lui passe.

---

## Révision après l'étape 1 (2026-12-10)

**Ajouté** — trois comportements de JavaScript que le plan n'avait pas vus, tous trouvés par la
comparaison et non par la relecture. C'est l'argument pour comparer sur des milliers de cas plutôt que
sur quelques-uns choisis.

1. **`Date.UTC` range une année de 0 à 99 dans le vingtième siècle.** `Date.UTC(1, 0, 1)` n'est pas le
   1er janvier de l'an 1, mais celui de **1901**. La page écrit donc « 0001-01-01 (Tuesday) », et le
   service doit en faire autant. Un seul cas de la grille le portait, et il a suffi.
2. **`Date.UTC` reporte un mois ou un jour hors de ses bornes** : le mois 00 est le décembre de l'année
   d'avant, le jour 00 le dernier du mois d'avant. Le plan le soupçonnait ; les cas l'ont confirmé.
3. **Le jour par défaut est celui de la machine** : la page écrit `dayText(c.day || today())`. La deuxième
   relecture avait posé la bonne règle — le service ne lit pas l'horloge — mais n'en avait pas tiré la
   conséquence : il faut alors un paramètre `today`, sinon une discussion sans jour donne
   « Current date: . ». 239 cas de la grille le montraient.

**Changé** — la façon de comparer les consignes. La première relecture demandait de « lire les fichiers de
la page et comparer » ; écrit naïvement, cela cherchait des morceaux de 60 caractères, qui ne tombent pas
où le JavaScript coupe ses littéraux : les trois contrôles échouaient sur du texte pourtant juste. La
bonne façon est de **joindre les littéraux voisins** du JavaScript (`'…' + '…'` devient un seul texte),
puis de chercher le texte entier d'un coup. Le test de la passerelle fait le même travail dans l'autre
sens sur les littéraux du C++ ; il fallait y penser plus tôt.

**Retiré** — l'objectif « au moins 500 cas » de la première relecture, remplacé par ce que la grille donne
d'elle-même : **4 708 cas**. Le nombre n'était pas le bon critère ; la couverture des branches l'est, et
c'est elle que la grille a cherchée (douze formes de projet, 31 jours dont les formes fausses, sept jeux de
capacités, huit jeux d'outils, sept jeux de réglages).
