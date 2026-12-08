# Plan de codage — l'attention tête par tête sur le GPU (chantier X9, pas 0 : mesurer)

Seul gisement restant du chantier, et chiffré des deux côtés (Gulliver 9.0.2) : l'attention tête par tête occupe
**31,9 %** du temps du processeur, et le GPU chôme **30,5 %** du pas **au même instant** — c'est le même temps vu
des deux côtés. Ce pas 0 ne porte rien sur le GPU : il mesure ce que le GPU donnerait sur ces formes-là, pour que
la décision d'écrire un softmax causal en Metal repose sur un chiffre et non sur une espérance.

Plan relu trois fois ; ce que chaque passe a changé est dit à la fin. Non envoyé en relecture.

## Ce qui rend ces produits différents de tous ceux déjà portés

Les produits déjà passés au GPU (vocabulaire, MLP, gradients de poids) sont **gros et peu nombreux** : un par
couche, des dimensions de l'ordre de 400 × 2 048 × 2 048. Ceux de l'attention sont **petits et nombreux** : par
tête et par couche, `T × T × hd` et `T × hd × T`, soit pour T = 400 et hd = 64 environ **20 MFLOP** — que le GPU
calculerait en 0,010 ms à 2 000 GF/s, pour une **latence d'envoi de 0,015 ms** mesurée à l'étape 9. Un produit par
envoi coûterait donc plus en péage qu'en calcul. La seule forme viable est de **grouper toutes les têtes dans un
seul envoi**, et c'est ce que le pas 0 doit mesurer — pas le produit isolé, qui ne dit rien d'utile.

C'est la leçon de l'étape 10, prise dans l'autre sens : « grouper fait gagner, partager fait perdre ».

## Les formes à mesurer

Par tête de requête (H têtes) et par couche, avec `grp = H / KVH` têtes de requêtes par tête de clés :

| Produit | Forme (M, N, K) | Passe |
|---|---|---|
| scores `S = Q·Kᵀ` | (T, T, hd) | aller |
| sortie `O = P·V` | (T, hd, T) | aller |
| `dP = dO·Vᵀ` | (T, T, hd) | retour |
| `dv += Pᵀ·dO` | (T, hd, T) | retour |
| `dq = dP·K` | (T, hd, T) | retour |
| `dk += dPᵀ·Q` | (T, hd, T) | retour |

