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
