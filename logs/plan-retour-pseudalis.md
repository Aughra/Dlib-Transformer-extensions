# Plan de codage — revenir à « Pseudalis »

Décision de l'humain, le 2026-12-06 : le module d'anonymisation reprend son nom, **Pseudalis**. Le renommage du
2026-12-03 (Gulliver 8.0.0) n'avait pas été demandé : sa demande, ce jour-là, était de renommer *les variables*
nommées pseudalis, temper et dlib *en gulliver* — le mot « anonymisation » et son extension au nom affiché étaient
un choix de l'agent (attribution rectifiée dans `CLAUDE.md` le 2026-12-06).

Plan relu trois fois ; ce que chaque relecture a changé est dit à la fin. Non envoyé en relecture, comme le veut la
règle « avancer sans s'arrêter ».

## L'ampleur, mesurée

| Zone | Fichiers | Occurrences |
|---|---|---|
| `gulliver/anonymisation` | 98 | 666 |
| `gulliver/host` | 10 | 173 |
| `docs` | 10 | 145 |
| `gulliver/web` | 12 | 93 |
| `logs` | 3 | 81 |
| `blog`, `cloudflare`, `macos`, `gulliver/common` | 11 | 46 |
| **Total** | **144** | **~1 200** |

Plus une vingtaine de fichiers dont le nom porte le mot, et deux dossiers (`gulliver/anonymisation/`,
`docs/anonymisation/`).

## Le risque de données : écarté, vérifié

Le renommage du 3 décembre avait renouvelé les sels de chiffrement (`"Gulliver anonymisation key derivation 1"`,
`"gulliver.anonymisation.pictures"`, `"gulliver.anonymisation.v1|"`, signatures `GANK1` et `GANV1`) et créé un
dossier de données neuf. Revenir en arrière rendrait illisible ce qui a été chiffré depuis. **Contrôle fait le
2026-12-06** sur `build/gulliver-home/anonymisation/` : les dix tables de `anonymisation.db` sont **vides**, le
coffre (`vault/`) est **vide**, `drive/` est vide, et `keys/` ne contient qu'une clé maîtresse qui ne protège rien.
Il n'y a donc **rien à perdre** : les sels peuvent reprendre leur ancienne forme, ou n'importe quelle autre.

## La vraie difficulté : le mot désigne deux choses

« Anonymisation » est à la fois le **nom** qu'on veut retirer et le **nom commun** de ce que le module fait. Un
`sed` global écrirait « Pseudalis de documents » et « le texte pseudalisé ». Le relevé des emplois comme nom commun
dans `docs/` et le README : 21 « anonymisé », 8 « anonymisée », 7 « anonymisés », 3 « l'anonymisation de … », et
« anonymisation de documents », « anonymisation des documents », « anonymiser ». Ceux-là **restent**.

Règle de tri, à appliquer à chaque occurrence :

| Cas | Exemple | Action |
|---|---|---|
| Identifiant de code | `gulliver::anonymisation`, `ANONYMISATION_TEST_PORT`, `anonymisation_host` | → `pseudalis` |
| Chemin, cible, fichier | `gulliver/anonymisation/`, `libgulliver-anonymisation.dylib`, `test_anonymisation_*` | → `pseudalis` |
| Route, en-tête, page | `/anonymisation/v1`, `X-Anonymisation-*`, sélecteur « Gulliver \| Anonymisation » | → `pseudalis`, « Pseudalis » |
| Nom affiché, titre | « l'anonymisation de Gulliver » employé **comme nom du module** | → « Pseudalis » |
| Nom commun, verbe, participe | « anonymisation de documents », « texte anonymisé », « anonymiser » | **garder** |
| Mention historique | notes de version 2.0.0 à 4.1.1, documents de l'original, journal et blog déjà publiés | **garder** |

## L'ordre des étapes

Chacune compile, se teste, se commite et se pousse séparément : un renommage en une seule fois est irrattrapable
quand il se trompe.

1. **Les identifiants du code** (`gulliver/anonymisation/`, `gulliver/host/`, `gulliver/common/`) : espace de noms,
   macros, classes, variables. Mécanique, vérifié par la compilation. *Critère* : construction sans erreur ni
   avertissement, `test_anonymisation_*` et le test complet au vert.
2. **Les fichiers et les dossiers** (`git mv`), les cibles CMake, la bibliothèque, les images. *Critère* : même
   construction, mêmes tests, et `nm -u` comme au 3 décembre.
3. **Les routes, en-têtes et la page** (`/anonymisation/` → `/pseudalis/`, `X-Anonymisation-*`, sélecteur,
   `web/openapi.json` des deux côtés). *Critère* : `test_openapi gulliver`, `node --test cloudflare/test/` (chaque
   route classée), banc de la page.
4. **Les sels et signatures**, qui reprennent leur ancienne forme (`"Pseudalis key derivation 1"`,
   `"pseudalis.pictures"`, `PSDV1`) puisque rien n'est chiffré. *Critère* : le juge (`anonymisation_juge` →
   `pseudalis_juge`) donne 0 différence contre une référence refaite.
5. **Le dossier de données** : `anonymisation/` sous `GULLIVER_HOME` redevient `pseudalis/`. **Le service de
   l'humain tourne** : il faut l'arrêter, renommer, relancer — donc avec son accord, et pas pendant qu'il s'en
   sert. *Critère* : `/pseudalis/v1/health` répond, verrou pris, `/anonymisation/` en 404.
6. **Les documents** : `docs/anonymisation/` → `docs/pseudalis/`, guide, notes pour l'auteur, différences, manuel,
   mémo, ANSSI, CLAUDE.md, sommaire du carnet, Readme. En appliquant la règle de tri : le nom commun reste.
7. **Version, notes de version, journal, reprise, et l'épisode du blog** qui raconte le retour en arrière et dit
   franchement d'où venait l'erreur.

## Ce qui ne bouge pas

- Les notes de version de Pseudalis 2.0.0 à 4.1.1 et son blog (épisodes 1 à 8) : clos, ils ne se réécrivent pas.
- Le journal des modifications et les épisodes du blog déjà écrits : l'historique ne se récrit pas. L'entrée du
  2026-12-03 reste, et celle du retour la complète.
- Les documents de l'original (Cydral), où Pseudalis porte déjà ce nom.
- Le mot « anonymisation » partout où il nomme l'action.

## Critères vérifiables du chantier

1. Construction sans erreur ni avertissement à chaque étape.
2. `GULLIVER_TEST_PORT=18473 bash gulliver/tools/test_macos_copie.sh` : 0 échec (il enchaîne les tests du module).
3. `build/macos-gulliver/tests/test_openapi gulliver` : tous contrôles passés.
4. `node --test cloudflare/test/` : chaque route classée, permise ou refusée.
5. Le juge du moteur : 0 différence contre une référence refaite.
6. `grep -ril "anonymisation"` ne laisse que des emplois justifiés par la règle de tri — la liste des exceptions
   est écrite dans le journal, pour qu'un relecteur puisse la vérifier.
7. Aucune occurrence de `Pseudalis` là où le fork parlait de Gulliver dans son ensemble.

---

## Les trois relectures

**Première relecture — ce qu'elle a supprimé.** Le plan commençait par un `sed -i` sur tout le dépôt, étape unique.
Supprimé : le mot désigne deux choses, et un remplacement global écrirait « Pseudalis de documents » et « le texte
pseudalisé ». D'où la règle de tri, et un découpage en sept étapes commitées séparément — un renommage massif qui
se trompe est irrattrapable. Supprimée aussi l'étape qui prévoyait de restaurer les anciens sels **avant** de
vérifier s'il y avait des données : l'ordre était absurde, le contrôle vient d'abord.

**Deuxième relecture — ce qu'elle a ajouté.** Le contrôle des données, qui a changé tout le chantier : les dix
tables, le coffre et le lecteur sont vides, donc le point que j'annonçais comme « dur » n'existe pas, et les sels
peuvent reprendre leur forme d'origine sans rien détruire. Ajoutée aussi la liste explicite de ce qui ne bouge pas
— notes de version closes, blog publié, journal, documents de l'original, et le nom commun —, parce que la vraie
faute possible ici n'est pas d'en renommer trop peu mais d'en renommer trop. Ajouté enfin le critère 6 : la liste
des occurrences gardées s'écrit dans le journal, pour qu'un relecteur puisse juger du tri au lieu de me croire.

**Troisième relecture — ce qu'elle a changé.** La place de l'étape du dossier de données. Elle venait en deuxième,
avec les fichiers ; elle passe en cinquième et se détache du reste, parce qu'elle touche **le service en marche de
l'humain** : il faut l'arrêter, renommer, relancer, donc son accord, et pas pendant qu'il s'en sert — alors que les
six autres étapes ne touchent que le dépôt. Changé aussi l'étape 7, qui ne faisait que « mettre à jour les notes » :
l'épisode du blog doit dire d'où venait l'erreur, pas seulement ce qu'on a corrigé.

---

## Plan opérationnel de l'étape 1 — les identifiants du code (2026-12-08)

Décidé avec l'humain le 2026-12-08 (« Oui »). Le plan du chantier ci-dessus dit de l'étape 1 : « espace de noms,
macros, classes, variables ; vérifié par la compilation ». Voici le détail, parce que l'étape porte sur plus de
huit cents occurrences et que son risque est d'en prendre trop.

