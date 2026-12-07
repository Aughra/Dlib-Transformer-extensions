# Plan 1.10 — le test de la page doit rendre 0 quand tous ses contrôles passent

> Écrit le 2026-12-07, avant toute ligne de code (règle de CLAUDE.md : « un plan de codage avant d'écrire du
> code, repassé trois fois »). Relu trois fois ; ce que chaque passe a changé est dit à la fin.

## Le fait, constaté et non supposé

`bash gulliver/tools/page_test/page_test.sh` rend **1** alors qu'aucun contrôle n'échoue. Les sorties du
passage du 2026-12-07 (20 h 07 à 20 h 14), gardées dans `build/page-test/*.txt`, le montrent :

| Scénario | Contrôles | Fin du fichier |
|---|---|---|
| `regress` | 68 ok, 0 fail | `ERRORS (2)` : 401 sur `/gulliver/v1/profile/conversations`, 401 sur `/gulliver/v1/login` |
| `images` | 17 ok, 0 fail | `ERRORS (1)` : 422 sur `/gulliver/v1/extract` |
| `docs`, `actions`, `tabs`, `phone` | 23, 34, 11, 10 ok, 0 fail | `no page errors` |

Les trois erreurs sont des **requêtes refusées exprès par un scénario** :

| Scénario, étape | Ce qu'elle éprouve | Refus voulu |
|---|---|---|
| `regress` n° 79 | « the data of a profile are refused without a session » — `fetch` avec `X-Gulliver-Session: ''`, `expect: 401` | 401 `/gulliver/v1/profile/conversations` |
| `regress` n° 80 | « the login dialog … says nothing of a wrong password » — mot de passe faux soumis | 401 `/gulliver/v1/login` |
| `images` n° 17 | « attach a scanned pdf » — PDF sans couche de texte, la page doit proposer les pages en images | 422 `/gulliver/v1/extract` |

La cause est dans `cdp.mjs` : `Log.entryAdded` de niveau `error` entasse dans `errors` le
« Failed to load resource: the server responded with a status of … » que Chrome écrit pour **toute** réponse
≥ 400, et la dernière ligne du fichier est `process.exit(failed || errors.length ? 1 : 0)`.

**Conséquence** : la règle de CLAUDE.md « lancer `page_test.sh` après tout changement de la page » ne dit plus
rien, puisque son résultat est 1 quoi qu'on fasse. C'est un test qui ment, au sens de CLAUDE.md.

**Préexistant** : vérifié sur l'arbre propre, sans aucun changement.

## Ce que je ne fais pas, et pourquoi

- **Je ne retire pas les requêtes refusées des scénarios.** Elles éprouvent trois comportements de sécurité et
  de robustesse qui comptent : données refusées sans session, mot de passe faux qui ne dit rien, PDF scanné
  replié sur les images. Les supprimer rendrait le test vert en lui ôtant ce qu'il a de meilleur.
- **Je ne cesse pas de compter les erreurs réseau.** Une 404 sur un module de la page, une 500 d'une route, sont
  de vraies erreurs que ce test doit continuer d'attraper. Le remède doit être **étroit**.
- **Je ne touche pas au code du programme** (`gulliver/host/`, `gulliver/web/`). C'est un défaut de l'outil de
  test seul. Donc **pas d'incrément de version** — même raisonnement qu'au sujet 1.8, clos ce matin.

## Le choix de conception, et le piège écarté

La feuille de route proposait `"expect_status": [401]` sur l'étape. **Je ne le fais pas sur l'étape seule**, et
voici pourquoi : les erreurs arrivent par le WebSocket, de façon **asynchrone**. Rien ne garantit que
l'entrée `Log.entryAdded` d'un `fetch` lancé par l'étape N soit reçue avant que l'étape N ait rendu la main.
Un filtre « pendant l'étape N seulement » serait donc intermittent — un test fragile à la place d'un test qui
ment, ce qui n'est pas un progrès.

**Ce que je fais** : la permission se **déclare** sur l'étape (pour qu'on la lise à côté de ce qui la provoque),
mais elle est **ramassée au démarrage, sur tout le scénario**, et vaut pour tout le passage. Le fichier des
étapes est lu entièrement avant que la première s'exécute : il n'y a donc aucune course.

