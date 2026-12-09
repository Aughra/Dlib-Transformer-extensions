# Plan — rendre visible le temps d'un morceau de prompt (où passe la lecture)

**Pourquoi.** Le 9 décembre, la comparaison aux autres moteurs (mesure 88) a laissé Gulliver 11 % derrière
MLX en lecture. Pour chercher ces 11 %, il faut savoir où passe le temps d'une lecture — et on ne le sait
pas : sur un prompt de 4 096 tokens en 1 473 ms, la somme des noyaux échantillonnés ne fait que **582 ms**,
soit 40 %. Les 60 % restants sont invisibles parce que les produits de matrices du chemin des prompts passent
par **`MPSMatrixMultiplication`** (`metal_device.swift`, ligne 413), qui s'encode hors de l'encodeur compute
et n'est donc pas échantillonné par le profil. Tant que ces 60 % sont une boîte noire, toute optimisation de
la lecture est un coup dans le vide : on ne peut pas même dire si le poste à travailler est MPS, les noyaux
de manutention (`prepare_queries`, `to_half`, `restore_outputs`, `kv_gather`, `kv_store` : 173 ms sur les
582 visibles) ou l'attente entre les envois.

**Ce qui existe déjà** (et qu'il ne faut donc pas réécrire) : trois mesures du côté Swift, exposées au C++ et
déjà employées par l'atelier (`atelier/eleve.cpp`, lignes 904 à 910) :

| Fonction | Ce qu'elle donne |
|---|---|
| `commands::gpu_milliseconds()` | du début du premier tampon à la fin du dernier : un **majorant** de l'occupation |
| `commands::gpu_busy_milliseconds()` | la somme des durées de chaque tampon : un **minorant** (il ne compte pas les trous entre tampons) |
| `commands::gpu_gaps(out, max)` | chaque trou entre deux tampons consécutifs, en millisecondes |

Et un témoin, `GULLIVER_GPU_TIMING` (`cpu_runtime_metal.cpp`, ligne 1009), qui relève déjà le total, la part
d'encodage par le processeur et `gpu_milliseconds()` — **mais seulement quand `T == 1`** (ligne 1571), c'est-
à-dire pour les pas d'écriture, jamais pour un morceau de prompt. C'est exactement la pièce qui manque.

**Ce que le changement doit rendre.** Pour un morceau de prompt : son temps total vu du processeur, ce que le
processeur a passé à encoder, le majorant et le minorant de l'occupation du GPU, et la somme des trous entre
tampons. Avec le profil actif en parallèle, la soustraction devient lisible :

- `busy` − somme des noyaux échantillonnés = **le temps de MPS** (plus les noyaux non échantillonnés) ;
- `gpu_milliseconds` − `busy` = **l'attente entre les envois** ;
- total − `gpu_milliseconds` = **ce que le processeur fait seul** avant le premier envoi et après le dernier.

## Les étapes, dans l'ordre

1. **`gulliver/engine/cpu_runtime_metal.cpp`, bloc de la ligne 1571.** Séparer le relevé en deux cas au lieu
   d'un. Le cas `T == 1` garde son comportement exact (accumulation sur 32 pas, même texte, mêmes
   décimales) : il sert de témoin de non-régression, et un changement de son texte casserait les
   dépouillements déjà écrits. Le cas `T > 1` est nouveau : il affiche **une ligne par morceau**, sans
   accumulation, puisqu'un prompt n'en compte que quelques-uns. Les deux lisent `busy` et les trous.
2. **Vérifier, sans rien construire d'autre**, que la variable absente laisse la sortie identique au bit
   près : `bench_runtime` sur un prompt de 4 096 sans `GULLIVER_GPU_TIMING`, comparé à la sortie d'avant.
3. **Mesurer**, profil et chronomètre ensemble, un prompt de 4 096 puis de 16 384, et faire les trois
   soustractions ci-dessus. C'est le livrable : un tableau qui dit où passe la lecture.