### Ce que l'étape 1 touche, et ce qu'elle laisse

| Catégorie | Compte relevé | Action |
|---|---|---|
| Gardes d'en-tête `ANONYMISATION_*_H_` | 17 fichiers | → `PSEUDALIS_*_H_` |
| Espace de noms `anonymisation` | 7 déclarations, 46 emplois qualifiés | → `pseudalis` |
| Macros du préprocesseur (`ANONYMISATION_VERSION`, `_PRODUCT_NAME`, `_EDITION`…) | une vingtaine | → `PSEUDALIS_*` |
| Classes `anonymisation_host`, `anonymisation_client` | 2 types, ~54 emplois | → `pseudalis_host`, `pseudalis_client` |
| Variables et membres (`anonymisation_`, `anonymiser()`…) | ~20 | → `pseudalis_`, `pseudaliser()` ne se dit pas : `pseudalis()` |
| Variables d'environnement `ANONYMISATION_TEST_PORT`, `ANONYMISATION_DETERMINISTIC_RANDOM_FOR_TESTS` | 5 | → `PSEUDALIS_*` |
| Variables CMake qui ne nomment pas une cible (`ANONYMISATION_ENGINE_SOURCES`, `_DIR`, `_GENERATED`…) | 12 | → `PSEUDALIS_*` |

**Laissé à l'étape 2, et c'est la ligne à ne pas franchir** : les noms de cibles CMake (`anonymisation_common`,
`anonymisation_essai`, `anonymisation_juge`, `anonymisation_openapi`, `test_anonymisation_*`), les noms de
fichiers (`tools/anonymisation_essai.cpp`, `host/anonymisation.h`…), les chemins et la bibliothèque
`libgulliver-anonymisation.dylib`. L'étape 1 laisse donc un état volontairement bâtard — une classe
`pseudalis_host` déclarée dans `host/anonymisation.h` — qui compile et passe les tests. C'est le prix d'un
découpage où chaque étape est vérifiable seule.

**Laissé définitivement** (règle de tri du plan) : `/anonymisation/` et `X-Anonymisation-*` (étape 3), les sels
(étape 4), et tout emploi du mot comme nom commun, y compris dans un commentaire français : « anonymise le
texte », « les détecteurs d'anonymisation ». Un commentaire qui *nomme le module* devient « Pseudalis ».

### L'ordre, du plus mécanique au plus délicat

1. Les gardes d'en-tête : aucune ambiguïté, aucun risque de collision, et elles isolent la mécanique du reste.
2. Les variables CMake qui ne nomment pas de cible, et les deux variables d'environnement (y compris leurs emplois
   dans `tools/test_macos.sh` et `tools/test_macos_copie.sh`, sinon le test complet appelle un port que plus
   personne ne lit).
3. Les macros du préprocesseur.
4. L'espace de noms, puis les deux classes, puis les membres : du plus englobant au plus précis, pour qu'une
   erreur se voie à la compilation plutôt que de se cacher derrière une autre.

Après chaque groupe : `cmake --build build/macos-gulliver -- -k 0`. Un seul passage par groupe, pas un `sed`
global sur les quatre.

### Critères vérifiables

1. Construction **sans erreur ni avertissement nouveau** (`-- -k 0` relève tout en un passage).
2. `build/macos-gulliver/tests/test_anonymisation_engine`, `_host`, `_crypto`, `_unicode`, `_outils`, `_modeles` :
   tous au vert (les cibles gardent leur nom à cette étape).
3. `GULLIVER_TEST_PORT=18473 bash gulliver/tools/test_macos_copie.sh` : 0 échec, **y compris les 41 étapes du
   module**, ce qui prouve que la variable de port renommée est lue des deux côtés.
4. `grep -rn "anonymisation" --include=*.h --include=*.cpp gulliver/` ne rend plus que : des noms de fichiers et de
   cibles (étape 2), des routes et en-têtes (étape 3), des sels (étape 4), et le mot comme nom commun. La liste
   s'écrit dans le journal, pour que le tri soit jugeable.

### Ce qui pourrait casser ailleurs

- **Une collision de noms** : `pseudalis_host` et `pseudalis_client` n'existent nulle part — vérifié avant d'écrire
  (`grep -rn "pseudalis_host\|pseudalis_client"` ne rend rien aujourd'hui).
- **Les scripts de test** lisent `ANONYMISATION_TEST_PORT` : les renommer dans le code sans les renommer dans les
  scripts donnerait un test qui passe en apparence mais interroge un service d'essai lancé sur un autre port. Le
  critère 3 est là pour cela.
- **La bibliothèque chargée au vol** : `common/engine_loader.cpp` ouvre la bibliothèque par son nom de fichier,
  qui ne change pas à cette étape. Si un `sed` trop large touchait ce nom, le service ne trouverait plus son
  moteur — et le test complet le dirait.
- **Le générateur de version** : `ANONYMISATION_VERSION` est écrite par CMake et lue par `bump_version` et le
  test des routes. Les deux doivent voir le même nom, sinon la version du module décroche de celle de Gulliver.

### Première relecture

- **Ajouté** : le découpage en quatre groupes, chacun suivi d'une compilation. Le premier jet faisait les sept
  catégories d'un coup : à la première erreur de compilation, on n'aurait pas su laquelle des sept l'avait causée.
- **Ajouté** : la vérification d'absence de collision avant d'écrire. Elle coûte une commande et évite une classe
  masquée par une autre, qui compile et se comporte mal.
- **Retiré** : « renommer aussi les commentaires qui parlent d'anonymisation ». C'est précisément ce que la règle
  de tri interdit : le nom commun reste. Seul un commentaire qui *nomme le module* change.

### Deuxième relecture

- **Ajouté** : les deux variables d'environnement dans le groupe 2, avec leurs emplois dans les scripts. Le
  premier jet les plaçait avec les macros, et aurait laissé les scripts en arrière — le défaut le plus pernicieux
  de cette étape, puisqu'un test qui interroge le mauvais port peut passer au vert sans rien avoir vérifié.
- **Changé** : l'ordre. Le premier jet commençait par l'espace de noms, le changement le plus englobant et le plus
  bruyant. Les gardes d'en-tête d'abord : elles ne peuvent rien casser, et elles vident le relevé d'un tiers de ses
  lignes, ce qui rend lisible ce qui reste.
- **Ajouté** : la mention explicite que l'étape laisse un état bâtard (`pseudalis_host` dans
  `host/anonymisation.h`). Sans elle, une relecture future prendrait cet entre-deux pour un oubli et le
  « corrigerait » en plein milieu du chantier.

### Troisième relecture

- **Ajouté** : le sort de `anonymiser()`, membre de `service`. « Pseudaliser » n'est pas un mot : le membre
  devient `pseudalis()`. Le premier jet ne traitait que les noms de types et aurait buté là.
- **Ajouté** : le critère 4 et son écriture dans le journal. Le chantier a pour vraie faute possible d'en renommer
  trop ; une liste des occurrences gardées est la seule façon de rendre ce tri vérifiable par quelqu'un d'autre.
- **Retiré** : une étape de vérification par `nm -u` sur la bibliothèque, copiée de l'étape 2 du plan du chantier.
  Elle n'a pas de sens ici : aucun symbole exporté ne change de nom à cette étape, puisque l'interface C du moteur
  (`engine_api.h`) ne porte pas le mot.

---

## Plan opérationnel de l'étape 2 — les fichiers, les dossiers et les cibles (2026-12-08)

L'étape 1 a laissé un état bâtard assumé : la classe `pseudalis_host` vit dans `host/anonymisation.h`. L'étape 2
remet le contenant d'accord avec le contenu. Elle ne touche **aucune** route, aucun en-tête HTTP, aucune
signature de données.

### Le relevé

| Quoi | Compte | Détail |
|---|---|---|
| Dossier du code | 1 | `gulliver/anonymisation/` → `gulliver/pseudalis/` |
| Fichiers de `host/` de Gulliver | 2 | `host/anonymisation.{h,cpp}` → `host/pseudalis.{h,cpp}` |
| Tests | 6 | `tests/test_anonymisation_*.cpp` → `test_pseudalis_*.cpp` |
| Outils | 2 | `tools/anonymisation_{essai,juge}.cpp` → `tools/pseudalis_*.cpp` |
| Images de l'interface | 4 | `web/img/anonymisation-{192.png,512.png,icon.svg,mark.svg}` → `pseudalis-*` |
| Images du bureau | 4 | `resources/art/anonymisation-{icon,tray,tray-off,tray-update}.svg` → `pseudalis-*` |
| Cibles CMake | 10 | `gulliver_anonymisation`, `anonymisation_{common,essai,juge}`, `test_anonymisation_*` |
| Nom de la bibliothèque | 1 | `OUTPUT_NAME gulliver-anonymisation` → `gulliver-pseudalis`, donc `libgulliver-pseudalis.dylib` |

**Le dossier `docs/anonymisation/` reste** : il part à l'étape 6, avec le reste des documents.

### L'ordre, et ce qui se vérifie à chaque pas

