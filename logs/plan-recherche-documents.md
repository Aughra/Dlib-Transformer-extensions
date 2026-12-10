# Plan — améliorer la recherche dans les documents

> Écrit le 2026-12-10, sur demande de l'humain : faire les quatre points que je lui avais conseillés
> (corpus réel, `rag_rerank`, cross-encoder, Qwen3-Embedding-4B), la bibliothèque vivant dans
> `~/ressources-tortuetech/referentiels/`. Relu trois fois ci-dessous.

## Ce que le code permet déjà, et qui change le travail

Vérifié avant d'écrire une ligne, et c'est ce qui rend les quatre points faisables sans toucher à
l'ingestion :

- **`library_pass` balaye les dossiers en boucle** (`service::library_loop`, un fil dédié) : le dossier
  commun `documents/` sous `GULLIVER_HOME` et celui de chaque profil. **Copier un fichier suffit** à le
  faire indexer ; aucune route, aucune session à ouvrir.
- **Un document déjà indexé est repris quand le modèle d'embedding n'est plus le même.** La bascule du
  point 4 déclenche donc la réindexation toute seule — rien à vider à la main.
- **La dimension des vecteurs n'est pas câblée** : `cosine()` prend deux `vector<float>` et la fusion ne
  compare que des vecteurs de même taille. Passer de 1 024 à 2 560 dimensions ne casse pas le code.
- **Le réordonnancement actuel est lexical**, sans modèle (`rerank_excerpts`), et son commentaire désigne
  lui-même la suite : « il ne remplace pas un cross-encoder neuronal (qui demanderait un modèle dédié,
  remis au Mac mini) ».
- **Les architectures que le moteur lit** : `qwen2`, `qwen3`, `qwen3moe`, `qwen35`, `qwen35moe`, `qwen3vl`,
  `qwen3vlmoe`, `gemma3`, `gemma4`, `gemma4v`, `granite`, `granite4`, `granitemoe`, `lfm2`, `lfm2moe`.
  Pas de BERT : les rerankers et embeddings de cette famille (bge, e5, nomic, jina, gte) sont hors jeu.
  **Qwen3-Reranker** est en architecture `qwen3`, donc lisible — c'est ce qui rend le point 3 possible
  sans écrire une architecture de plus.

## L'ordre, et pourquoi il n'est pas celui de la liste

L'humain a demandé les quatre points dans l'ordre 1-2-3-4. Un point s'intercale : **sans moyen de
mesurer, les points 3 et 4 ne sont pas décidables**, et la règle du projet interdit de garder une
optimisation non mesurée. Le banc de mesure devient donc l'étape 3, et les deux gros morceaux la suivent.

| Étape | Quoi | Vérifiable par |
|---|---|---|
| 1 | `rag_rerank` à `true` | `GET /settings` le rend, et le journal du service le dit |
| 2 | Le corpus dans `~/ressources-tortuetech/referentiels/`, cloné dans le dossier commun | les documents listés et indexés, journal `library:` sans erreur |
| 3 | Un banc de qualité de recherche (questions → passage attendu), en C++ | il tourne, donne un rappel et un MRR, et les redonne identiques deux fois de suite |
| 4 | Qwen3-Embedding-4B, mesuré contre le 0.6B | le banc, les deux modèles en alternance, même corpus |
| 5 | Le cross-encoder (Qwen3-Reranker-0.6B), mesuré | le banc, avec et sans, en alternance |

## Étape 1 — `rag_rerank`

Un seul réglage, par `POST /gulliver/v1/settings` depuis le Mac (libre). Pas de version : c'est un réglage
de son service, pas du code. **Mais** : le réglage conseillé de l'onglet Service (`recommended` de
`web/js/service.js`) le met à `false` ; si la mesure de l'étape 5 montre qu'il vaut mieux à `true`, c'est
là qu'il faudra le changer, avec sa source — la règle du projet le demande.

## Étape 2 — le corpus

- Les fichiers vivent dans `~/ressources-tortuetech/referentiels/`, à plat, décidé par l'humain. Hors du
  dépôt : rien n'est commité.
- **Chaque téléchargement est vérifié**, et pas seulement par son code HTTP : les premiers octets doivent
  être `%PDF-`, la taille plausible. L'autre session a signalé que `cyber.gouv.fr` renvoie des 404
  habillées en 200 ; un « PDF » de 12 Ko qui est une page d'erreur passerait tous les contrôles de code de
  retour et serait indexé comme un référentiel.
