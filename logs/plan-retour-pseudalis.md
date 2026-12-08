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