1. **Le dossier du code** (`git mv gulliver/anonymisation gulliver/pseudalis`), puis les chemins qui le nomment :
   les quatre `#include "../anonymisation/…"` de `gulliver/host/`, le `add_subdirectory(anonymisation)` et les
   `${GULLIVER_PSEUDALIS_DIR}` de `gulliver/CMakeLists.txt`, les chemins des scripts de test, et le dossier de
   copie de la page (`bin/web/anonymisation`, qui garde son nom : c'est l'adresse servie, étape 3).
   *Vérifié par* : la configuration CMake passe, la construction finit.
2. **Les deux fichiers de `host/`** et leur `#include "anonymisation.h"`.
3. **Les six tests et les deux outils**, avec leurs cibles dans `CMakeLists.txt`.
4. **Les cibles et la bibliothèque** : les dix noms de cibles, `OUTPUT_NAME`, et le nom que
   `common/engine_loader.cpp` cherche par `dlopen` — le point le plus dangereux de l'étape, puisqu'un nom de
   fichier qui ne correspond plus laisse le service sans moteur, **sans erreur de compilation**.
5. **Les images**, et leurs références dans `web/index.html`, `web/docs/index.html` et le `README.md` du module.
6. **Le nom de la bibliothèque dans les documents** : CLAUDE.md, le mémo et le guide le citent comme chemin. Comme
   à l'étape 1, un chemin cité qui n'existe plus est un défaut immédiat, corrigé tout de suite ; la prose attend
   l'étape 6.

### Critères vérifiables

1. `cmake -U "PSEUDALIS_*" -U "pseudalis_*" -S gulliver -B build/macos-gulliver …` **reconfigure sans erreur** —
   la purge est obligatoire, l'étape 1 a montré que le cache garde les entrées de l'époque Pseudalis.
2. Construction sans erreur ni avertissement nouveau.
3. `build/macos-gulliver/bin/lib/libgulliver-pseudalis.dylib` **existe**, et `nm -u` sur elle ne montre aucun
   symbole indéfini de plus qu'au 3 décembre (critère repris du plan du chantier).
4. Les six tests, sous leurs **nouveaux** noms (`test_pseudalis_*`), au vert.
5. **Test complet de Gulliver : 0 échec.** C'est le seul contrôle qui prouve que le service trouve encore son
   moteur par `dlopen` — rien dans la compilation ne le dirait.
6. `bash gulliver/tools/page_test/page_test.sh` : code 0. C'est le seul contrôle qui prouve que la page trouve
   encore ses images.
7. `git status` ne montre **aucun fichier supprimé puis recréé** : tous les déplacements par `git mv`, pour que
   l'historique de chaque fichier survive.

### Ce qui pourrait casser ailleurs

- **Le moteur chargé par `dlopen`** : le nom est une chaîne, pas un symbole. Critère 5.
- **Les images de la page** : référencées par du HTML et un manifeste, que rien ne compile. Critère 6.
- **Les scripts de test** nomment des chemins (`gulliver/anonymisation/tools/test_macos.sh`) et des programmes
  (`test_anonymisation_host`). Un script qui ne trouve pas son binaire peut **sauter** l'étape au lieu
  d'échouer : à relire à la main, le compte d'étapes du test complet doit rester 41 pour le module.
- **Le cache CMake**, deux fois : les vieilles entrées `PSEUDALIS_*` (critère 1) et les cibles disparues, dont
  Ninja garde les règles. Une reconfiguration propre suffit ; si Ninja se plaint d'une cible inconnue, le dossier
  de build se refait.
- **`macos/site-docs/sommaire.json`** et les scripts de `macos/` peuvent nommer des chemins du module : à relever
  avant de commiter.

### Première relecture

- **Ajouté** : le critère 7, tous les déplacements par `git mv`. Le premier jet disait « renommer les fichiers »
  sans dire comment ; un `mv` suivi d'un `git add` ferait perdre l'historique de dix-huit fichiers, et c'est
  irrattrapable après coup.
- **Ajouté** : le pas 4 isolé pour la bibliothèque, avec sa mise en garde. Le premier jet le mêlait aux cibles ;
  c'est pourtant le seul endroit de l'étape où une erreur **ne se voit pas à la compilation**.
- **Retiré** : `docs/anonymisation/` du relevé. Il appartient à l'étape 6, et le déplacer ici aurait mêlé deux
  étapes dont l'une attend la règle de tri du nom commun.

### Deuxième relecture

- **Ajouté** : le pas 6, les chemins cités dans les documents, avec la même raison qu'à l'étape 1 — un chemin
  cité qui n'existe plus est un défaut immédiat, et le découpage ne justifie pas de laisser une commande fausse
  une étape durant.
- **Ajouté** : le critère 6, le banc de la page. Sans lui, rien ne dirait que les images renommées sont encore
  trouvées : le test complet de Gulliver ne regarde pas les images de l'interface.
- **Changé** : la place du dossier de copie `bin/web/anonymisation`. Le premier jet le renommait avec le reste ;
  c'est **l'adresse servie** qui le fixe, donc l'étape 3. Le renommer ici aurait cassé la page sans que rien ne
  l'explique.
- **Ajouté** : l'avertissement sur les scripts qui **sautent** une étape au lieu d'échouer. C'est le défaut le
  plus traître de cette étape : un test complet « au vert » qui n'aurait rien vérifié. D'où le compte d'étapes à
  relire.

### Troisième relecture

- **Ajouté** : `macos/site-docs/sommaire.json` et les scripts de `macos/`. Le relevé ne couvrait que `gulliver/`
  et les documents ; or le carnet servi par Gulliver nomme les documents du module par leur chemin.
- **Changé** : le critère 3. Le premier jet demandait « la bibliothèque existe » ; l'existence ne dit rien d'un
  symbole manquant, qui ne se verrait qu'au chargement. `nm -u` comparé à l'état du 3 décembre est le contrôle
  que le plan du chantier prévoyait, et il revient ici.
- **Retiré** : une étape « renommer aussi les cibles de `cloudflare/` ». Vérifié : `cloudflare/` ne nomme que des
  **routes**, qui sont l'étape 3. Rien à y faire ici.

---

## Plan opérationnel de l'étape 3 — les routes, les en-têtes et la page (2026-12-08)

Le plan du chantier dit de l'étape 3 : « les routes, en-têtes et la page (`/anonymisation/` → `/pseudalis/`,
`X-Anonymisation-*`, sélecteur, `web/openapi.json` des deux côtés) ». Voici le détail. C'est l'étape **la plus
visible de l'extérieur** des sept : tout ce qu'elle touche est une adresse, un en-tête, un champ de l'interface ou
un mot affiché. Son risque n'est pas de compiler faux — rien ici ne se compile, pour l'essentiel — mais de laisser
**les deux moitiés d'un même contrat** en désaccord : l'adresse servie et le dossier qui la nourrit, la route et
son classement par la passerelle, l'en-tête écrit et l'en-tête lu.

### Ce que l'étape 3 touche

| Catégorie | Où | Action |
|---|---|---|
| Préfixe des routes du module | `host/pseudalis.cpp:86` (un seul point) | `/anonymisation` → `/pseudalis` |
| Dossier qui nourrit cette adresse | `gulliver/CMakeLists.txt:208` → `bin/web/anonymisation` | → `bin/web/pseudalis` |
| Route d'état de Gulliver | `host/server.cpp:2509` `GET /gulliver/v1/anonymisation` | → `/gulliver/v1/pseudalis` |
| Classement par la passerelle | `cloudflare/lib/routes.js:32,45` et son test | les deux routes |
| Champ JSON de l'interface | `service.cpp:1114`, `server.cpp:2979` `r["anonymisation"]` | → `r["pseudalis"]` |
| Code d'erreur de l'interface | `host/pseudalis.cpp:217` `anonymisation_unavailable` | → `pseudalis_unavailable` |
| Raison renvoyée par l'interface | `host/pseudonyms.cpp:27` `"Anonymisation is not opened…"` | → `"Pseudalis is not opened…"` |
| En-têtes HTTP | `pseudalis/host/server.cpp:132-142` et ses lecteurs | `X-Anonymisation-*` → `X-Pseudalis-*` |
| Noms de fichiers produits | `drive_folders.cpp` `.anonymisation-`, `app.js:751` `anonymisation-key-` | → `.pseudalis-`, `pseudalis-key-` |
| Nom affiché, sélecteur, titres | `pseudalis/web/index.html`, `web/js/layout.js`… | « Anonymisation » → « Pseudalis » |
| Les deux `openapi.json` | 12 occurrences chez Gulliver, 7 chez le module | les descriptions suivent |

**Laissé aux étapes suivantes** : les sels et le marqueur des PDF (étape 4) ; le dossier de données
`anonymisation/` sous `GULLIVER_HOME`, et avec lui le message de journal `service.cpp:517`
(« anonymisation: open, data in … ») qui le nomme, pour que le message et le dossier restent d'accord (étape 5) ;
`docs/anonymisation/` et les 46 occurrences du README du module (étape 6).

**Laissé définitivement** : le mot comme nom commun, et il est ici **majoritaire** — les textes de l'application
(`i18n.js` du module : « l'anonymisation ne traite pas les fichiers de ce type », « la base de données de
l'anonymisation »), les messages de Gulliver (« pseudonymisé par l'anonymisation »), les noms des fichiers du
moteur venus de dlib (`document_anonymizer.h`, `ooxml_anonymizer.h`, `pdf_anonymizer.h`) et leurs commentaires.