4. **Documenter** : mesure numérotée dans `docs/notes-pour-l-auteur.md`, section dans
   `docs/mesures/tests-de-vitesse.md`, le mémo pour le nouveau témoin, journal et reprise. Version
   incrémentée (`patch` : un témoin de mesure, pas une fonction pour l'utilisateur) et notes de version.
5. **Test complet** après reconstruction, puis commit et push.

## Ce qui pourrait casser ailleurs

- **Le texte du cas `T == 1`** : s'il change, les comparaisons avec les relevés du 9 décembre deviennent
  fausses. Donc on ne le touche pas.
- **Le coût du relevé** : `gpu_gaps` écrit dans un tableau de 64 doubles sur la pile, et les trois fonctions
  lisent des propriétés déjà calculées par Metal. Rien à l'intérieur de la boucle des couches. Mais tout cela
  n'est lu **que** si la variable est posée, sinon le `if` court-circuite.
- **`gpu_milliseconds()` après `finish()`** : les trois fonctions ne sont justes qu'une fois les tampons
  terminés. Le relevé est déjà placé après `c->finish()` ; le nouveau cas doit rester au même endroit.
- **Le test complet** : il ne pose pas la variable, donc rien ne change pour lui. À vérifier tout de même,
  puisqu'un fichier du moteur est touché.

## Critères vérifiables

1. `cmake --build build/macos-gulliver` finit sans erreur ni avertissement nouveau.
2. Sans `GULLIVER_GPU_TIMING`, la sortie de `bench_runtime` sur un prompt de 4 096 est identique à celle
   d'avant le changement, et le temps du prompt ne bouge pas plus que la dérive de la machine.
3. Avec `GULLIVER_GPU_TIMING=1`, un prompt de 4 096 affiche une ligne par morceau, et la ligne des pas
   d'écriture est inchangée mot pour mot.
4. Les trois soustractions donnent des nombres **positifs** et dont la somme reconstitue le total : c'est le
   contrôle d'exactitude du relevé lui-même. Un nombre négatif signifierait qu'on additionne des horloges
   différentes, et le relevé serait à jeter.
5. `GULLIVER_TEST_PORT=18473 bash gulliver/tools/test_macos_copie.sh` passe en entier.

---

## Première relecture

**Retiré** : rien à retirer, le plan est déjà court — mais une **ambiguïté** à lever au point 3. « Profil et
chronomètre ensemble » est contradictoire avec ce qu'on vient d'apprendre : le profil crée un encodeur par
noyau et coûte 5 % (mesure 88). Les deux relevés mesurent donc deux programmes différents. Il faut le dire et
en tirer la règle : les soustractions se font **dans un même lancement, profil actif**, et le résultat
s'énonce en **parts**, jamais en millisecondes absolues transposées au programme sans profil.

**Ajouté** : un sous-point au point 3 — refaire le relevé **sans** le profil, pour obtenir le coût réel du
profil sur un morceau de prompt (on ne le connaît que pour un pas d'écriture : 5 %). Si ce coût est beaucoup
plus grand sur un prompt, le profil est inutilisable pour la lecture et il faudra s'en passer, en se contentant
des trois mesures de temps.

**Changé** : le critère 4 est trop faible. « Des nombres positifs dont la somme reconstitue le total » est
vrai par construction, puisque chaque terme est une différence de deux autres. Le vrai contrôle est que
`busy` ≥ la somme des noyaux échantillonnés, et `gpu_milliseconds` ≥ `busy` : deux inégalités qui, si elles
sont violées, prouvent que les horloges ne sont pas comparables.

---

## Deuxième relecture

**Retiré** : le point 4 du plan demandait une version incrémentée. À réexaminer : la règle du projet dit
« un incrément à chaque modification de Gulliver livrée par un commit », et un témoin de mesure est bien une
modification du code. Donc l'incrément reste — mais la mention des notes de version doit préciser que la
rubrique est « Performances », et non une rubrique visible par l'utilisateur, puisque rien ne change pour lui.

**Ajouté** : un risque non vu. Le relevé du cas `T > 1` affichera une ligne **par morceau de prompt**, et un
prompt de 16 384 tokens en compte plusieurs dizaines si les morceaux sont petits — ce qui noierait la sortie
et, pire, ralentirait la mesure par les écritures sur l'erreur standard. Il faut donc **borner** : accumuler
comme le cas `T == 1`, et n'afficher qu'à la fin, avec le nombre de morceaux et leur taille moyenne. C'est un
changement de conception, pas de détail : il rend le relevé utilisable sur un long prompt, qui est justement
le cas qui nous intéresse.

**Changé** : l'ordre des étapes. Mesurer (point 3) avant de documenter (point 4) est juste, mais le point 2
— vérifier que la variable absente ne change rien — doit venir **avant** toute mesure, et pas seulement
avant la documentation : sinon on mesurerait avec un moteur dont on n'a pas établi qu'il est resté le même.
L'ordre devient : coder, vérifier l'innocuité, mesurer, documenter, tester, commiter.

---

## Troisième relecture

**Retiré** : le critère 2 demandait une sortie « identique à celle d'avant le changement » — impossible à
vérifier au sens strict, puisque les temps varient d'un lancement à l'autre. Il devient : la sortie ne
contient **aucune ligne nouvelle**, et le temps du prompt reste dans la plage des lancements de la journée
(1 457 à 1 473 ms pour 4 096 tokens).

**Ajouté** : ce que le plan ne dit pas et qui est le plus probable. Si la soustraction montre que **MPS prend
l'essentiel des 60 %**, alors la suite n'est pas d'optimiser les noyaux de manutention mais de remplacer MPS
par un produit qui lit directement le format quantifié, comme MLX le fait — c'est-à-dire le chantier V5 de la
feuille de route, les accélérateurs neuronaux, pour lesquels le moteur a **déjà** `mv_nax_q4_K` en
matrice-vecteur. Le plan doit dire qu'il est un **instrument de décision** entre deux chantiers de taille très
différente, et non une fin : sans quoi on risque de le prolonger en optimisations de détail sur les 40 %
visibles alors que les 60 % invisibles commandent.

**Changé** : l'énoncé du « pourquoi ». Il parlait des 11 % de MLX en lecture, mais la déquantification
observée au premier envoi (54,8 ms, 82 % de ses noyaux, puis plus rien aux envois suivants — les poids
développés sont gardés) montre que l'enjeu est plus large : le chemin des prompts développe les poids en
demi-précision une fois pour toutes, ce qui est un choix de conception qu'on n'a jamais chiffré face à
l'alternative. Le relevé doit donc aussi permettre de répondre à **ce** choix, et pas seulement à la question
« où passe le temps ». Cela ne change pas le code à écrire, mais cela change ce qu'on mesurera au point 3 :
il faut un morceau **long** (où la déquantification est amortie) *et* un morceau **court** (où elle pèse),
pour voir si le choix tient dans les deux cas.