**Ce qui garde le filtre étroit** : une permission nomme **le code ET l'adresse** —
`{"status": 401, "url": "/gulliver/v1/login"}`. Un 401 ailleurs, un 404 sur ce même chemin, échouent toujours.
Le code se lit par le motif `status of (\d{3})` dans le texte de Chrome, jamais par une recherche du nombre
dans la ligne (où « 401 » pourrait être un nombre d'octets).

**Ce qu'on perd, dit franchement** : un refus **du même code et de la même adresse** survenant à une autre
étape serait désormais passé sous silence. C'est petit, et à comparer à ce qu'on gagne : aujourd'hui, tout est
passé sous silence, puisque le résultat est 1 en toutes circonstances.

## Les fichiers, dans l'ordre

### 1. `gulliver/tools/page_test/cdp.mjs`

a. Après la lecture des étapes, ramasser les permissions :
   `const allowed = steps.flatMap(s => s.allow_status || []).map(a => ({ ...a, hits: 0 }));`
b. Dans la branche `Log.entryAdded` de l'écouteur, avant d'entasser : extraire le code par
   `/status of (\d{3})/` du texte, et si une permission a ce code **et** une `url` contenue dans
   `entry.url`, incrémenter son compteur et **ne rien entasser**.
c. Avant la ligne des erreurs, écrire une ligne par permission : `allowed: 401 /gulliver/v1/login ×1`.
   Une permission à `×0` est écrite aussi — elle signale un scénario qui a changé sans qu'on s'en aperçoive.
   **Cette ligne passe avant celle des erreurs**, sans quoi le `tail -1` de `page_test.sh` l'afficherait à la
   place de « no page errors ».
d. Mettre l'en-tête du fichier à jour (en français, comme le reste du fichier).

### 2. Les trois scénarios

- `scenarios/regress.json`, étape 79 : `"allow_status": [{"status": 401, "url": "/gulliver/v1/profile/conversations"}]`
- `scenarios/regress.json`, étape 80 : `"allow_status": [{"status": 401, "url": "/gulliver/v1/login"}]`
- `scenarios/images.json`, étape 17 : `"allow_status": [{"status": 422, "url": "/gulliver/v1/extract"}]`

Écrits par un petit programme Python **d'un seul usage** (dans le bac à sable), qui relit et réécrit le JSON :
une retouche à la main de fichiers de 31 ko et 15 ko, aux `eval` immenses sur une seule ligne, se trompe.
Contrôle immédiat : `git diff --stat` ne doit montrer que les lignes des trois étapes, et `json.load` doit
rendre la même liste qu'avant, à ces trois clés près.

### 3. `gulliver/tools/page_test/README.md`

Un paragraphe : ce que `allow_status` déclare, pourquoi il est ramassé sur tout le scénario, et la phrase qui
compte — **le test rend 0 si et seulement si tous ses contrôles passent**.

## Ce qui pourrait casser ailleurs

| Risque | Vérification |
|---|---|
| **Le second appelant** : `cloudflare/README.md` lance `cdp.mjs` sur `cloudflare/test/page_remote.json` | sans clé `allow_status`, `allowed` est vide et la conduite est **identique à aujourd'hui**. Je relis quand même ce scénario pour voir s'il provoque un refus, et je le dis sans y toucher (il se lance à la main, contre le service en ligne) |
| **`page_test.sh` résume par `tail -1`** | la ligne des permissions est écrite **avant** celle des erreurs : le résumé garde « no page errors » |
| **`page_test.sh` extrait les échecs par `grep '^FAIL\|^  exception\|^  console'`** | la ligne des permissions commence par `allowed:` — elle n'est pas prise pour un échec |
| **Un JSON cassé par la réécriture** | `json.load` sur les deux fichiers avant le lancement, et comparaison du nombre d'étapes |
| **ESLint sur la page** | il ne lit que `gulliver/web/js/*.js`, pas `cdp.mjs`. Rien à craindre, mais le test complet le relance de toute façon |
| **Le filtre avale tout** | c'est le vrai risque, et il a son épreuve à part : le contrôle négatif ci-dessous |

## Comment je vérifie, et le critère

1. **Épreuve négative d'abord** (sinon on ne prouve rien) : un scénario jetable du bac à sable qui demande une
   adresse **non déclarée** et doit encore faire échouer, plus une permission au mauvais code sur une vraie
   requête refusée. Critère : `cdp.mjs` rend **1** dans les deux cas. Sans cette épreuve, un filtre qui avale
   tout passerait pour une réussite.
2. **Le passage complet** : `bash gulliver/tools/page_test/page_test.sh`, puis `echo $?`.
   **Critère vérifiable, et c'est celui du sujet : code de sortie 0**, avec `regress` 68 ok 0 fail,
   `images` 17 ok 0 fail, les quatre autres inchangés, et trois lignes `allowed:` à `×1`.
3. **Le nombre de contrôles ne baisse pas** : 68, 17, 23, 34, 11, 10 comme au passage d'avant. Une permission
   ne doit pas avoir fait disparaître un contrôle.
4. Charge relevée avant (`sysctl -n vm.loadavg`), comme pour toute mesure ; ici elle sert seulement à ne pas
   lancer Chrome sur une machine occupée.

## Après le code

- `logs/journal-modifications.md` : entrée en tête (Quoi, Fichiers, Pourquoi, Étapes).
- `logs/sujets-ouverts-2026-12-06.md` : la ligne 1.10 barrée et datée, comme 1.3, 1.6 et 1.8.
- `logs/reprise.md` : une entrée en tête de « État actuel ».
- **Pas d'incrément de version, pas de notes de version, pas de blog** : aucun fichier du programme n'est
  touché, et `page_test` est propre au fork (absent de l'original, vérifié par `git ls-tree original`) — donc
  **rien aux notes pour l'auteur**, qui ne parlent que du code de l'original.
- `docs/differences-mac-windows.md` : à vérifier, pas à présumer. Si le banc de la page y a déjà une ligne, je
  n'en ajoute pas pour une correction interne de l'outil ; s'il n'en a pas, je n'en crée pas non plus pour
  cela — ce tableau recense les différences de **fonction**, pas les corrections d'outillage.
- Commit et push vers `origin`.

---

## Les trois relectures

**Première passe — retirer.** Le premier jet filtrait aussi `Runtime.exceptionThrown` et
`Runtime.consoleAPICalled`. **Retiré** : les trois erreurs constatées sont toutes des `Log.entryAdded`, et
permettre d'étouffer une exception JavaScript serait ouvrir une porte dont personne n'a besoin. Le filtre ne
touche qu'à la branche réseau. **Retiré aussi** : l'idée de faire échouer une permission jamais honorée
(`×0`) ; une étape peut légitimement ne pas provoquer son refus (le scénario `images` est sauté sans le
modèle 4B), et rendre cela fatal rendrait le test fragile — on l'écrit, on ne le punit pas.

**Deuxième passe — ajouter.** Trois manques. (1) **L'épreuve négative**, qui n'était pas dans le plan : sans
elle, « le test passe » ne distingue pas une correction juste d'un filtre qui avale tout ; elle est passée en
premier des vérifications. (2) **L'ordre des deux lignes de sortie** : `page_test.sh` résume par `tail -1`,
donc la ligne des permissions doit précéder celle des erreurs — un détail qui aurait fait un faux résumé.
(3) **Le second appelant** `cloudflare/test/page_remote.json`, trouvé en cherchant qui lance `cdp.mjs` ; il
n'était pas au plan et aurait pu surprendre.

**Troisième passe — changer.** Deux choses mal posées. (1) Le plan disait « filtrer le code d'état » ; c'était
**trop large** : un 401 sur n'importe quelle adresse serait passé. La permission nomme maintenant **le code et
l'adresse**, et la perte restante est écrite noir sur blanc plutôt que tue. (2) L'ordre des fichiers était
« scénarios, puis `cdp.mjs` » ; **inversé** : tant que `cdp.mjs` ignore `allow_status`, un scénario qui le
porte est un fichier mort qu'aucune épreuve ne distingue d'une faute de frappe. Le lecteur vient en premier,
les déclarations ensuite. Enfin, la ligne sur `docs/differences-mac-windows.md` disait « ajouter une ligne » ;
elle dit maintenant **de vérifier avant de décider**, parce que je n'ai pas constaté ce que ce tableau
contient.