### L'ordre, et pourquoi il est celui-là

Six groupes, une construction après chacun. L'ordre va du contrat **le plus couplé** au plus isolé, pour qu'une
moitié oubliée se voie tout de suite.

1. **L'adresse servie et le dossier qui la nourrit, ensemble.** Le dossier web est monté à la racine
   (`server.cpp:5304`, `set_mount_point("/", web)`) : c'est le nom du dossier `bin/web/<nom>` qui **fait**
   l'adresse `/<nom>/`. Les séparer donnerait un 404 ou une page servie sous deux adresses. Avec eux : les trois
   tests de chemin de la page du module (`session.js:11`, `nav.js:55,63`), sans quoi la page se croirait hors de
   Gulliver, et le lien du sélecteur (`layout.js:250`). Et la **suppression explicite** de l'ancien
   `build/macos-gulliver/bin/web/anonymisation`, qu'aucune construction n'enlève : laissé là, il servirait encore
   l'ancienne adresse et le test passerait au vert sans rien prouver — la leçon de la `dylib` de l'étape 2.
2. **La route d'état de Gulliver et son classement par la passerelle.** `GET /gulliver/v1/anonymisation` est
   décrite dans `web/openapi.json`, lue par deux pages, et **classée** par `cloudflare/lib/routes.js`. Le
   classement est le point sensible de toute l'étape : une route absente de la liste des routes d'interface n'est
   pas refusée par défaut, elle est prise pour **un fichier de la page** — donc servie depuis l'extérieur.
3. **Le code d'erreur et la raison renvoyés par l'interface** (`anonymisation_unavailable`, « Anonymisation is not
   opened in this service »), avec leur lecteur dans le test complet et la clé de traduction de `service.js:409`.
4. **Les en-têtes HTTP**, avec leurs trois lecteurs : l'outil `pseudalis_essai`, le test du module (14 emplois) et
   l'`Access-Control-Expose-Headers`. Un en-tête exposé dans cette liste mais renommé ailleurs serait invisible du
   navigateur.
5. **Les noms de fichiers produits** : le préfixe des fichiers temporaires du lecteur et le nom du fichier de clé
   exporté par la page.
6. **Le nom affiché**, partout où il nomme le module, et les descriptions des deux `openapi.json`.

### Critères vérifiables

1. Construction **sans erreur ni avertissement nouveau** (`-- -k 0`), après chaque groupe.
2. `build/macos-gulliver/tests/test_openapi gulliver` : tous contrôles passés — il vérifie que chaque route
   installée a sa description et réciproquement, donc il **attrape** une route renommée d'un seul côté.
3. `node --test cloudflare/test/` : chaque route classée, permise ou refusée, **y compris `/pseudalis`**, et
   `/pseudalisx` toujours non classé (le test de l'étape d'avant portait sur `/anonymisationx`).
4. Les six tests du module au vert.
5. `GULLIVER_TEST_PORT=18473 bash gulliver/tools/test_macos_copie.sh` : 0 échec, et **ses 41 étapes de module**
   présentes — le compte est le seul garde-fou contre un script qui saute une étape au lieu d'échouer.
6. `bash gulliver/tools/page_test/page_test.sh` : code 0 — la page du module charge ses scripts et le sélecteur
   trouve son lien.
7. `grep -rn '/anonymisation\|X-Anonymisation' --exclude-dir=build` ne rend plus que des mentions historiques
   (notes de version, journal, blog) et les documents de l'étape 6.

### Ce qui pourrait casser ailleurs

- **La passerelle, et c'est un trou de sécurité, pas une régression d'affichage.** `isApiPath` refuse tout ce
  qu'elle reconnaît comme interface ; `/pseudalis` oublié dans cette fonction serait traité comme un fichier de
  la page et donc **servi depuis Internet**, page et routes `v1` comprises. Critère 3.
- **L'adresse et le dossier.** Vus plus haut : ils ne se séparent pas.
- **`compare(0, 15, ".anonymisation-")`** dans `drive_folders.cpp` : la longueur est écrite **en dur**.
  `.pseudalis-` fait onze caractères, pas quinze : remplacer la chaîne sans toucher au nombre donnerait un filtre
  qui ne reconnaît plus jamais un fichier temporaire — et un fichier en cours d'écriture passerait pour un
  document à anonymiser. Le nombre disparaît : `starts_with` (C++23) dit la même chose sans le compter.
- **Le cache CMake** garde les entrées de l'ancien nom (piège rencontré aux étapes 1 et 2) : purge par
  `cmake -U` au premier échec de configuration.
- **Le thème choisi dans la page du module** est rangé sous la clé `anonymisation.theme` du navigateur. La
  renommer **oublie le choix** de l'humain, qui repart à « auto ». C'est un clic à refaire, pas une donnée perdue ;
  à dire dans les notes de version.
- **`test_openapi` ne lit pas les descriptions.** Il apparie les routes et leurs entrées ; une description qui
  cite encore `X-Anonymisation-Report` passerait au vert. Les quinze descriptions concernées se relisent à la
  main, une par une.

### Première relecture

- **Ajouté** : la suppression explicite de `bin/web/anonymisation` dans le dossier de build. Le premier jet comptait
  sur la construction pour faire le ménage ; elle ne le fait pas, et le test aurait pu passer en servant l'ancienne
  copie — exactement ce qui a failli arriver à l'étape 2 avec la `dylib`.
- **Ajouté** : les trois tests de chemin de la page du module au groupe 1, avec l'adresse. Le premier jet les
  plaçait dans le groupe « page » (le sixième) : entre les deux, la page du module se serait crue servie hors de
  Gulliver et aurait caché son sélecteur, sans qu'aucun test ne le dise.
- **Retiré** : le renommage des textes de `i18n.js` du module. Ils emploient le mot comme nom commun, dix-huit fois
  sur vingt ; les renommer écrirait « Pseudalis ne traite pas les fichiers de ce type ».

### Deuxième relecture

- **Ajouté** : le champ JSON `"anonymisation"` des réponses de l'interface (`service.cpp:1114`,
  `server.cpp:2979`), son lecteur `info.anonymisation` dans `service.js:485` et ses deux descriptions d'openapi. Le
  premier jet ne parlait que des *chemins* et des *en-têtes* : un champ de réponse est tout autant le contrat de
  l'interface, et je l'aurais laissé.
- **Ajouté** : la raison `"Anonymisation is not opened in this service"`, valeur rendue par l'interface dans
  `reason`, que l'étape 1 avait laissée en renommant seulement la constante qui la porte. Avec elle, la clé de
  traduction de la page, qui est cette chaîne **mot pour mot** : changer l'une sans l'autre afficherait la phrase
  anglaise à l'écran.
- **Ajouté** : le point sur `compare(0, 15, …)`. Je l'avais vu en relevant et pas écrit ; c'est le seul endroit de
  l'étape où un renommage mécaniquement correct donne un programme faux.

### Troisième relecture

- **Changé** : l'ordre des groupes 2 et 3. Le classement par la passerelle était en dernier, avec les tests ; il
  remonte avec la route qu'il classe, parce qu'une route renommée et non classée est **ouverte sur Internet** entre
  les deux commits, et que ces deux lignes-là ne doivent jamais être séparées, même une heure.
- **Changé** : le critère 3 nomme maintenant `/pseudalisx`. Le test actuel vérifie que `/anonymisationx` n'est
  **pas** classé — un contrôle du préfixe, qui perdrait son sens si on renommait la route en gardant l'ancien
  contre-exemple.
- **Retiré** : « renommer `X-Anonymisation-Admin` dans le README du module ». Le README est l'étape 6. Et surtout,
  en relevant, cet en-tête **n'est plus lu par personne** : aucun `get_header_value` ne le nomme depuis la fusion,
  où les routes d'administration sont passées sous le contrôle de Gulliver. Le test l'envoie dans le vide. Il est
  renommé comme les autres par cohérence, et le fait est noté au journal — mais ce n'est pas une correction, et
  l'étape ne s'en charge pas.
- **Ajouté** : une trouvaille du relevé, à corriger ici parce qu'elle est dans la page de l'interface du module :
  `pseudalis/web/docs/init.js:42,92` annonce le certificat sous le nom `certificates/anonymisation-authority.crt`,
  **qui n'existe pas** — le fichier écrit par `certificates.cpp:537` s'appelle `gulliver-authority.crt` depuis la
  fusion. La page de l'interface donne donc à l'utilisateur un chemin faux. Corrigé au groupe 6.

---

## Plan opérationnel de l'étape 4 — les sels, les signatures et les marques (2026-12-08)

Le plan du chantier dit de l'étape 4 : « Les sels et signatures, qui reprennent leur ancienne forme
(`"Pseudalis key derivation 1"`, `"pseudalis.pictures"`, `PSDV1`) puisque rien n'est chiffré. » Le relevé montre
que c'est **beaucoup plus** que trois valeurs : **vingt-sept emplacements**, dont les marques que le moteur écrit
dans les documents qu'il produit (catalogue PDF, polices, propriétés Office, relation OOXML) et deux textes de
dérivation de clé que la note de version 8.1.0 mentionne et que mon premier relevé avait manqués.

### Deux décisions de conception, tranchées ici