Deux formes distinctes suffisent donc : **(T, T, hd)** et **(T, hd, T)**. Le pas 0 les mesure toutes les deux,
pour H têtes, à T = 400 (la leçon moyenne, comme le reste du banc) et à T = 1 024 (les leçons longues, où le coût
du `T × T` explose en carré et où le GPU devrait le mieux s'en sortir).

## Ce qu'il faut écrire

Dans `atelier_eleve gemm` (`gulliver/atelier/eleve.cpp`, la commande du banc des formes), un bloc nouveau après le
tableau des formes simples :

1. **Côté processeur, reproduire le vrai code** : les H produits dans une région parallèle `pour(H, …)`, puisque
   c'est ainsi qu'ils tournent dans l'entraîneur (18 fils). Les mesurer autrement serait comparer le GPU à un
   processeur bridé, et donc annoncer un gain qui n'existe pas.
2. **Côté GPU, un seul envoi pour les H têtes** : `begin()`, H appels à `gemm` sur des vues décalées du même
   tampon, `finish()`. Un tampon par opérande, les têtes se succédant dedans, comme dans l'entraîneur.
3. **Comparer les résultats** des deux côtés, pire écart relatif et échelle, comme le fait déjà le banc : un gain
   mesuré sur un calcul faux ne vaut rien.
4. **Afficher** le débit agrégé des deux côtés (GF/s sur l'ensemble des H têtes), le rapport, et le temps par
   couche — ce dernier étant le chiffre qui se compare aux 9,3 s de trou relevées.

## Critères vérifiables

- `cmake --build` sans erreur ni avertissement ; `test_metal` et `atelier_eleve verifier` inchangés.
- Le banc sort les quatre lignes (deux formes × deux longueurs) avec un écart relatif de l'ordre de 10⁻⁷.
- **Au moins vingt essais par configuration**, et le meilleur temps retenu : le banc des formes a déjà donné
  ×1,72 puis ×0,71 pour deux cas de dimensions identiques à cinq essais, et c'est lui qui a fondé l'étape 0, dont
  la conclusion a dû être renversée à l'étape 8.
- La charge relevée avant la mesure, et deux passages dont le classement concorde.

## Ce que le pas 0 décide

- **Si le GPU gagne nettement sur les deux formes** (disons ×1,5 ou mieux à T = 400, têtes groupées) : le pas 1
  écrit le softmax causal en Metal, et l'attention passe au GPU. Le gain attendu se lit directement : jusqu'à
  31,9 % du temps du processeur rendus, dans un trou de 30,5 % qui a la place de les recevoir.
- **Si le GPU perd ou égale à T = 400 mais gagne à T = 1 024** : l'attention passe au GPU **par seuil sur T**,
  comme les projections sont restées au processeur par seuil de forme.
- **Si le GPU perd sur les deux** : le chantier X9 est fini, et il faudra le dire — le dernier gisement serait
  alors hors de portée de ce GPU sur ces formes, et la demi-précision deviendrait le seul recours.

## Ce qui pourrait casser ailleurs

- Rien du chemin de calcul : le banc est une commande à part (`atelier_eleve gemm`), qui n'est appelée par aucun
  test ni aucun agent. Le risque est de **se tromper dans la mesure**, pas de casser l'entraînement.
- Les tampons : H têtes × T × T flottants à T = 1 024 et H = 16 font 67 Mio par opérande — à allouer une fois par
  configuration, et à libérer, sans quoi le banc épuiserait la mémoire du GPU sur la seconde longueur.
- `pour(H, …)` est défini dans le même fichier mais plus haut que la commande du banc : vérifier qu'il est visible
  là, sinon déclarer.

## Ce que les trois relectures ont changé

**Première passe — retirer.** J'avais prévu de mesurer aussi le produit **isolé** d'une seule tête, pour « avoir
la référence ». Retiré : le calcul de la latence le donne déjà (0,015 ms de péage contre 0,010 ms de calcul), et
un chiffre dont on sait d'avance qu'il est mauvais et qu'on n'emploiera pas n'a pas à figurer dans un banc — il
n'y servirait qu'à être cité de travers plus tard. J'avais aussi prévu de mesurer les six produits du tableau :
retiré, ils se ramènent à deux formes, et mesurer six fois deux formes gonfle le banc sans rien apprendre.

**Deuxième passe — ajouter.** Quatre manques : (a) la **parallélisation côté processeur**, sans laquelle le GPU
serait comparé à un seul cœur et le gain surévalué de dix fois — c'est l'erreur la plus grave que ce plan pouvait
contenir ; (b) **T = 1 024** en plus de T = 400, parce que le coût du `T × T` croît en carré et que la décision
peut être un seuil plutôt qu'un oui ou un non ; (c) **vingt essais** et la justification par le précédent de
l'étape 0 ; (d) la **comparaison des résultats** des deux côtés, que le banc fait déjà pour les autres formes et
que j'avais omise ici.

**Troisième passe — ordonner et durcir.** J'ai remonté en tête la raison pour laquelle ces produits ne sont pas
comme les autres (petits et nombreux, donc latence contre calcul) : c'est elle qui dicte toute la forme du pas 0,
et elle était enterrée au milieu. J'ai rendu explicites les **trois issues** du pas 0, y compris celle où le
chantier s'arrête — un plan qui n'énumère que les issues favorables est un plan qui conclura favorablement. Et
j'ai ajouté le temps par couche à l'affichage : le débit en GF/s ne se compare à rien, alors que les millisecondes
par couche se comparent aux 9,3 s de trou déjà mesurées.

---

## Le résultat du pas 0 (2026-12-08) : MPS perd, mais ce n'est pas le GPU qui est en cause

Trois passages, 20, 25 et 30 essais, meilleur temps retenu, modèle Granite 350M (D = 1 024, H = 16, hd = 64) :

| Forme, 16 têtes groupées en un envoi | Processeur | GPU (MPS) | Rapport |
|---|---|---|---|
| scores `Q·Kᵀ`, T = 400 | 1 412 / 1 645 / 1 643 GF/s | 281 / 554 / 562 GF/s | **×0,20 / ×0,34 / ×0,34** |
| sortie `P·V`, T = 400 | 897 / 980 / 971 GF/s | 263 / 498 / 496 GF/s | **×0,29 / ×0,51 / ×0,51** |
| scores `Q·Kᵀ`, T = 1 024 | 1 978 / 1 994 / 2 024 GF/s | 2 193 / 1 211 / 2 161 GF/s | ×1,11 / ×0,61 / ×1,07 |
| sortie `P·V`, T = 1 024 | 1 649 / 1 663 / 1 685 GF/s | 1 617 / 996 / 1 077 GF/s | ×0,98 / ×0,60 / ×0,64 |

Résultats identiques au bit des deux côtés (écart relatif 0,0e+00 partout), donc la mesure porte sur le même
calcul. Le processeur est **stable** d'un passage à l'autre (±2 %) ; le GPU varie du simple au double sur les
mêmes formes — le défaut que la feuille de route signalait déjà pour ce banc, et qui est la raison des trois
passages.

**Ce qui est constant** : à T = 400, la longueur moyenne d'une leçon, le GPU est **deux à trois fois plus lent**.
À T = 1 024 il n'est pas fiablement meilleur. La deuxième issue du plan (un seuil sur T) ne tient donc pas non
plus.

**Et pourtant la conclusion « le chantier est fini » serait fausse**, parce que cette mesure ne dit pas ce que le
GPU peut faire : elle dit ce que **MPS** fait quand on lui donne seize petits produits à la file. Deux raisons de
le croire :

1. À 562 GF/s sur une forme où il en rend 2 161 à T = 1 024, MPS ne sature manifestement pas la puce :
   400 × 400 avec K = 64 ne donne pas assez de travail à un noyau, et seize noyaux encodés à la suite dans un
   tampon s'exécutent l'un après l'autre.
2. **Le projet possède déjà un noyau d'attention Metal dédié**, `attention_nax`
   (`gulliver/engine/metal_kernels_nax.metal`), écrit pour le moteur et dont l'organisation reprend celle de MLX
   (licence MIT) : un threadgroup de 4 simdgroups par tuile et par tête de clés, les scores gardés **dans les
   registres**, le softmax en ligne par échanges entre voies, et `O += P·V` par `matmul2d`. Il est fait pour des
   têtes de 64 et 128 valeurs, c'est-à-dire exactement les nôtres. Il traite donc toutes les têtes en une grille,
   là où MPS en fait seize noyaux.

`attention_nax` n'est pas réutilisable tel quel : il lit les clés et valeurs dans la mémoire de conversation par
blocs quantifiés (8 bits ou demi-précision), il ne matérialise pas `P` — ce que la passe arrière de
l'entraînement exige, ou qu'elle devrait recalculer —, il travaille en demi-précision, et il n'a pas de passe
arrière. Mais il prouve que le mauvais chiffre ci-dessus mesure l'outil, non la machine.

## Le pas 1, dans l'ordre du moins coûteux au plus coûteux

1. **Un produit MPS par lots** (`MPSMatrixMultiplication` avec `batchSize`, une quarantaine de lignes de Swift
   dans le pont) : les seize têtes en **un** noyau au lieu de seize. C'est la même idée que l'étape 10 (« grouper
   fait gagner »), appliquée à l'intérieur d'un envoi, et c'est la mesure à faire avant d'écrire une ligne de
   noyau maison. Si elle suffit à passer au-dessus du processeur, le reste du chantier est un portage ordinaire.
2. **Un noyau d'attention d'entraînement dérivé de `attention_nax`**, en float, avec `P` gardé ou recalculé, pour
   l'aller ; puis un noyau de passe arrière, qui n'existe nulle part. C'est le vrai chantier, et il ne se lance
   qu'après le point 1.
3. **La demi-précision**, si les deux premiers échouent.

Le gain visé reste le même, et il est chiffré des deux côtés : **31,9 %** du temps du processeur, dans un trou de
**30,5 %** du pas qui a la place de le recevoir.

---

## Le pas 1, point 1 (2026-12-08) : le produit par lots suffit — la voie est ouverte

`gemm_batch()` ajouté au pont Metal (`MPSMatrixDescriptor(matrices:matrixBytes:)` et `batchSize`, une trentaine
de lignes de Swift ; aucune fonction existante touchée), et mesuré dans le banc **à côté** des seize envois à la
file, dans la même boucle, sur les mêmes tampons :

| Forme, H = 16 têtes | Processeur | GPU, 16 noyaux à la file | GPU, **un seul lot** | Lot / processeur |
|---|---|---|---|---|
| scores `Q·Kᵀ`, T = 400 | 1 444 GF/s | 557 GF/s | **1 490 GF/s** | **×1,03** |
| sortie `P·V`, T = 400 | 942 GF/s | 489 GF/s | **1 456 GF/s** | **×1,55** |
| scores `Q·Kᵀ`, T = 1 024 | 2 026 GF/s | 2 140 GF/s | **4 239 GF/s** | **×2,09** |
| sortie `P·V`, T = 1 024 | 1 655 GF/s | 1 038 GF/s | **1 710 GF/s** | **×1,03** |

Résultats identiques au bit (écart relatif 0,0e+00). **Confirmé sur machine calme** (charge 2,33 contre 5,19 au
premier passage), et le lot y fait encore mieux :

| Forme, H = 16 têtes | Processeur | GPU à la file | GPU en un lot | Lot / processeur |
|---|---|---|---|---|
| scores `Q·Kᵀ`, T = 400 | 1 606 GF/s | 536 GF/s | 1 565 GF/s | ×0,97 |
| sortie `P·V`, T = 400 | 963 GF/s | 495 GF/s | **1 558 GF/s** | **×1,62** |
| scores `Q·Kᵀ`, T = 1 024 | 1 928 GF/s | 2 165 GF/s | **4 295 GF/s** | **×2,23** |
| sortie `P·V`, T = 1 024 | 1 713 GF/s | 1 902 GF/s | **4 164 GF/s** | **×2,43** |

Les deux passages concordent : égalité sur les scores à T = 400, **+60 %** sur la sortie, et **le double** aux
deux formes longues. Le lot bat les seize envois à la file dans les huit cas des deux passages, sans exception.

**Le lot multiplie le débit du GPU par 2,7 à 3 sur les petites formes** (557 → 1 490, 489 → 1 456) et il égale ou
dépasse le processeur sur les quatre configurations. Le diagnostic du pas 0 est donc confirmé dans son détail : ce
n'était pas la puce, c'était seize noyaux qui s'exécutaient l'un après l'autre sans jamais la remplir. Aucun noyau
Metal n'a été écrit.

**Ce qui reste à faire, et qui n'est plus de la recherche mais du portage** :

1. L'**aller** : `S = Q·Kᵀ` en un lot, attendre, le **softmax causal** sur le processeur (parallélisé par tête,
   comme aujourd'hui), `O = P·V` en un lot, attendre. La mémoire étant unifiée, il n'y a aucun transfert : le coût
   d'un aller-retour est une attente, pas une copie.
2. Le **retour** : les quatre produits du même tableau, en lots, avec la dérivée du softmax entre eux.
3. Le softmax ne passe sur le GPU que si la mesure le réclame : chaque attente de plus coûte 0,015 ms, soit
   1,7 ms par leçon pour les 112 attentes supplémentaires d'un modèle à 28 couches — négligeable devant les 4 s
   que l'attention coûte aujourd'hui par passe.

Le gain visé est chiffré des deux côtés : **31,9 %** du temps du processeur, dans un trou de **30,5 %** du pas.
Mais il ne sera acquis que mesuré en alternance, avec témoin, comme les onze étapes précédentes : le banc dit
qu'un produit isolé va plus vite, non que le pas raccourcit.

**Et il sera partiel, par construction** : dans l'attention tête par tête, les produits ne sont pas tout le
travail. L'aller fait un produit, le **softmax causal**, un produit ; le retour fait deux produits, la **dérivée
du softmax**, deux produits. Les parties élémentaires resteraient sur le processeur au pas 1, et elles ne sont pas
chiffrées à part aujourd'hui — le relevé ne sépare pas les produits du softmax à l'intérieur des deux régions
parallèles. **Le pas 1 commence donc par ajouter cette séparation au relevé** : sans elle, on ne saurait pas, après
le portage, si le gain manquant vient du softmax resté au processeur ou du portage lui-même.

---

## Ce que le portage peut au mieux déplacer (2026-12-08) : 7,5 s sur 9,85, soit 24 % du pas

Le relevé sépare maintenant, dans les deux régions parallèles de l'attention, ce qui est un produit de matrices et
ce qui n'en est pas. Les compteurs additionnent les fils, comme le relevé par site : seul leur rapport a un sens, et
le temps mural de la région le ramène en secondes réelles. **Deux passages, proportions identiques au dixième de
point** (charges 5,43 et 6,82 ; une proportion est peu sensible à la charge, contrairement à un débit) :

| Région | Produits | Softmax | Mural |
|---|---|---|---|
| Aller | **66,2 % / 66,4 %** — 3,00 et 3,09 s | 33,8 % / 33,6 % — 1,54 et 1,56 s | 4,54 et 4,65 s |
| Retour | **84,7 % / 84,7 %** — 4,50 et 4,57 s | 15,3 % / 15,3 % — 0,81 et 0,83 s | 5,31 et 5,40 s |

**Le travail déplaçable est donc de 7,50 à 7,66 s sur les 9,85 s de l'attention, soit environ 24 % du pas** ; le
softmax et sa dérivée en garderaient 2,35 s (7,5 % du pas). Les produits dominent, et d'autant plus au retour,
où ils sont quatre contre deux à l'aller.

**Mais 24 % est un plafond de travail déplaçable, et non un gain attendu.** La différence est celle qui a renversé
l'étape 0 puis l'étape 8, et elle doit être écrite avant le portage :

- L'attention est sur le **chemin critique** : le softmax attend les scores, la sortie attend le softmax. Confier
  les produits au GPU n'y « libère » donc pas le processeur comme à l'étape 8 — il attend le résultat. À ce
  compte, le gain ne serait que la différence de débit, soit **l'égalité sur les scores** (×0,97) et **+62 % sur la
  sortie** aux longueurs réelles : peu de chose.
- **Sauf que le pipeline des leçons change la question.** Depuis l'étape 11, un second fil prépare la leçon
  suivante pendant que le fil principal fait la passe arrière. Les cœurs que l'attention du fil principal occupe
  aujourd'hui sont donc des cœurs que le second fil n'a pas. Les rendre peut valoir davantage que la différence de
  débit — ou rien, si la mémoire ou l'ordonnancement devient le facteur limitant.

Aucun des deux raisonnements ne décide : **seule une mesure alternée avec témoin le fera**, sur le pas entier, avec
un `ATELIER_ATTN_GPU=0` qui rende les produits au processeur dans le même binaire. C'est la règle que les onze
étapes du chantier ont suivie, et la seule qui ait jamais tranché juste ici.

---

## Ce que le pas 1 demande vraiment (relevé du code, 2026-12-08)

Les opérandes de l'attention ne sont pas des tampons visibles du GPU. Dans la garde d'une couche
(`eleve.cpp`, `struct garde`), `q`, `k`, `v` et `P` sont des `std::vector<R>`, et un commentaire de l'étape 4a dit
même pourquoi : « les autres tableaux de la garde ne servent qu'à l'attention, qui reste sur le processeur — et P,
qui pèse H · T · T flottants, soit 1,8 Go pour les 28 couches, n'a aucune raison de prendre la mémoire du GPU ».
Cette phrase devient fausse au pas 1, et elle est à réécrire avec lui.

Le portage commence donc par une conversion, dont le coût se calcule :

| Tableau | T = 400 (leçon moyenne) | T = 1 024 (leçon longue) |
|---|---|---|
| `P` (scores, H · T · T) | 10,2 Mo par couche, **0,29 Go** pour 28 couches | 67,1 Mo par couche, **1,88 Go** |
| `q` (T · Dq) | 1,6 Mo | 4,2 Mo |
| `k` et `v` (2 · T · Dkv) | 3,3 Mo | 8,4 Mo |

**Ce n'est pas un surcoût de mémoire** : sur cette machine la mémoire est unifiée, et un tampon Metal est la même
mémoire que celle qu'un `std::vector` occuperait — c'est ce que l'étape 2 avait déjà établi en y mettant les poids,
leurs gradients et les moments d'AdamW « sans coût ». La conversion change l'allocateur, pas la quantité. Le
softmax continue donc de lire et d'écrire `P` sur le processeur **sans aucune copie**, entre deux produits que le
GPU fait sur le même tableau.

Ordre du pas 1, et ce qui se vérifie à chaque étape :

1. **Convertir `q`, `k`, `v` et `P` en `atelier::tampon<R>`**, sans rien porter sur le GPU. *Critère* : les dix
   premiers pas identiques chiffre pour chiffre (le calcul ne change pas, seul l'allocateur), et le pas d'une
   durée inchangée en mesure alternée — une conversion qui coûterait du temps serait un défaut à comprendre avant
   d'aller plus loin.
2. **Porter les deux produits de l'aller en lots**, derrière un témoin `ATELIER_ATTN_GPU=0` qui les rende au
   processeur dans le même binaire. *Critère* : la validation à 0,0001 de perte et 0,03 point d'accord près (le
   critère du chantier depuis le 2026-12-08, le bit n'étant plus tenable dès lors que MPS ne somme pas dans
   l'ordre d'Accelerate), et une mesure alternée à quatre tours sans chevauchement.
3. **Porter les quatre produits du retour**, même témoin, mêmes critères. C'est là que pèse le travail déplaçable
   (84,7 % de la région, 4,5 s sur 9,85).
4. Le softmax ne passe sur le GPU qu'ensuite, et seulement si le relevé le réclame : il garde 2,35 s, soit 7,5 %
   du pas, et il demanderait un noyau Metal dont l'`exp` ne rendrait pas le dernier bit de `std::exp`.

Le pas 1 ne se mesure pas sur une machine qui vient d'enchaîner des relevés : la charge était à 6,8 après ceux de
cette séance, et une mesure alternée dans ces conditions ne vaut rien.