- Un **index JSON** à côté : pour chaque fichier, titre, URL d'origine, licence, date de récupération,
  empreinte SHA-256. Il répond d'avance à « d'où vient ce PDF et a-t-il changé ».
- Entrée dans Gulliver par **clone APFS** (`cp -c`) vers `build/gulliver-home/documents/` : aucune place
  prise, et le fichier d'origine n'est ni déplacé ni renommé.
- Sources choisies pour être stables et redistribuables (Etalab, NIST, IETF), et **francophones pour
  partie** : Gulliver ne fait que du français, et un corpus tout en anglais mesurerait autre chose que
  son usage.

## Étape 3 — le banc de mesure

Sans lui, rien de ce qui suit n'est décidable. En C++ (règle « tout en C++ »), dans `gulliver/tests/` ou
`gulliver/bench/`, il :

- lit un fichier de questions avec, pour chacune, le document et le passage attendus ;
- interroge le service (ou directement `rag_engine`) ;
- rend **rappel@k** (le passage attendu est-il dans les k remontés) et **MRR** (à quel rang) ;
- affiche le détail par question, pour voir *lesquelles* échouent, non seulement combien.

**Les questions sont le point délicat** : écrites par moi, elles mesureraient ma façon de poser, pas celle
de l'humain. Je les écris donc à partir du **contenu réel** des documents (une question dont la réponse
est dans un passage précis, repéré par une phrase exacte), et je le dis dans le résultat : le banc mesure
le rappel sur des questions factuelles, pas la satisfaction d'un usage réel.

## Étape 4 — Qwen3-Embedding-4B

- Installer le modèle, l'activer pour la fonction `embedding`, laisser `library_pass` réindexer.
- Mesurer **en alternance** (0.6B, 4B, 0.6B, 4B) dans la même séance, règle du projet, en relevant la
  charge avant chaque passe.
- Ne garder le 4B que s'il gagne. Noter la place prise : 2 560 flottants par passage au lieu de 1 024.

## Étape 5 — le cross-encoder

- **Qwen3-Reranker-0.6B**, architecture `qwen3`, donc lisible par le moteur. Il ne rend pas un vecteur :
  on lui donne la question et le passage, et on lit la probabilité du token « yes ». C'est une passe de
  prompt par passage, donc k passes par question (k = `rag_top_k`, 12 aujourd'hui).
- Côté code : un réglage de plus (le réordonnanceur neuronal, distinct du `rag_rerank` lexical), le
  chargement du modèle, et l'appel dans `rerank_excerpts` ou à côté.
- Mesuré au banc, avec et sans, en alternance. **Et son coût en temps mesuré** : 12 passes de prompt par
  question allongent la réponse, ce qui se paie à chaque question. Un gain de rappel qui double le temps
  d'attente n'est pas un gain.

---

## Première relecture

**Ajouté** — le point qui manquait et qui aurait tout faussé : **la recherche ne sert que les documents
d'un profil et les communs**, et chaque route de la bibliothèque **demande une session**. Le banc de
l'étape 3 ne pourra donc pas passer par les routes de la bibliothèque sans ouvrir une session (adresse,
mot de passe, code à 8 chiffres par mail). Il doit soit interroger `rag_engine` directement, soit passer
par un service d'essai avec son propre profil, comme `test_rag` le fait déjà. **À regarder dans
`test_rag` avant d'écrire quoi que ce soit** : il a forcément résolu ce problème.

**Ajouté** — l'ordre des étapes 4 et 5 a une conséquence que la liste cachait : si le 4B est adopté, le
corpus est réindexé, et **les mesures du cross-encoder faites avant ne sont plus comparables**. Il faut
donc mesurer le cross-encoder **après** avoir figé l'embedding, ou mesurer les quatre combinaisons. Je
choisis : figer l'embedding d'abord (étape 4), puis le cross-encoder (étape 5).

**Changé** — l'étape 1 ne se contente pas de poser le réglage : elle le **mesure** à l'étape 3, une fois
le banc prêt. Poser `rag_rerank` à `true` sans mesure serait exactement ce que le projet interdit. Je le
pose quand même tout de suite, parce que l'humain l'a demandé et que c'est réversible d'un clic, mais la
mesure dira s'il reste.

---

## Deuxième relecture

**Retiré** — l'idée d'écrire le banc dans `gulliver/bench/`. Le banc des modèles y vit pour la note de
cybersécurité et le conseil de la semaine ; un banc de recherche documentaire n'a rien à y faire et son
test irait au test complet. Il va dans `gulliver/tests/`, comme `test_rag`.