**Décision A — les valeurs qui portaient « Pseudalis » reprennent leur forme exacte.** Ce sont
`"Pseudalis key derivation 1"` (sel de dérivation), `"PSDK1"` (clé maîtresse), `"PSDV1"` (coffre) et
`"pseudalis.pictures"` (identifiant des images). Le retour est littéral : même chaîne, au caractère près.

**Décision B — les valeurs qui portaient « dlib » ne reviennent pas à « dlib ».** `"dlib.privacy.v1|"`,
`"dlib.privacy.passphrase.v1"`, `"dlib.privacy.fingerprint"`, `/DlibPrivacy`, `/DlibPrivacyLayout`, `/DlF`,
`/DlA`, `dlib.privacy…` et `rIdDlibPrivacy` **n'ont jamais porté le nom Pseudalis** : c'est la 8.1.0 qui les a
passés à « gulliver.anonymisation », et le chantier d'aujourd'hui retire le mot « anonymisation ». Revenir à
« dlib » nommerait une dépendance que le fork a **retirée du dépôt le 3 décembre**, et contredirait la décision
d'indépendance. Elles prennent donc la forme « pseudalis » : `"pseudalis.v1|"`,
`"pseudalis.passphrase.v1"`, `"pseudalis.fingerprint"`, `/Pseudalis`, `/PseudalisLayout`, `/PsdF`, `/PsdA`,
`"pseudalis"` / `"pseudalis.sheetN"` / `"pseudalis.created"`, `rIdPseudalis`. Raison écrite ici parce que c'est un
choix, non une restitution.

### Décision C — la compatibilité de lecture, qui n'était pas dans le plan du chantier

Le plan disait « puisque rien n'est chiffré », donc tout pouvait casser. **C'est faux sur un point précis** :
`load_master_key` n'accepte **qu'une** signature, et le dossier de l'humain contient une clé maîtresse écrite sous
`GANK1`. Changer la signature sans rien d'autre ferait répondre « cannot be read » au prochain démarrage : le
module ne s'ouvrirait plus, et il faudrait aller supprimer un fichier à la main. Donc :

| Donnée | En lecture | En écriture |
|---|---|---|
| Clé maîtresse | `PSDK1` **ou** `GANK1` ; relue sous l'ancienne, elle est **réécrite** sous la nouvelle | `PSDK1` |
| Blob scellé du coffre | `PSDV1` **ou** `GANV1` | `PSDV1` (le format scellé n'est plus écrit) |
| Catalogue PDF | `/Pseudalis` **ou** `/GulliverAnonymisation`, idem `…Layout` | `/Pseudalis`, `/PseudalisLayout` |
| Marques OOXML | préfixe `pseudalis` **ou** `gulliver.anonymisation` | `pseudalis…` |

Les noms de l'époque dlib (`/DlibPrivacy`, `dlib.privacy…`) **ne sont pas relus** : la 8.1.0 a déjà assumé cette
rupture, et ses notes la disent. Ne pas inventer une dette que le projet a déjà soldée.

**Ce qui n'a aucune compatibilité possible, et c'est assumé** : les sels de dérivation. Un pseudonyme, une clé de
chiffrement de balise et un identifiant d'image calculés avec les sels du 3 décembre ne se retrouvent pas. Le
contrôle du 2026-12-06 reste valable : les dix tables, le coffre et le lecteur sont **vides**. À dire dans les
notes de version.

### Les six groupes, et le piège commun à quatre d'entre eux

1. **Les signatures de format**, avec leur lecture des deux noms (`keys.cpp`, `vault.cpp`, `vault.h`, et
   `test_pseudalis_host.cpp` qui fabrique un blob scellé à la main).
2. **Le sel de dérivation des clés** (`keys.cpp`), et le même sel recopié dans `test_pseudalis_crypto.cpp`, qui
   vérifie que `derive_keys` dérive bien ce qu'il annonce : les deux doivent changer ensemble, sinon le test
   échoue — et c'est **voulu**, c'est lui qui prouve que le sel est bien celui qui sert.
3. **Les trois sels du moteur** : images (`engine.cpp`), pseudonymes et passphrase, empreinte de clé
   (`pseudonymizer.h`).
4. **Les marques des documents Office** (`ooxml_anonymizer.h`, onze emplacements) : propriétés personnalisées,
   marque des dates décalées, marque par feuille renommée, marque de création, et la relation `rIdPseudalis`.
5. **Les marques des PDF** (`pdf_rewrite.h`, `pdf_text.h`) : catalogue, marqueur de mise en page, noms des
   polices `/PsdF…` et des ressources `/PsdA…`.
6. **La référence du juge**, refaite, et son dossier `build/anonymisation-juge` renommé `build/pseudalis-juge`.

**Le piège, quatre fois** : `ooxml_anonymizer.h` compare les préfixes avec des **longueurs écrites en dur** —
`compare(0, 22, "gulliver.anonymisation")` et `compare(0, 28, "gulliver.anonymisation.sheet")`. « pseudalis » fait
neuf caractères et « pseudalis.sheet » quinze : remplacer la chaîne sans toucher au nombre donnerait un code qui
**ne reconnaît plus jamais sa propre marque**, sans erreur de compilation. C'est exactement le défaut trouvé à
l'étape 3 dans `drive_folders.cpp`. Les quatre comparaisons deviennent deux petites fonctions du fichier, qui
acceptent les deux préfixes : le nombre disparaît, et la compatibilité de lecture arrive au même endroit.

### Critères vérifiables

1. Construction sans erreur ni avertissement, après chaque groupe.
2. **Le juge doit montrer des différences sur tout le corpus** entre le moteur d'avant et celui d'après. C'est un
   critère **inversé**, et c'est le bon : un sel qui entre dans le calcul **doit** changer les sorties. S'il n'en
   changeait aucune, le sel serait mort — un défaut, pas une réussite. La commande et le compte sont notés.
3. `test_pseudalis_crypto <dossier des clés>` au vert avec le sel mis à jour : il dérive les clés à la main et les
   compare à `derive_keys`.
4. Les six tests du module au vert, `test_pseudalis_modeles` et `test_pseudalis_outils` compris : ces deux-là
   gardent les empreintes des résultats de dlib et **ne doivent pas bouger** — aucun sel n'entre dans les outils
   de calcul ni dans les modèles. S'ils bougeaient, le changement aurait débordé.
5. Le test complet du module (41 étapes) : il protège et restaure des documents Word, Excel, PowerPoint, PDF,
   textes et archives de bout en bout. C'est lui qui prouve que l'écriture et la lecture des marques se répondent
   **après** le changement.
6. Une **nouvelle référence** du juge est posée, pour que les chantiers suivants aient un point de comparaison.

### Ce qui pourrait casser ailleurs

- **Le service de l'humain refusant d'ouvrir le module** : traité par la décision C. Sans elle, c'est la
  conséquence la plus visible de l'étape, et la seule qui demanderait une intervention à la main.
- **Les quatre longueurs en dur**, vues plus haut.
- **Les noms de police du PDF** : `/PsdF12` est écrit à un endroit et déclaré à un autre (`pdf_rewrite.h:1177` et
  `:1178`), et les noms `/PsdA…` sont construits dans une boucle. Un seul oublié donne un PDF dont une ressource
  est nommée sans être déclarée — un fichier qui s'ouvre mal, ce qu'aucune compilation ne dit. Le test complet
  produit et relit un PDF : c'est lui qui l'attrape.
- **La relation OOXML** `rIdPseudalis` est écrite puis **retrouvée par son texte exact** quelques lignes plus
  bas : les deux chaînes doivent être identiques.
- **Le juge appelle son corpus et sa référence par des chemins** `build/anonymisation-juge/…`, cités dans son
  script et dans le guide : les renommer sans renommer le dossier déjà sur le disque donnerait un juge qui ne
  trouve rien et un code de sortie 2, à ne pas confondre avec « 0 différence ».

### Première relecture

- **Ajouté** : toute la décision C. Le premier jet reprenait « rien n'est chiffré, donc rien à ménager » du plan du
  chantier, sans vérifier que `load_master_key` n'accepte qu'une signature. Il aurait cassé l'ouverture du module
  chez l'humain, et je l'aurais découvert à son prochain démarrage, pas au mien.
- **Ajouté** : le critère 2 **inversé**. Le plan du chantier annonçait « le juge donne 0 différence contre une
  référence refaite », ce qui ne prouve rien : si on refait la référence après le changement, elle contient le
  changement. Ce qui prouve quelque chose, c'est que le juge voie des différences **partout** avant/après.
- **Retiré** : le renommage de `produced_by_gulliver` et `rewritten_by_gulliver`, deux champs du code que j'avais
  mis dans la liste en les voyant à côté des marqueurs. Ils ne contiennent pas le mot à retirer, et « Gulliver »
  n'est pas en cause : le module fait partie de Gulliver.

### Deuxième relecture

- **Ajouté** : le critère 4, et la raison qui le rend intéressant. `test_pseudalis_modeles` et
  `test_pseudalis_outils` gardent les empreintes des résultats de dlib ; ils ne **doivent pas** bouger. Les citer
  comme « au vert » ne suffisait pas : ce sont des témoins de non-débordement, et c'est à ce titre qu'ils comptent.
- **Ajouté** : les marques OOXML à la lecture des deux préfixes. Le premier jet n'y mettait la compatibilité que
  pour le PDF, « parce que c'est le format le plus courant » — un raisonnement de confort. Un document Excel
  re-protégé verrait ses feuilles renommées deux fois et ses dates décalées deux fois ; et la compatibilité arrive
  **au même endroit** que la suppression des longueurs en dur, donc elle ne coûte presque rien.
- **Changé** : l'ordre. Les signatures passaient en dernier, « parce qu'elles touchent aux données » ; elles
  passent en premier, justement pour cela : si la compatibilité de lecture est fausse, tout le reste est à refaire,
  et autant le savoir au premier groupe.

### Troisième relecture

- **Changé** : la décision B est **écrite comme une décision**, avec sa raison, et non glissée dans un tableau de
  correspondances. C'est le seul endroit du chantier où le fork **choisit** un nom au lieu d'en restituer un, et
  la session qui reprendra doit pouvoir le contester.
- **Retiré** : la relecture des anciens noms de l'époque dlib (`/DlibPrivacy`, `dlib.privacy…`). Le premier jet les
  gardait « par prudence ». Mais la 8.1.0 a assumé cette rupture et ses notes la disent : relire ces noms
  reviendrait à rouvrir une dette soldée, et à porter deux compatibilités là où une suffit.
- **Ajouté** : le dernier point de « ce qui pourrait casser » — le code de sortie **2** du juge, qui veut dire
  « erreur d'usage ou de chargement » et non « aucune différence ». Un juge qui ne trouve pas son corpus rend 2,
  et un 2 lu trop vite ressemble à deux différences.

---

## Plan opérationnel de l'étape 5 — le dossier de données (2026-12-08)

Le plan du chantier dit de l'étape 5 : « `anonymisation/` sous `GULLIVER_HOME` redevient `pseudalis/`. **Le
service de l'humain tourne** : il faut l'arrêter, renommer, relancer — donc avec son accord, et pas pendant qu'il
s'en sert. »

### La décision qui change la nature de l'étape

**Le dossier se migre tout seul, au démarrage, et l'étape ne demande donc plus ni arrêt ni intervention.** Le
plan réservait l'étape à l'accord de l'humain pour **une seule raison** : il fallait arrêter son service, renommer
à la main, relancer. Une migration au démarrage supprime ce besoin, et c'est exactement ce que la décision C de
l'étape 4 a fait pour la clé maîtresse — vérifié sur la vraie donnée le même jour.

Elle est gardée par trois conditions, dans cet ordre, **avant** toute ouverture et donc avant toute prise de
verrou :

1. le nouveau dossier `pseudalis/` **n'existe pas** ;
2. l'ancien dossier `anonymisation/` **existe** ;
3. le renommage réussit — sinon rien n'est touché, l'ancien dossier est ouvert tel quel, et le journal le dit.

Un `rename` sur un même volume est atomique : il n'y a pas d'état intermédiaire où la moitié du dossier serait
d'un côté. Et un service d'essai, dont le dossier de données ne contient ni l'un ni l'autre, ne migre jamais rien.

**La base de données se renomme avec lui**, et c'est le point à ne pas manquer : `db/anonymisation.db` devient
`db/pseudalis.db`. Sans cela, le service ouvrirait une base **neuve** à côté de l'ancienne, et tout ce que
l'ancienne contient serait invisible — aujourd'hui rien (contrôle du 2026-12-06 : dix tables vides), mais le code
doit être juste, pas seulement suffisant pour un dossier vide.

### Ce que l'étape touche

| Quoi | Où |
|---|---|
| Le dossier de données | `pseudalis/common/commun.h` : `data_dir()` |
| Le nom de la base | `pseudalis/host/service.cpp`, et le commentaire de `host/store.h` |
| La migration | `host/pseudalis.cpp`, juste avant le test d'existence |
| Le message de journal qui nomme le dossier | `host/service.cpp` (« anonymisation: open, data in … ») |
| Le message « pas de dossier » | `host/pseudalis.cpp` |
| Les deux scripts de test | `tools/test_macos.sh` (étape « pseudalis closed »), `pseudalis/tools/test_macos.sh` |
| Le nom de la base dans un test | `tests/test_pseudalis_host.cpp` |
| Le dossier sur ce Mac | `build/gulliver-home/anonymisation` → migré au premier démarrage |

### Critères vérifiables

1. Construction sans erreur ni avertissement.
2. **La migration est éprouvée par un test, pas par la confiance** : un dossier d'essai contenant
   `anonymisation/db/anonymisation.db` est migré, et le service y retrouve ce que la base contenait.
3. Le test complet (41 étapes du module) : son service d'essai crée `pseudalis/` et travaille dedans.
4. L'étape « pseudalis closed » du test de Gulliver : sans dossier, le module reste fermé et **aucun dossier
   n'est créé** — c'est ce que vérifie sa deuxième ligne, et elle doit porter le nouveau nom.
5. Le dossier de ce Mac est migré, sa clé maîtresse et ses réglages retrouvés.

### Ce qui pourrait casser ailleurs

- **La base laissée en arrière**, vue plus haut : le défaut le plus coûteux de l'étape, et le plus silencieux.
- **Un dossier à moitié migré** si le renommage échouait à mi-chemin : impossible avec `rename`, qui est atomique
  sur un même volume. Si `GULLIVER_HOME` était un montage où le dossier et sa cible sont sur deux volumes,
  `rename` échouerait **sans rien faire** : le cas est traité par la troisième condition.
- **Deux services qui démarrent ensemble** : le premier renomme, le second ne trouve plus `anonymisation/` mais
  trouve `pseudalis/`, l'ouvre, et le verrou tranche comme avant.
- **Le message « no folder … »** est lu **mot pour mot** par le test complet : les deux changent ensemble.
- **Un retour en arrière** : un binaire d'avant aujourd'hui chercherait `anonymisation/` et ne trouverait plus
  rien — il dirait « no folder », sans rien casser. À dire dans les notes de version.

### Première relecture

- **Ajouté** : le renommage de la base. Le premier jet ne renommait que le dossier, et le service aurait ouvert
  une base neuve dans un dossier plein — le genre de défaut qui ne casse rien aujourd'hui, parce que la base est
  vide, et qui aurait fait perdre des données le jour où elle ne l'est plus.
- **Ajouté** : le critère 2, un vrai test de la migration. Sans lui, la migration n'aurait été « vérifiée » que
  par le dossier de ce Mac, qui est vide : un test sur une base contenant quelque chose est le seul moyen de
  savoir que le renommage emporte bien son contenu.
- **Retiré** : « demander son accord avant de renommer le dossier du Mac ». La migration le fait au démarrage ; il
  n'y a plus rien à demander, et l'étape ne touche plus à son service en marche.

### Deuxième relecture

- **Ajouté** : le cas des deux volumes, où `rename` échoue sans rien faire. Le premier jet traitait l'échec comme
  improbable ; il est au contraire le seul cas où la troisième condition sert vraiment, et il faut que l'ancien
  dossier reste ouvrable.
- **Changé** : la place de la migration. Elle était après le test d'existence (« si le dossier n'existe pas,
  essayer de migrer ») ; elle passe **avant**, parce que la condition à tester est l'existence du **nouveau**
  dossier, pas de l'ancien, et que l'ordre inverse se lit mal.
