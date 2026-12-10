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

---

# Étape 2 — le texte des questions et la liste des messages

> Écrit le 2026-12-10, après l'étape 1. Relu trois fois ci-dessous.

## Ce qu'il y a à porter

`userContent(m, cuts)`, `sentImages(messages)` et `apiMessages(c, system, cuts, media)` de
`web/js/context.js`. Ensemble, elles produisent **la liste exacte** envoyée au moteur : le message
système, puis chaque question avec ses images, ses documents joints, ses extraits et son texte, puis
chaque étape de réponse avec son raisonnement, ses appels d'outils et leurs résultats.

Deux entrées ne sont pas des données mais des **fonctions**, et c'est là toute la difficulté du portage :

| Entrée de la page | Ce qu'elle est | Ce qu'elle devient au service |
|---|---|---|
| `media` | `{read, url(id)}` — `url` lit l'image dans le navigateur | une liste d'images disponibles, plus un drapeau |
| `cuts` | `{texts: Map, summary, steps}` — une `Map` dont **les clés sont des objets** (une étape, un appel d'outil) | des positions, puisqu'un objet n'a pas d'identité à travers le JSON |

**`media`.** `url(id)` rend l'URL de données d'une image, ou `null` quand ce navigateur ne l'a pas.
`estimateMedia` en donne une variante où **toute** image rend `''` : une chaîne vide n'est pas `null`,
donc l'image compte, et c'est voulu (l'ajustement pèse les images par leurs tokens, sans leurs données).
Il faut donc distinguer **absent** de **vide**, ce qu'une simple table de chaînes ne fait pas :

```cpp
struct prompt_media
{
    bool read = false;        // le modèle lit les images
    bool placeholders = false; // toute image rend une URL vide (estimateMedia)
    std::map<std::string, std::string> urls;  // sinon : l'absence de clé est le null de la page
};
```

**`cuts`.** Les clés de `cuts.texts` sont de deux sortes dans la page : des chaînes (`a.id` d'une pièce
jointe, `m.id` d'une question) et des **objets** (une étape, pour son raisonnement ; un appel d'outil,
pour son résultat). Un objet ne traverse pas le JSON en gardant son identité. Trois choix :

1. prendre `tc.id` comme clé des appels : simple, mais il suppose l'unicité des identifiants ;
2. prendre les **positions** `(message, étape, appel)` : sans hypothèse, un peu verbeux ;
3. ne pas porter les coupes à cette étape, et n'accepter que `cuts` vide.

**Décision : (2).** Le choix (3) rendrait l'étape inutile — les coupes sont justement ce qui rend
`apiMessages` difficile, et l'étape 3 (`fitContext`) les remplit. Le choix (1) ajoute une hypothèse que
rien ne garantit : rien n'empêche deux appels de porter le même identifiant dans une discussion
importée. Les positions, elles, sont ce que le C++ a de plus sûr.

Pour le raisonnement d'une étape, la page ne lit que « est-ce 0 ? » (`kept(s) !== 0`), et `shortenOldest`
ne met jamais autre chose que 0 pour une étape (`whole: true` enlève le texte entier). Un **ensemble** de
positions suffit donc, et non une table de longueurs. C'est une observation sur le code de `generation.js`,
à vérifier par un cas de test qui met une longueur non nulle et montre que la page se comporte comme si
c'était 0.

```cpp
struct step_at { long message = 0, step = 0; };
struct call_at { long message = 0, step = 0, call = 0; };
struct context_cuts
{
    std::map<std::string, long> texts;   // a.id et m.id, les clés que la page a déjà en chaînes
    std::map<call_at, long> results;     // le résultat d'un appel, raccourci par son début
    std::set<step_at> no_reasoning;      // les étapes qui perdent leur raisonnement
    long summary = -1;                   // -1 : le null de la page (aucune coupe)
    long steps = 0;                      // les étapes les plus anciennes omises de la réponse en cours
};
```

Les indices de message sont ceux de `c.messages.slice(contextStart)`, comme dans `apiMessages`.

## L'ordre des fichiers, et ce qui se vérifie

1. `host/prompt.h` : les trois structures, `user_content`, `sent_images`, `api_messages`.
2. `host/prompt.cpp` : `user_content` d'abord (la plus simple, aucune image), vérifiée par des contrôles
   codés en dur ; puis `sent_images` ; puis `api_messages`.
3. `tests/test_prompt.cpp` : des contrôles codés en dur pour chacune, et trois listes de cas de plus
   (`contents`, `images`, `requests`) dans le mode `cas.json`.
4. La comparaison : les trois fonctions s'ajoutent au module extrait de la page. Les cas viennent des
   **11 discussions réelles** (qui portent 35 étapes et 13 appels d'outils, mais **ni pièce jointe ni
   image** : vérifié dans la base) et de discussions synthétiques qui portent ce qui manque.
   **Vérifiable** : zéro écart hors ceux qui sont voulus et consignés.
5. Étape du test complet déjà en place (`test_prompt` couvre tout le fichier), version `patch`, notes de
   version, inventaire, journal, reprise.

## Ce qui pourrait casser ailleurs

- **`imageParts`**, la `WeakMap` qui relie une partie d'image à son image, sert à l'ajustement de l'étape 3
  (`weigh` pèse une partie par les tokens de son image). Elle ne traverse pas le JSON. L'étape 3 devra
  retrouver l'image par sa **position** dans la sortie, ou la sortie devra porter un champ de plus. À
  trancher là-bas ; à ne pas oublier, car c'est le genre d'oubli qui ne se voit qu'une fois le branchement
  fait.
- **L'ordre des parties d'une question** : images d'abord, puis le texte ; et le résumé en tête du texte de
  la **première** question qui reste, une seule fois. Un cas de test doit porter les deux à la fois.
- **Un message dont le contenu est un tableau vide** : la page écrit `parts.length ? parts.concat(...) : content`,
  donc un message sans image rend une **chaîne**, et un message avec image un **tableau**. Deux types pour
  un même champ : le JSON les porte, mais le test doit comparer les deux formes.

---

## Première relecture

**Ajouté** — le cas de la réponse en cours d'écriture. `cuts.steps` ne s'applique qu'au **dernier**
message (`m === messages[messages.length - 1]`), et la ligne qui le dit (« [The first N steps of this
answer… left the context.] ») se colle au contenu de la **première étape gardée**, une seule fois. Le plan
ne le nommait pas ; c'est la partie la plus facile à porter de travers, parce qu'elle mêle une condition
d'identité (`m === dernier`) et un drapeau consommé (`left = ''` après usage).

**Ajouté** — un contrôle que le plan oubliait : une étape **sans contenu ni appel** est sautée
(`if (!msg.content && !msg.tool_calls) continue;`). Donc une étape qui n'a qu'un raisonnement ne produit
**aucun** message, et son raisonnement est perdu. C'est surprenant, et il faut un cas qui le fixe, sinon
un portage « plus logique » le changerait.

**Changé** — l'ordre de 2 et 3 : écrire les contrôles codés en dur de `user_content` **avant**
`sent_images` et `api_messages`, et non tous les tests à la fin. Les deux dernières dépendent de la
première ; une faute dans `user_content` se verrait alors partout à la fois, et serait plus dure à situer.

---

## Deuxième relecture

**Retiré** — l'idée d'un `std::map<call_at, long>` et d'un `std::set<step_at>` qui demandent chacun un
opérateur `<`. Deux opérateurs à écrire pour deux structures de trois champs, c'est du code pour rien :
une **chaîne de position** (`"3/1/0"`) comme clé donne le même résultat, se lit dans les cas de test, et se
transporte en JSON sans conversion. Les structures restent pour l'appelant, mais la clé est un texte
construit par une fonction.

**Ajouté** — la question de ce que `cuts` **vide** doit donner. `fitContext` appelle `build(cuts)` avec un
`cuts` neuf (`{summary: null, texts: new Map(), steps: 0}`) **avant** toute coupe, et c'est le cas le plus
fréquent : la plupart des questions n'ont rien à raccourcir. Le premier contrôle codé en dur doit être
celui-là, et la comparaison doit porter sur un `cuts` vide pour **toutes** les discussions réelles avant
d'essayer les coupes.

**Changé** — le critère de 4. « Zéro écart » sur des discussions sans pièce jointe ni image ne prouverait
pas grand-chose des branches qui comptent. Le critère devient : chaque branche de `api_messages` est
couverte par au moins un cas dont le harnais le dit — images lues, images non lues, image absente du
navigateur, images du projet, résumé en tête, pièce jointe entière, pièce jointe en recherche, extraits
(`m.context`), raisonnement gardé, raisonnement omis, appel sans résultat, résultat raccourci, étapes
omises, étape vide sautée.

---

## Troisième relecture

**Ajouté** — une limite à dire d'avance. `api_messages` rend du JSON ; la page rend des objets JavaScript.
Les deux se comparent après `JSON.stringify`, donc **l'ordre des clés** compte. La page écrit
`{role, content}` puis ajoute `reasoning_content`, puis `tool_calls` ; le C++ doit les ajouter dans le
même ordre, sinon la comparaison échoue sur des objets pourtant identiques. Soit on compare après avoir
trié les clés des deux côtés, soit on respecte l'ordre. **Décision : respecter l'ordre**, et le dire dans
le code, parce que l'ordre des clés est ce que le moteur reçoit : si un jour la comparaison se fait sur le
texte brut de la requête, l'ordre comptera pour de bon.

**Changé** — la place de `sent_images`. Le plan la mettait entre `user_content` et `api_messages`, comme
dans la page. Mais `sent_images` ne sert qu'à `api_messages`, et son résultat est un ensemble de clés
(`"id/0"`, `"id/p2"`) qui n'a aucun sens hors d'elle. Elle reste donc **privée** au fichier, et le mode
`cas.json` ne l'expose pas ; ce qu'on compare est `api_messages`, qui l'emploie. Un contrôle codé en dur
suffit à fixer son plafond de dix images et son ordre, du plus récent au plus ancien.

**Retiré** — la phrase « les coupes sont justement ce qui rend `api_messages` difficile ». C'est vrai mais
inutile : elle justifiait un choix déjà fait. Ce qui manquait à sa place, et qui est ajouté : **pourquoi
les coupes doivent être portées maintenant et non à l'étape 3**. Parce que `fitContext` appelle
`build(cuts)` en boucle, en resserrant les coupes jusqu'à ce que la liste tienne : si `api_messages`
n'acceptait pas les coupes, l'étape 3 n'aurait rien à piloter et devrait porter les deux d'un coup, ce qui
ferait une étape deux fois plus grosse.

---

## Révision après l'étape 2 (2026-12-10)

**Confirmé** — le choix des positions plutôt que des identifiants pour les clés d'étapes et d'appels. Le
harnais de comparaison reconstruit la `Map` à clés objets de la page **depuis ces positions**, ce qui donne
une garantie que des identifiants n'auraient pas donnée : les deux côtés reçoivent la même chose par
construction, et non parce qu'on suppose les identifiants uniques.

**Confirmé** — l'observation de la deuxième relecture sur le raisonnement d'une étape : la page n'y met
jamais qu'une longueur nulle, et un ensemble de positions suffit. 2 433 requêtes de la grille omettent un
raisonnement, et aucune ne diverge.

**Ajouté** — un écart voulu de plus, trouvé en comparant : **la page lit `c.messages` sans se garder de son
absence** et lève une exception sur une discussion qui n'en porte pas ; le service, lui, rend le message
système seul. C'est le bon choix de ce côté, où le corps d'une requête vient du réseau : une route ne doit
pas tomber sur un champ absent. Un contrôle codé en dur le fixe, et le cas est retiré de la comparaison,
puisqu'il n'y a rien à comparer quand un des deux côtés s'arrête.

**Changé** — la façon de bâtir les cas. Le premier jet prenait un produit de questions, de réponses, de
résumés et de coupes **écrites à l'avance**, et sa première mesure de couverture a montré que **la branche
du résumé n'était jamais atteinte** : un `contextStart` de 1 sur une discussion de deux messages laisse une
*réponse* en tête, et le résumé ne s'attache qu'à une question. Deux leçons, à garder pour l'étape 3 :
1. **mesurer la couverture** de chaque branche après avoir bâti les cas, et non supposer qu'un grand
   nombre de cas la donne : 6 000 requêtes couvraient treize branches sur quinze ;
2. **bâtir les coupes depuis la discussion** qu'elles visent (ses identifiants, ses positions réelles), et
   non d'une liste fixe : des coupes qui ne s'appliquent à rien ne prouvent rien, et les 84 premiers textes
   de question n'avaient que 18 formes distinctes pour cette raison.

Résultat : **12 806 cas, 0 écart**, les quinze branches couvertes (portée, nommée, image de projet, résumé
en tête, document entier, document annoncé, extraits, raisonnement gardé, raisonnement omis, appel sans
résultat, résultat raccourci, étapes omises, une seule étape omise, liste vide, système seul).

---

# Étape 3 — les décisions de l'ajustement

> Écrit le 2026-12-10, après l'étape 2. Relu trois fois ci-dessous.

## Ce qui est portable, et ce qui ne l'est pas

`fitContext` de `web/js/generation.js` **n'est pas une fonction pure**, et il faut le dire avant de
promettre de le porter. Il :

- compte les tokens par le service (`api.count`, un aller-retour réseau) ;
- fait mesurer les images par le service (`measureImages`, un aller-retour par image) ;
- attend des compressions lancées ailleurs (`compactions`, `generations`) ;
- **écrit dans la discussion** (`applyCompaction`, `c.contextStart`), donc dans la base ;
- écoute une annulation (`signal`) et signale son travail à l'interface (`onCompact`) ;
- boucle jusqu'à douze fois sur tout cela.

C'est un **orchestrateur**, et le porter veut dire décider qui mène la génération — ce qui est un
changement d'architecture, non une traduction. Le découpage reste donc celui qui a marché trois fois :

- **étape 3 (celle-ci)** : les **décisions** de l'ajustement, toutes pures — qui raccourcir, de combien,
  où recommencer la discussion, combien pèse une liste de messages ;
- **étape 4** : l'orchestration, et la décision de l'endroit où tout cela s'appelle.

| À porter | Rôle | Pure ? |
|---|---|---|
| `weigh(list, model)` | le poids d'une liste : caractères des textes, tokens des images | oui, mais voir ci-dessous |
| `imageTokens(model, img)` | les tokens d'une image, mesurés ou estimés (un token par carré de 32 pixels) | oui, avec la table des mesures |
| `tokenEstimate(list, tokens, model)` | l'échelle tokens/caractère, et `of(list)` | oui |
| `keptTokens(fixed, room)` | ce qu'une discussion garde après une coupe | oui, trois opérations |
| `nextStart(c, build, estimate, target)` | où la discussion recommence | oui, en appelant `api_messages` |
| `shortenOldest(c, cuts, excess)` | quels textes perdent quoi, les plus anciens d'abord | oui |

## Le piège principal : `JSON.stringify(m).length`

`weigh` ne pèse pas les textes d'un message : elle pèse **le JSON du message**, par
`JSON.stringify(m).length`. Reproduire cela demande deux précisions, et les deux sont fausses si on écrit
`dump().size()` :

1. **La longueur est en unités UTF-16**, celle de JavaScript, et `dump().size()` rend des **octets
   UTF-8**. Mesuré : `{"role":"user","content":"accents éàü et 日本語 😀"}` fait **49** unités et **60**
   octets. Un budget calculé sur 60 au lieu de 49 coupe des textes qui tenaient.
2. **`dump()` échappe U+007F** (`\u007f`, six caractères), là où `JSON.stringify` le laisse tel quel (un
   caractère). Vérifié sur onze cas : c'est le seul écart de **texte** entre les deux.

**Décision : une fonction dédiée, `js_json_length(const json&)`**, qui calcule la longueur du texte que
`JSON.stringify` produirait, sans le produire : 2 pour les guillemets d'une chaîne, puis par unité UTF-16
2 pour `"`, `\` et les cinq échappements courts, 6 pour les autres caractères sous U+0020, 1 sinon ; pour
un objet, les clés comptées comme des chaînes, un `:` par membre, une `,` entre eux. Ne pas toucher à
`json::dump()`, qui sert partout ailleurs dans le service : changer son échappement pour un besoin de
mesure serait un risque sans rapport avec le gain.

**Limite à dire** : les nombres. `JSON.stringify(1.5)` donne `"1.5"`, et notre écriture des nombres peut
différer. Les messages d'`api_messages` n'en portent aucun (tout y est chaîne, objet ou tableau), donc le
cas ne se présente pas ; `js_json_length` prendra la longueur de l'écriture de `dump` pour un nombre, et un
contrôle dira que c'est une approximation assumée, hors du domaine d'`api_messages`.

## Le second piège : retrouver l'image d'une partie

`weigh` distingue une partie d'image d'une partie de texte par `imageParts.get(part)`, une `WeakMap` que
`imagePart` remplit. Elle ne traverse pas le JSON — le plan de l'étape 2 l'avait noté comme un oubli à ne
pas faire. Trois choix :

1. marquer chaque partie d'image avec l'identifiant de son image : **non**, cela change ce que le moteur
   reçoit ;
2. redéduire l'image de la position de la partie dans la liste : possible, mais c'est refaire le travail
   d'`api_messages`, et deux codes qui doivent rester d'accord ;
3. **`api_messages` rend, en plus de la liste, une table « message/partie → identifiant d'image »**, sans
   toucher à la liste.

**Décision : (3)**, un paramètre de sortie facultatif. C'est l'équivalent exact de la `WeakMap` de la page :
une structure annexe, à côté de la liste, que seul l'ajustement lit. La signature d'`api_messages` change,
mais le paramètre est en dernier et facultatif, donc les appels de l'étape 2 restent valables.

## L'ordre des fichiers, et ce qui se vérifie

1. `prompt.h` / `prompt.cpp` : `js_json_length`, vérifiée d'abord **seule**, contre `JSON.stringify(x).length`
   sur des cas tordus (guillemets, antislash, sauts de ligne, contrôles, U+007F, accents, idéogrammes,
   emoji, U+2028 et U+2029, chaîne vide, objets imbriqués).
2. `api_messages` gagne sa table des images.
3. `image_tokens`, `weigh`, `token_estimate` : le poids d'une liste, puis l'échelle.
4. `kept_tokens`, `next_start`.
5. `shorten_oldest`, la plus longue : cinq listes (le résumé et les anciens, les raisonnements, les
   résultats, la question, la dernière étape), un plancher de 200 caractères, et le retrait des étapes.
6. La comparaison, sur les cas de l'étape 2 enrichis : pour chaque discussion, un `excess` de plusieurs
   tailles, et l'état de `cuts` comparé après chaque appel.
   **Vérifiable** : zéro écart, et chaque liste de `shorten_oldest` visitée au moins une fois.
7. Version `patch`, notes de version, inventaire, journal, reprise.

---

## Première relecture

**Ajouté** — `shortenOldest` lit `c.messages`, mais **pas** `c.contextStart` de la même façon
qu'`api_messages` : elle fait `c.messages.slice(c.contextStart || 0)` puis raisonne sur des **identités
d'objets** (`m === answer`, `s === latest`). Les positions suffisent, comme à l'étape 2, mais il faut les
calculer dans le même repère : `answer` est le **dernier** message s'il est une réponse qui suit la
dernière question, et `latest` est son **avant-dernière** étape. Deux définitions à porter exactement, et
deux cas de test qui les fixent.

**Ajouté** — ce que `shortenOldest` rend : `excess <= 0`, c'est-à-dire « j'ai trouvé de quoi retirer ».
`fitContext` s'arrête quand elle rend faux (`overflow: true`). Le portage doit rendre la même chose, et un
cas doit montrer une discussion dont il ne reste rien à retirer.

**Changé** — l'ordre : `js_json_length` **avant tout le reste**, et vérifiée seule. Tout le poids des
messages en dépend ; une faute là-dedans fausserait `weigh`, `token_estimate`, `next_start` et
`shorten_oldest` d'un coup, et la comparaison ne dirait pas laquelle est en cause.

---

## Deuxième relecture

**Ajouté** — le plancher de 200 caractères et le cas `whole`. Dans `take`, un texte garde au moins 200
caractères (`Math.min(excess, length - Math.min(length, 200))`), **sauf** un raisonnement, marqué
`whole: true`, qui part en entier. Donc un texte de moins de 200 caractères ne donne **rien**, et la
boucle passe au suivant (`if (n <= 0) continue;`). C'est ce qui fait qu'une discussion de textes courts
rend `false` sans rien couper. Un cas doit le fixer.

**Ajouté** — `keptOf` lit la longueur **déjà coupée** s'il y en a une, sinon la longueur du texte entier.
L'ajustement est donc **cumulatif** : appelée deux fois, `shorten_oldest` reprend là où elle s'était
arrêtée. Les cas de comparaison doivent appeler plusieurs fois de suite sur le même `cuts`, et non une
seule, sinon la moitié du comportement n'est pas vue.

**Changé** — le critère de 6. « Chaque liste visitée au moins une fois » est trop faible : les cinq listes
sont visitées dans l'ordre et `take` s'arrête dès qu'`excess` est épuisé, si bien que les dernières ne le
sont que pour de gros `excess`. Le critère devient : pour **chacune** des cinq listes, au moins un cas où
elle est celle qui épuise l'`excess`, et au moins un cas où le retrait des étapes s'enclenche.

---

## Troisième relecture

**Retiré** — la mesure des images par le service (`measureImages`) de la liste du portage. Elle est déjà au
service par la route `/gulliver/v1/count` : ce que la page fait, c'est l'**appeler** image par image et
garder le résultat. C'est de l'orchestration, donc l'étape 4. Ce que l'étape 3 porte, c'est `image_tokens`,
qui **lit** cette table de mesures ou estime par la taille, et rien de plus.

**Ajouté** — une question de conception que le plan laissait implicite : où vit la table des mesures
d'images ? La page la garde dans `imageTokenCache`, par modèle, pour toute la session. Le service ne peut
pas la garder par modèle sans savoir quand l'invalider. **Décision : elle est une entrée**, comme `today`
et comme `context` du résumé — l'appelant la fournit. Le service ne tient aucun cache de mesure à cette
étape ; c'est l'étape 4 qui dira qui le tient.

**Changé** — la façon de comparer `shorten_oldest`. Comparer « l'état de `cuts` après chaque appel »
suppose de sérialiser une `Map` à clés objets d'un côté et des tables de positions de l'autre, donc
d'écrire une traduction qui peut elle-même être fausse. **Mieux** : comparer ce que les deux côtés
**produisent**, c'est-à-dire `api_messages(c, system, cuts, media)` après les appels à `shorten_oldest`,
plus la valeur rendue (`true`/`false`). C'est le résultat qui compte, la traduction des clés est déjà
prouvée par l'étape 2, et un écart dans `cuts` se verra dans la liste.

---

## Révision après l'étape 3

Ce que la mise en œuvre a appris, et que le plan n'avait pas vu :

1. **Le repère des positions était trop local.** L'étape 2 comptait les positions des coupes depuis
   `contextStart`. Or `fitContext` appelle `nextStart` en lui passant **les coupes déjà faites** pendant
   qu'il essaie plusieurs débuts : une position relative aurait désigné une autre étape à chaque essai,
   là où la page suit l'objet lui-même, qui ne bouge pas. Les positions sont donc devenues **absolues**,
   comptées depuis le premier message. C'est une correction de conception de l'étape 2, faite ici, avec sa
   comparaison refaite : 12 806 cas, toujours zéro écart. **Leçon** : un repère ne se juge pas sur l'usage
   qu'en fait l'étape qui le pose, mais sur celui de l'étape suivante.
2. **Le compilateur fusionnait la multiplication et l'addition.** `w.chars * scale + w.tokens` devenait un
   seul `fmadd` sur arm64, plus juste mais différent de JavaScript, qui n'a pas d'opération fusionnée :
   7 cas sur 4 000 s'écartaient d'un dernier bit. Un `#pragma clang fp contract(off)` dans la fonction les
   a ramenés à l'identité. **Leçon** : comparer les flottants par les **bits** du double, non par une
   écriture décimale ; les 7 écarts n'auraient pas été vus avec `%.17g` des deux côtés, et l'écriture des
   nombres de JavaScript n'est pas celle de `printf`.
3. **Un attendu écrit à la main était faux**, et la mesure l'a corrigé : dans un cas à trois étapes, la
   boucle qui retire les étapes les plus anciennes passe **avant** la dernière liste, si bien que le
   résultat gardé n'était pas celui que le calcul de tête donnait (2 798 et non 2 500). Le contrôle le dit
   maintenant, avec le détail du compte.
4. **La couverture mesurée après coup, comme la leçon de l'étape 2 le demandait** : les cinq listes sont
   visitées (1 422 cas coupent la dernière question, 1 943 un résultat de l'avant-dernière étape, 294 les
   deux), la boucle des étapes s'enclenche 1 821 fois, et 3 266 cas ne rendent rien, ce que la fonction
   dit en rendant faux.

---

## Étape 4 — brancher : une route qui rend la liste déjà ajustée (chemin A)

Décidé par l'agent le 2026-12-10, l'humain ayant levé son arrêt sans trancher entre A, B et C. A est
retenu : il fait servir les 1 155 lignes prouvées identiques à la page, sans toucher à la génération.

### Ce que l'étape fait, et ce qu'elle laisse à la page

`fitContext` (web/js/generation.js, 95 lignes) fait deux choses très différentes, et c'est la clé du
découpage :

1. **Du calcul pur** : construire la liste, la peser, en déduire l'échelle, dire où la conversation
   pourrait recommencer, raccourcir les textes les plus anciens. Tout cela est déjà porté (étapes 1 à 3).
2. **Des effets** : demander au modèle d'écrire un résumé (`compact`), écrire dans la base
   (`applyCompaction`, `c.contextStart`), réindexer les documents sortis du contexte
   (`indexLeftDocuments`), attendre une compression lancée par un autre onglet (`compactions`,
   `generations`), annuler (`signal`), afficher (`onCompact`), et relancer la recherche de documents
   quand la question ne tient pas (`knowledgeSearch`).

**La route ne fait que le 1, et nomme le 2.** Quand plus aucune coupe de texte ne suffit et qu'un
déplacement du début rendrait la place, elle ne compresse pas : elle rend `next_start`, et la page décide.
C'est la page qui garde la boucle de l'agent, l'annulation, l'affichage et la base — rien de ce qui
pourrait abîmer une discussion ne passe au service dans cette étape.

### Fichier par fichier, dans cet ordre

1. **`gulliver/host/prompt.h` et `prompt.cpp`** — une fonction d'orchestration, `fit_context`, et ses
   deux structures :
   - `struct fit_request` : `conversation`, `system` (déjà calculé par l'appelant ou par
     `system_prompt`), `media`, `tools`, `model`, `reserve`, `kept` (les coupes à reprendre), `images`
     (les mesures connues), `spare` (le quart de place libéré aux étapes de l'agent).
   - `struct fit_result` : `messages`, `tokens`, `context`, `cuts`, `trimmed`, `overflow`, `next_start`.
   - `fit_context(const fit_request&, const std::function<json(const json& list)>& count)` : la boucle de
     douze essais, avec le compteur en paramètre — pour que la fonction reste testable sans moteur.
     Elle rend `next_start > contextStart` **sans rien faire d'autre** dès qu'une coupe de textes ne
     suffit plus, et `overflow` quand même `shorten_oldest` ne peut plus rien.
2. **`gulliver/host/server.cpp`** — la route `POST /gulliver/v1/prompt` : elle lit le corps, appelle
   `fit_context` avec un compteur qui passe par `engine().query({op:"count", …})` (ce que fait déjà
   `/gulliver/v1/count`), et rend le résultat. Demande la session du profil, comme les autres routes
   `/profile/`. **Nom retenu** : `/gulliver/v1/profile/prompt`, puisqu'elle travaille sur une
   conversation d'un profil.
3. **`gulliver/web/openapi.json`** — la route décrite (entrée, sortie, codes), sans quoi `test_openapi`
   échoue.
4. **`gulliver/tests/test_prompt.cpp`** — les contrôles de `fit_context` avec un compteur bouchon : une
   conversation qui tient (rien n'est coupé), une qui tient après coupes, une qui demande un déplacement
   du début (`next_start` rendu, aucun effet), une qui déborde (`overflow`), et la borne des douze essais.
5. **`gulliver/web/js/generation.js`** — `fitContext` appelle la route et garde ses effets : au retour,
   si `next_start` est donné, elle fait ce qu'elle faisait déjà (compresser ou tronquer), puis rappelle la
   route. Le calcul local reste **en place** jusqu'à ce que la route soit prouvée, puis part dans un
   second commit.

### Ce qui se vérifie, et comment

- **Le harnais de comparaison existe** (`compare_ajust.mjs`, `page_ajust.mjs`) : il exécute les fonctions
  de la page extraites par script et les compare au C++. L'étendre à `fitContext` demande de boucher
  `api.count` des deux côtés avec le **même** compteur factice (tokens = f(caractères)), ce qui est
  possible puisque le compteur est déjà un paramètre de `fit_context`.
- Critère vérifiable : sur les mêmes conversations que l'étape 3 (10 824 cas), la liste rendue et les
  quatre drapeaux sont identiques entre la page et le service, compteur factice identique.
- Puis, en service réel : une discussion longue menée à la main dans la page, avec le journal du service,
  doit donner le même nombre de tokens qu'avant le changement.
- `build/macos-gulliver/tests/test_prompt`, `test_openapi`, le test de la page, le test complet.

### Ce qui pourrait casser ailleurs

- **La route reçoit une conversation entière** : une discussion de 32 000 tokens avec ses images fait un
  corps de plusieurs mégaoctets, à chaque étape de l'agent. Il faut mesurer ce que coûte ce transport
  avant de retirer le calcul de la page, et si c'est trop, prendre la conversation **par son id** dans la
  base du profil plutôt que dans le corps (le service l'a : `/gulliver/v1/profile/conversations/{id}`).
- Les images : la page mesure les images manquantes (`measureImages`) avant le premier essai. La route ne
  doit pas le faire elle-même à cette étape (c'est un appel au moteur, donc un effet) : elle reçoit les
  mesures et, s'il en manque, les nomme dans sa réponse.

### Première relecture

**Retiré** — l'idée de faire calculer le message système par la route. `system_prompt` est porté, mais son
entrée (`caps`, `settings`, `stopped`, `closing`) vient de l'état de la page au moment de l'étape, et
l'agent le recalcule à chaque étape avec `closing` qui change. La route le reçoit tout fait : une entrée
de plus, zéro ambiguïté, et un écart de moins à chercher si la comparaison échoue.

**Ajouté** — le compteur en paramètre de `fit_context`. Sans lui, la fonction ne se teste qu'avec un
moteur chargé et un modèle, c'est-à-dire pas du tout dans `test_prompt`. C'est la décision qui rend
l'étape vérifiable, et elle vaut d'être écrite avant le code.

### Deuxième relecture

**Changé** — l'ordre des fichiers 4 et 5. Le plan branchait la page avant d'avoir les contrôles. Les
contrôles passent devant : une route qui rend une liste fausse ne se voit pas tout de suite dans la page
(la réponse sort quand même, juste avec un prompt mal coupé), et c'est précisément le genre de défaut qui
se découvre trois jours plus tard sur une discussion de l'humain.

**Ajouté** — la question du transport, et sa réponse de repli (prendre la conversation par son id). Le
plan l'avait en risque sans dire quoi faire ; maintenant il le dit, et ce repli est déjà possible puisque
le service stocke les conversations depuis le bloc A du chantier.

### Troisième relecture

**Retiré** — « le calcul local reste en place jusqu'à ce que la route soit prouvée, puis part dans un
second commit » comme si c'était une évidence. Ce n'en est pas une : garder les deux calculs, c'est
garder deux vérités qui peuvent diverger au prochain changement de la page. **Décision** : le calcul
local part dans le **même** commit que le branchement, et ce qui le remplace est la route ; le filet
n'est pas le code mort, c'est la comparaison sur 10 824 cas et le test complet. Un code mort gardé « au
cas où » est ce que l'inventaire du 2026-11-28 a trouvé partout.

**Changé** — le critère de la mesure en service réel. « Le même nombre de tokens qu'avant » n'est pas
mesurable à la main sans note d'avant : il faut **relever d'abord** le compte de tokens d'une discussion
longue avec le calcul de la page, puis le refaire après. Le relevé d'avant se fait donc **avant** de
toucher à `generation.js`, et il est noté dans l'avancement.

**Ajouté** — ce que l'étape ne fera pas, pour qu'on ne le cherche pas : la compression, l'indexation des
documents sortis, l'attente d'une compression d'un autre onglet et la relance de la recherche de
documents restent dans la page. Si un jour elles passent au service, ce sera le chemin B, et il demandera
son propre plan.