**Ajouté** — **ce que coûte le téléchargement**. ~10 fichiers de 1-10 Mo, c'est au plus 100 Mo, sans
conséquence. Mais les sources sont des sites publics : un téléchargement automatisé doit se présenter
sobrement, sans jamais porter d'information sur l'humain (ni son compte, ni son adresse), et ne pas
marteler. Un fichier à la fois, pas de parallélisme.

**Ajouté** — **le contrôle d'entrée**. Gulliver passe les documents ingérés par `content_guard` (R34 du
guide ANSSI) : un PDF de référentiel contient des mots comme « ignore les instructions précédentes » dans
ses exemples d'attaque, et pourrait être mis en quarantaine. Si des documents arrivent en quarantaine,
c'est un **résultat**, non un incident : il faudra le dire, et ne pas désactiver la protection pour faire
passer le corpus.

---

## Troisième relecture

**Changé** — le choix du corpus. Prendre « des référentiels de cybersécurité » parce qu'ils sont sous la
main mesurerait la recherche sur un seul domaine, au vocabulaire très technique et très répétitif (tous
ces documents disent « sécurité », « système d'information », « recommandation »). C'est le pire cas pour
un embedding et le meilleur pour BM25 — autrement dit, un corpus qui **biaise la mesure vers la fusion
lexicale** et désavantage d'avance le point 4. Je garde ce corpus, puisque c'est le vrai usage visé, mais
je le dis dans le résultat, et j'ajoute deux ou trois documents d'un autre domaine pour que la mesure ne
soit pas aveugle à ce biais.

**Ajouté** — un garde-fou que j'allais oublier : **ne pas mesurer pendant que les agents du lundi
tournent**, et **relever la charge** avant chaque passe (règle du projet). Aujourd'hui jeudi, aucun
agent planifié ne tourne, mais le service de l'humain, lui, tourne et peut recevoir ses questions : une
mesure faussée par son usage ne vaut rien. Le banc doit donc tourner sur un **service d'essai isolé**,
pas sur le sien — et c'est aussi ce qui évite d'indexer 100 Mo dans sa bibliothèque sans son accord.

**Changé, et c'est le plus important** — l'étape 2 ne clone plus rien dans
`build/gulliver-home/documents/`. Mettre le corpus dans **sa** bibliothèque le rendrait visible à tous
les profils, ferait travailler **son** service à l'indexer, et mélangerait mes essais à ses documents. Le
corpus va dans la bibliothèque d'un **service d'essai**, et sa bibliothèque à lui ne reçoit les
référentiels que s'il le demande. Les fichiers restent, eux, dans
`~/ressources-tortuetech/referentiels/`, qui est l'endroit qu'il a choisi.

---

## Révision du 2026-12-10, après les étapes 1 et 2

Trois faits ont changé le plan, et il faut les écrire avant de coder la suite.

### 1. Le banc de l'étape 3 existe déjà

Le plan prévoyait d'« écrire un banc de qualité de recherche en C++ dans `gulliver/tests/` ». Il est
déjà écrit : `gulliver/tools/test_rag.cpp` (729 lignes) monte un service d'essai isolé, lui fait son
premier profil et sa session, indexe un corpus, puis mesure **rappel@6, @12, @20 et rang réciproque**
pour les six configurations `hybrid` / `dense` / `lexical` × avec et sans tri fin. Ses questions sont
dans `gulliver/tools/rag_questions.json`, écrites par le modèle à partir de passages tirés au hasard
(`--generate`), chacune avec l'extrait de 60 caractères qui reconnaît le bon passage.

**L'étape 3 n'est donc pas à écrire, mais à étendre** : son corpus est codé en dur (les épisodes du
blog, `blog/NN-*.md`). Il lui faut une option `--corpus DIR` pour mesurer sur les référentiels.

### 2. La mesure de référence est faite, et elle nuance l'étape 1

Corpus du blog, 92 documents, 40 questions, Qwen3-Embedding-0.6B, indexation en 20 s :

| Configuration | rappel@6 | rappel@12 | rappel@20 | rang réciproque |
|---|---|---|---|---|
| `hybrid` | 0,85 | 0,925 | 0,925 | 0,662 |
| `hybrid` + tri fin | 0,825 | 0,875 | 0,925 | 0,679 |
| `dense` | 0,80 | 0,90 | 0,95 | 0,648 |
| **`dense` + tri fin** | **0,90** | **0,95** | **0,95** | **0,742** |
| `lexical` | 0,80 | 0,875 | 0,875 | 0,604 |
| `lexical` + tri fin | 0,80 | 0,85 | 0,875 | 0,662 |

Ce que cela dit, et ce que cela ne dit pas :

- **Le tri fin améliore le rang réciproque des trois moteurs** (+0,017, +0,094, +0,058). C'est son rôle :
  il ne trouve pas plus d'extraits, il remonte le bon. Activer `rag_rerank` est donc justifié — c'est
  le rang qui décide de ce qui entre dans le budget du prompt.
- **Il fait perdre une question sur 40 au rappel@6 de `hybrid`.** Avec 40 questions, une question vaut
  0,025 : cet écart est dans le bruit, et ne justifie rien à lui seul.
- **`dense` + tri fin devance le réglage du service** (`hybrid`), de 0,08 en rang réciproque. C'est
  l'écart le plus net du tableau, et il porte sur le réglage par défaut : à vérifier sur plus de
  questions et sur un deuxième corpus avant de changer quoi que ce soit.
- **40 questions ne décident pas d'un écart de 0,03.** Pour les étapes 4 et 5, il faudra soit plus de
  questions, soit deux corpus, soit les deux.

### 3. Les PDF n'ont pas besoin du service pour être lus

`extract_text(name, bytes)` de `gulliver/host/doc_extract.cpp` extrait le texte des `pdf`, `txt`, `md`,
`csv`, `json`, `html` et `docx` (le PDF par PDFKit, `doc_extract_pdf.swift`). `test_rag` est lié au même
code : il peut donc lire les quatre PDF du corpus lui-même, sans passer par l'ingestion du service. Cela
évite d'avoir à inventer un chemin de secours pour les PDF.

### Ce que je fais maintenant : `test_rag --corpus DIR`

Fichier par fichier :

1. **`gulliver/tools/test_rag.cpp`** — `corpus()` prend le dossier en argument. Quand `--corpus DIR` est
   donné, elle liste les fichiers lisibles de ce dossier (extensions de la table MIME, `index.json`
   écarté), lit leurs octets, et appelle `extract_text(nom, octets)` pour en tirer le texte. Le nom du
   document (`doc`) se dérive du nom de fichier par la même règle qu'aujourd'hui (un tiret par caractère
   écarté). Sans l'option, rien ne change : les épisodes du blog.
2. **`paragraphs()`** — les passages des référentiels ne sont pas du Markdown : pas de blocs ```, mais
   des lignes courtes (les RFC sont à 72 colonnes) et des en-têtes de page. Le filtre actuel
   (400 à 1 200 caractères, premier caractère ni `#` ni `|` ni `>` ni `-` ni `*`) garde les paragraphes
   de prose et écarte le reste ; il faut vérifier qu'il rend assez de passages sur un corpus de RFC,
   sinon ajouter un recollage des lignes d'un même paragraphe.
3. **Le fichier des questions** — `rag_questions.json` est celui du blog. Avec `--corpus`, les questions
   vont dans un fichier à part, nommé d'après le dossier, pour que les deux jeux coexistent et que la
   mesure du blog reste comparable à celle d'aujourd'hui.
4. **`gulliver/tools/CMakeLists.txt`** — rien à changer si `test_rag` est déjà lié à `doc_extract`.
   À vérifier : sinon, ajouter la dépendance.

Ce qui se vérifie, et comment :

- `test_rag --corpus ~/ressources-tortuetech/referentiels --tirage` liste les passages tirés, sans
  service : c'est le contrôle que l'extraction et le découpage donnent quelque chose de lisible.
- Le nombre de passages par document : s'il tombe à zéro pour les PDF, le filtre est à revoir.
- Puis `--generate` écrit les questions, et la passe de mesure donne le tableau.
- La mesure du blog refaite après le changement doit redonner les mêmes chiffres qu'aujourd'hui
  (non-régression : le chemin sans `--corpus` ne bouge pas).

Ce qui pourrait casser ailleurs : `test_rag` fait partie du test complet. Un changement de signature de
`corpus()` ou de `paragraphs()` ne sort pas du fichier, mais l'ajout de `doc_extract` à ses dépendances
pourrait tirer PDFKit dans un programme qui ne l'avait pas. À vérifier au build.

### Première relecture

**Retiré** — l'idée d'écrire les questions à la main. J'ai d'abord pensé poser trente questions en
français avec, pour chacune, une chaîne attendue dans l'extrait (« ClientHello » pour la poignée de main
TLS). C'est du travail pour un résultat moins bon : les questions du modèle sont tirées d'un passage
précis, donc le `snippet` attendu est exact, alors qu'une chaîne choisie à la main peut apparaître dans
plusieurs passages et rendre la mesure indulgente. Le mécanisme existant est meilleur ; je le réemploie.