- **Ajouté** : la phrase sur le service d'essai, pour que la session suivante n'ait pas à vérifier elle-même
  qu'une migration ne peut pas lui tomber dessus.

### Troisième relecture

- **Ajouté** : le mot « atomique » est justifié (même volume), au lieu d'être affirmé. Un lecteur qui déplace
  `GULLIVER_HOME` sur un disque externe doit pouvoir savoir à quoi s'attendre.
- **Changé** : le critère 5 ne dit plus « le dossier est renommé » mais « sa clé maîtresse et ses réglages sont
  retrouvés ». Un dossier renommé dont le service ne lirait plus rien serait un échec décrit comme un succès.
- **Retiré** : une étape qui proposait de garder un lien symbolique de l'ancien nom vers le nouveau, « pour la
  compatibilité ». C'est une fausse bonne idée : deux chemins vers le même dossier, deux verrous possibles, et
  rien ne lirait plus jamais l'ancien nom de toute façon.

---

## Plan opérationnel de l'étape 6 — les documents et les commentaires (2026-12-08)

Le plan du chantier dit de l'étape 6 : « `docs/pseudalis/` → `docs/pseudalis/`, guide, notes pour l'auteur,
différences, manuel, mémo, ANSSI, CLAUDE.md, sommaire du carnet, Readme. En appliquant la règle de tri : le nom
commun reste. » Les étapes 1 à 5 ont déjà corrigé **tout ce qui était une commande, un chemin de code, une
adresse ou un libellé d'interface** dans ces documents, parce qu'une doc fausse est un défaut au même titre qu'un
test qui mente. Il reste donc la **prose**, le **dossier** `docs/pseudalis/`, et une zone que le plan du
chantier ne nommait pas : les **commentaires du code**.

### L'ampleur, mesurée

