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