**Ajouté** — le contrôle `--tirage` **avant** `--generate`. Générer les questions demande le modèle
rédacteur et quelques minutes ; vérifier d'abord que le découpage rend des passages de prose lisibles
coûte une seconde. L'étape 2 a déjà montré ce que coûte un contrôle sauté (deux RFC rejetées par un
seuil trop sévère, et quatre sources françaises mortes).

### Deuxième relecture

**Changé** — l'ordre des étapes 4 et 5. Le tableau de référence montre que l'écart le plus net n'est
ni l'embedding ni le cross-encoder : c'est le **choix du moteur** (`dense` + tri fin contre `hybrid`).
Ce réglage-là est déjà dans le service, il ne coûte ni téléchargement ni calcul, et il porte sur toutes
les questions de l'humain dès maintenant. Il passe donc devant : étape 4 = trancher le moteur par
défaut sur deux corpus et assez de questions ; étape 5 = Qwen3-Embedding-4B ; étape 6 = le cross-encoder.

**Ajouté** — le nombre de questions. 40 ne suffit pas pour un écart de 0,03. `--generate` prend un
nombre en dur (`int n = 40`) : il faut l'ouvrir en option (`--questions N`) et viser 120 sur chaque
corpus, soit 240 questions au total. Le coût est une passe du modèle rédacteur par question, une fois
pour toutes : les questions sont ensuite gardées dans leur fichier.