| Zone | Occurrences | Sort |
|---|---|---|
| Commentaires du code (`*.h`, `*.cpp`) | 186 | prose à trier, dont ~56 chemins `docs/pseudalis/fusion-plan.md` |
| `gulliver/pseudalis/README.md` | 46 | prose à trier |
| `docs/` hors le dossier du module | 45 | prose à trier |
| `docs/pseudalis/` (5 fichiers) | 25 | dossier renommé, prose à trier |
| `CLAUDE.md` | 18 | prose à trier, section « La documentation de Pseudalis » |
| `macos/` (sommaire du carnet, README) | 9 | chemins des documents |
| `blog/` | 12 | **ne bouge pas** : publié |

### Les cinq groupes

1. **Le dossier** : `docs/pseudalis/` → `docs/pseudalis/` par `git mv`, et **tous les chemins qui y mènent** —
   les ~56 en-têtes « Repris de dlib … docs/pseudalis/fusion-plan.md » du moteur, le sommaire du carnet
   (`macos/site-docs/sommaire.json`, qui liste les documents par leur chemin), `CLAUDE.md`, le mémo, le guide.
2. **Les commentaires du code**, là où le mot nomme le module. C'est le groupe le plus long et le plus ingrat :
   la règle de tri s'y applique phrase par phrase, et le genre suit (« Pseudalis est ouvert », pas « ouverte »).
3. **Les documents du fork** : `CLAUDE.md`, le mémo, le manuel, l'ANSSI, les deux tableaux de différences, le
   guide, la fiche du premier jour, le `Readme.md`.
4. **Le README du module**, document de l'original traduit en français par le fork.
5. **Ce qui ne bouge pas**, et il faut le dire pour que personne ne le « corrige » plus tard : le blog (publié,
   on ne le réécrit que pour une erreur de fait), les notes de version de 2.0.0 à 4.1.1 (closes), le journal des
   modifications, les documents de l'original où Pseudalis porte déjà ce nom, et **le mot comme nom commun**.

### Critères vérifiables

1. **Aucun lien mort** : chaque chemin `docs/…` cité dans un document du fork existe. Vérifié par une boucle sur
   les liens Markdown, pas à l'œil.
2. Le sommaire du carnet reste un JSON valide et chacun de ses chemins existe — c'est lui que la page `/carnet/`
   lit, et un chemin faux y donne un document introuvable sur le téléphone.
3. Test complet **0 échec**, son étape « service carnet » comprise : elle demande le sommaire au service.
4. Banc de la page **code 0** (scénario `docs`).
5. Construction sans erreur ni avertissement : les commentaires ne se compilent pas, mais un `sed` qui déborde
   d'un commentaire sur du code, oui.
6. `grep -rn "anonymisation"` ne laisse plus que ce que le groupe 5 énumère, et la liste est écrite au journal.

### Ce qui pourrait casser ailleurs

- **Le sommaire du carnet** : ses chemins sont des données, pas du code ; rien ne les vérifie à la compilation. Le
  critère 2 est là pour cela.
- **Un `sed` qui déborde** : plusieurs commentaires sont sur la même ligne que du code (fins de ligne `//`). Les
  remplacements se font phrase par phrase, avec un compte attendu, comme aux étapes précédentes.
- **Le genre et les articles** : « l'anonymisation est ouverte » devient « Pseudalis est ouvert ». Un remplacement
  mécanique laisserait partout des accords faux, dans des textes que l'humain lit.
- **Les liens vers le blog et les notes closes** : ils pointent vers des documents qui gardent leur nom. Les
  renommer casserait des liens vers l'histoire.

### Première relecture

- **Ajouté** : les commentaires du code, que le plan du chantier ne nommait pas. 186 occurrences : les laisser
  aurait fini le chantier avec un code qui parle d'« anonymisation » partout où il nomme Pseudalis — précisément
  ce que le chantier défait.
- **Ajouté** : le critère 2 sur le sommaire du carnet. C'est le seul fichier de l'étape dont une faute ne se voit
  ni à la compilation ni dans un test, mais sur le téléphone de l'humain.
- **Retiré** : le renommage du blog. Il est publié ; la règle du projet ne le laisse réécrire que pour une erreur
  de fait, et le nom qu'il employait à sa date n'en est pas une.

### Deuxième relecture

- **Ajouté** : le critère 1, vérifié par une boucle et non à l'œil. Un document du fork cite des dizaines de
  chemins ; renommer un dossier en laissant un lien derrière est l'erreur la plus facile de l'étape.
- **Ajouté** : le point sur le genre, qui mérite d'être un risque nommé et non une remarque de style. L'humain lit
  ces textes.
- **Changé** : l'ordre. Les commentaires du code venaient en dernier, « parce qu'ils ne cassent rien » ; ils
  passent en deuxième, juste après le dossier, parce que les ~56 chemins `docs/pseudalis/fusion-plan.md`
  **sont** dans ces commentaires : les séparer ferait passer deux fois sur les mêmes fichiers.

### Troisième relecture

- **Ajouté** : le groupe 5 est un groupe, et non une remarque en fin de plan. La faute probable de cette étape
  n'est pas d'en renommer trop peu mais trop : une liste explicite de ce qui garde son nom est ce qui protège
  l'histoire du projet.
- **Changé** : le critère 6 renvoie à une liste écrite au journal. « Ne laisse que ce qui est justifié » sans la
  liste n'est pas vérifiable par un relecteur : il faudrait me croire.
- **Retiré** : une étape qui proposait de renommer `docs/pseudalis/fusion-plan.md` en
  `docs/pseudalis/fusion-plan.md` **et** de réécrire son contenu pour qu'il parle de Pseudalis. Le plan de fusion
  décrit un travail **fait** en décembre, sous le nom qu'il portait alors : il suit son dossier, mais son contenu
  est de l'histoire, comme le journal.

---

## Plan de l'étape 7 sur 7 — la version, les notes de version, le blog

Dernière étape. Elle ne change aucun calcul : elle date le chantier, le raconte, et ramasse ce que les six
premières ont laissé tomber. Relu trois fois ; ce que chaque passe a changé est dit à la fin.

### A. Les résidus des étapes 1 à 6 (avant le numéro de version, pour que la version livrée soit propre)

Le relevé a été fait par `grep -rn "ex-Pseudalis\|Pseudalis (ex" --include=*.md --include=*.h` et par la relecture
des 21 fichiers où le mot « anonymisation » subsiste hors de `logs/` et de `blog/`.

1. **Cinq parenthèses devenues absurdes.** Avant l'étape 6, cinq phrases disaient « l'anonymisation
   (ex-Pseudalis) » ; mon remplacement a réécrit le premier mot et laissé la parenthèse, qui dit maintenant
   « Pseudalis (ex-Pseudalis) ». À reformuler, chacune selon ce qu'elle veut dire :
   `docs/differences-mac-windows.md:10`, `docs/securite-anssi-pa-119.md:108` et `:149`,
   `docs/pseudalis/guide.md:3`, `gulliver/pseudalis/common/version.h:7`.
2. **Une phrase du même tonneau** : `docs/pseudalis/differences-mac-windows.md:5` annonce « dans le fork,
   Pseudalis est Pseudalis de Gulliver depuis la 8.0.0 ». Dire ce qui est vrai : il fait partie de Gulliver
   depuis la 7.46.2 et porte sa version depuis la 8.0.0.
3. **La dernière ligne de `blog/README.md`** : « clos à son épisode 8, quand il est devenu l'anonymisation de
   Gulliver ». Le fait est exact pour le 3 décembre, mais le sommaire est un document vivant, pas un épisode
   clos : il doit nommer le module par son nom. « clos à son épisode 8, quand il a été fusionné dans Gulliver ».
4. **Trois fois « Anonymisation » avec une majuscule, qui nomme le module** et que l'étape 6 n'a pas vues parce
   qu'elles sont en anglais, dans des messages de construction : `gulliver/CMakeLists.txt:209`
   (`COMMENT "Copying the page of Anonymisation"`), `gulliver/pseudalis/CMakeLists.txt:18`
   (`FATAL_ERROR "Anonymisation is part of the build of Gulliver"`),
   `gulliver/pseudalis/tools/juge_corpus.sh:5` (« que lit Anonymisation »).