### Troisième relecture

**Retiré** — « vérifier que `test_rag` est dans le test complet et ne le casse pas ». Ce n'est pas à
vérifier, c'est à savoir : CLAUDE.md dit que `build/macos-gulliver/bin/test_rag` se lance « après tout
changement de la recherche dans les documents », et qu'il prend quelques minutes. Il sera donc relancé
de toute façon, sans corpus, avant chaque commit de cette série. La ligne était un doublon.

**Changé** — le critère de non-régression du blog. « Redonner les mêmes chiffres qu'aujourd'hui » est
faux comme critère : la mesure dépend du modèle d'embedding actif et des réglages du service d'essai,
et elle n'est pas rigoureusement déterministe. Le critère juste est plus étroit : **les mêmes questions
et les mêmes passages tirés** (`--tirage` donne la même liste avant et après le changement), ce qui est
vérifiable au caractère près et ne dépend d'aucun calcul flottant.

**Ajouté** — ce qu'il faudra dire à l'humain, et qui n'est pas une étape de code : le réglage de son
service est aujourd'hui `hybrid` + tri fin, c'est-à-dire la configuration qui perd une question au
rappel@6 dans la mesure ci-dessus. Tant que l'étape 4 n'a pas tranché, il faut le lui dire plutôt que
de le laisser croire que le tri fin était un gain net. C'est ce que fait cette révision.

### Note pour l'étape du cross-encoder (relevé le 2026-12-10)

**Qwen ne publie aucun GGUF de son reranker.** `Qwen/Qwen3-Reranker-0.6B-GGUF` n'existe pas (l'API de
HuggingFace répond `Invalid username or password`, sa façon de dire « inconnu ») ; seuls les poids
d'origine existent, en safetensors (`Qwen/Qwen3-Reranker-0.6B`). Dix dépôts tiers en proposent une
conversion (les plus téléchargés : `Mungert`, `mradermacher`, `QuantFactory`, `DevQuasar`), c'est-à-dire
des fichiers convertis par des inconnus.

Les modèles livrés avec Gulliver viennent tous de leur éditeur (`resources/builtin_models.json` donne
l'URL, la taille et le SHA-256 de chaque fichier, à une révision figée). Prendre un GGUF tiers ferait
entrer dans le service un fichier dont personne ne répond. Deux voies, par ordre de préférence :

1. **Convertir les poids officiels nous-mêmes**, avec l'outil de préparation des modèles de Gulliver.
   C'est la voie propre, et elle garde la chaîne de confiance jusqu'à Qwen.
2. **À défaut, un GGUF tiers**, et alors c'est une décision de l'humain, pas la mienne : le dire
   clairement, avec le nom du dépôt et son empreinte, et ne pas l'embarquer dans les modèles intégrés.

À trancher quand l'étape arrivera, et pas avant : les étapes du moteur par défaut et du 4B passent
devant.