5. **Ce qui reste et doit rester** (relu une à une) : `Readme.md:3` « son anonymisation de documents »,
   `docs/manuel-gulliver.md:56` « Pseudalis, l'anonymisation des documents »,
   `gulliver/host/pseudonyms.h:25` « le service d'anonymisation de l'ordinateur »,
   `gulliver/pseudalis/CMakeLists.txt:4`, `gulliver/pseudalis/tools/pseudalis_essai.cpp:10` « une réponse
   d'anonymisation » — tous noms communs ; et les mentions de compatibilité
   (`cloudflare/lib/routes.js:41`, `commun.h`, `pdf_text.h`, `ooxml_anonymizer.h`, `pseudalis.cpp`, les deux
   `test_macos.sh`, le mémo, le guide, l'ANSSI, `fusion-plan.md`, les notes de version closes), qui nomment la
   période 8.0.0 à 8.11.2 et sans lesquelles le code ne saurait plus relire ce qu'il a écrit.

*Critère* : plus aucun « ex-Pseudalis », plus aucun « Anonymisation » majuscule hors mention historique ; la liste
du point 5 inchangée.

### B. Le numéro de version : **majeur**, 8.11.2 → 9.0.0

`build/macos-gulliver/tools/bump_version major`, qui touche `common/version.h`, le `project()` du
`CMakeLists.txt` et la version des deux `web/openapi.json` (celui de Gulliver et celui de Pseudalis, que la
construction compare au `version.h`).

Pourquoi majeur, et non mineur : la gestion sémantique réserve le majeur à une rupture, et il y en a cinq, toutes
visibles de l'extérieur du programme.

| Ce qui rompt | Avant (8.0.0 à 8.11.2) | Après (9.0.0) |
|---|---|---|
| Adresse de la page et de l'interface | `/anonymisation/`, `/anonymisation/v1/…` | `/pseudalis/`, `/pseudalis/v1/…` |
| En-têtes de réponse | `X-Anonymisation-Name`, `X-Anonymisation-Report` | `X-Pseudalis-*` |
| Champ d'état et code d'erreur | `"anonymisation"`, `anonymisation_unavailable` | `"pseudalis"`, `pseudalis_unavailable` |
| Dossier de données | `anonymisation/` sous `GULLIVER_HOME` | `pseudalis/`, migré au démarrage |
| Sels des pseudonymes | `"Gulliver anonymisation key derivation 1"`, `gulliver.anonymisation.v1\|` | `"Pseudalis key derivation 1"`, `pseudalis.v1\|` |

*Critère* : `common/version.h` dit `9.0.0`, la construction passe (c'est elle qui compare les deux descriptions
d'interface au numéro), et `tests/test_openapi gulliver` reste au vert.

### C. Les notes de version : une section `## 9.0.0`

En tête de `gulliver/web/changelog.md`, au ton professionnel qu'elles ont, avec les rubriques qui servent :
« Nom », « Accès et documents » (les adresses, les en-têtes, le champ d'état), « Données » (la migration du
dossier, la clé maîtresse relue sous ses deux marques, les marques des documents reconnues sous les deux noms),
« Sécurité », « Corrections » (le choix de thème de la page du module, oublié le 3 décembre ; le certificat
annoncé qui n'existait pas), et **ce qu'un utilisateur perd**, dit sans détour :

- un pseudonyme calculé entre le 3 et le 8 décembre n'est **pas** retrouvable depuis cette version, les sels
  ayant changé — vérifié sans conséquence ici, les dix tables de la base et le coffre étant vides ;
- un programme d'avant le 8 décembre, relancé sur le dossier migré, n'y trouverait plus ni le dossier
  `anonymisation/` ni une clé maîtresse qu'il sache lire : le retour en arrière se fait par le dossier, pas par
  le binaire.

*Critère* : la section porte le numéro de `version.h` ; aucun chiffre qui ne vienne du journal ou d'une sortie
réelle.

### D. Les documents vivants que le chantier date

1. `docs/differences-mac-windows.md` : une ligne dans la partie « Interface » pour le retour du nom (ce que fait
   l'original — le module s'appelle Pseudalis chez Cydral —, ce que fait le fork, pourquoi, gain « — », et
   « v. 9.0.0 ») ; et la ligne « Dernière mise à jour » passée à 9.0.0.
2. `docs/pseudalis/differences-mac-windows.md` : même ligne de date.
3. `docs/manuel-gulliver.md` : « Version décrite » à 9.0.0 — l'adresse de la page du module, que le manuel donne,
   a changé.
4. `docs/securite-anssi-pa-119.md` : « Version décrite » à 9.0.0 — les routes citées aux recommandations R4 et
   R23 ont changé.

*Critère* : aucune de ces quatre lignes ne cite un numéro inférieur à celui de `version.h`.

### E. L'épisode 88 du blog

`blog/88-le-nom-quon-avait-decroche.md`, et sa ligne au sommaire. Forme obligatoire : le titre
`# Dlib Transformer Extensions sur macOS, épisode 88 : …`, la ligne de citation « Repère de vitesse » (inchangée
depuis l'épisode 84 : rien ici ne touche un calcul), une ouverture qui renvoie à l'épisode 87, des sections `##`,
une partie « Pour les curieux » avec les commandes et les relevés, une fin « La suite ».

Ce que l'épisode doit dire, et dire franchement :

- **D'où venait l'erreur.** La demande du 3 décembre était de renommer *les variables* nommées pseudalis, temper
  et dlib *en gulliver*. Le module a été rebaptisé « l'anonymisation », et le nom étendu au dossier, aux routes,
  à la page, aux sels et au nom affiché. Personne ne l'avait demandé.
- **Le mot qui désignait deux choses** : « anonymisation » était à la fois le nom à retirer et le nom commun de
  ce que le module fait. Image : une entreprise de déménagement qui s'appellerait « Déménagement ».
- **Les longueurs écrites en dur** : `compare(0, 15, ".anonymisation-")`. Changer le texte sans le nombre donne
  un code aveugle à sa propre marque, et le compilateur ne dit rien. Image : l'étiquette changée sans changer la
  fente de la boîte.
- **Les deux moitiés d'un contrat** : l'adresse servie et le dossier qui la fabrique ; la route et son classement
  dans la passerelle d'Internet — une route oubliée là est prise pour un fichier de page et servie depuis
  l'extérieur. Celle-là n'est pas un défaut cosmétique.
- **Les 27 valeurs des marques de documents**, dont mon relevé n'avait vu que 6 ; retrouvées par une ligne des
  notes de version de la 8.1.0.
- **La clé chiffrée**, que le plan du chantier croyait sans enjeu : le module n'acceptait qu'une seule marque, et
  la clé du dossier réel portait l'autre.
- **La migration et les deux fichiers d'à côté** : SQLite en mode WAL laisse un `-shm` et un `-wal` ; renommer la
  base seule ouvre une base vide et emporte les dernières écritures. Trouvé en essayant sur une copie du vrai
  dossier, pas en relisant le code.
- **Ma propre faute** : `grep -rl` ne préfixe pas ses résultats par `./` sur cette machine, donc l'exclusion de
  `logs/` n'excluait rien, et une entrée du journal du 3 décembre s'est retrouvée à dire « `docs/pseudalis/` →
  `docs/pseudalis/` ».
- **Les trois erreurs du 3 décembre sur des choses qui décrivaient l'original** : chez Cydral, tout s'appelle
  toujours `pseudalis` ; le README du module avait été réécrit à tort.

*Critère* : le fichier figure au sommaire, commence par son titre et sa ligne de repère, et ne contient ni
adresse e-mail, ni chemin `/Users/`, ni clé.

### F. Le journal, la reprise

Une entrée en tête de `logs/journal-modifications.md` pour l'étape 7 et pour le chantier entier (les sept
commits, ce que chaque étape a trouvé) ; l'entrée de reprise qui clôt le chantier et dit ce qui vient après
(l'étape suivante de la feuille de route).

### G. L'ordre des vérifications

1. Les corrections de prose (A), puis `bump_version major` (B).
2. `cmake --build build/macos-gulliver -- -k 0` : la construction compare les descriptions d'interface au
   numéro ; c'est ici qu'un oubli du bump se voit.
3. `tests/test_openapi gulliver`, `node --test cloudflare/test/`, les six `test_pseudalis_*`.
4. Les notes de version, les documents, le blog, le journal, la reprise (C à F) : prose seule, rien à compiler.
5. `GULLIVER_TEST_PORT=18473 bash gulliver/tools/test_macos_copie.sh` (Gulliver et Pseudalis sur la même copie)
   et `bash gulliver/tools/page_test/page_test.sh`.
6. Le vérificateur du sommaire du carnet et celui des liens Markdown : le blog gagne un fichier.
7. Un commit, un push.

### Ce que les trois relectures ont changé

**Première passe — retirer.** J'avais prévu une entrée dans `docs/notes-pour-l-auteur.md` : retirée. Ce document
recense ce que le portage révèle **sur le code de l'original**, et une optimisation ou un défaut ; le retour d'un
nom choisi par le fork n'est ni l'un ni l'autre, et l'original n'a jamais cessé d'appeler son module Pseudalis.
J'avais aussi prévu une mesure de vitesse avant et après : retirée aussi, le chantier ne touchant aucun calcul —
le repère de l'épisode reprend celui de l'épisode 84, ce que l'épisode doit dire.

**Deuxième passe — ajouter.** Quatre manques, tous du même genre que ceux que les étapes précédentes ont coûté :
la dernière ligne de `blog/README.md`, qui nomme le module par le nom retiré dans un document vivant (A.3) ; la
ligne « Version décrite » du manuel et celle de l'ANSSI, que la règle de CLAUDE.md fait suivre la version dès
qu'un bouton ou une adresse change (D.3, D.4) ; la phrase de `docs/pseudalis/differences-mac-windows.md` (A.2) ;
et le fait que c'est la **construction**, non un test, qui compare les deux descriptions d'interface au numéro de
version — donc qu'elle doit tourner juste après le bump et pas à la fin (G.2).

**Troisième passe — ordonner et durcir.** J'avais mis les corrections de prose après le bump : inversé, pour que
la version 9.0.0 ne soit pas livrée avec cinq phrases absurdes dedans. J'ai remplacé « expliquer pourquoi majeur »
par le tableau des cinq ruptures, qui se vérifie ligne à ligne au lieu de se croire. Et j'ai ajouté à la section C
la liste explicite de **ce qu'un utilisateur perd** : une note de version qui ne dit que ce qu'on gagne est une
note de version qui mentira le jour où quelqu'un cherchera pourquoi son pseudonyme du 5 décembre ne revient pas.
