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

---

# Pas 1, étape 1 : convertir `q`, `k`, `v` et `P` en tampons (plan de codage, 2026-12-08)

Aucun calcul ne change : seul l'allocateur de quatre tableaux change. C'est un préalable au portage, pas un
portage, et il se vérifie donc au chiffre près.

## Ce que le relevé du code donne comme surface exacte

Un seul fichier touché : `gulliver/atelier/eleve.cpp`. Onze sites d'appel, tous relevés par `grep` :

| Site | Ligne | Ce qui change |
|---|---|---|
| `struct garde` | 662 | `q, k, v, P` sortent de la liste des `std::vector<R>` |
| commentaire de l'étape 4a | 673-675 | la phrase sur `P` devient fausse : à réécrire |
| `G.q/k/v.resize(…)` | 938-940 | `resize` → `dimensionner` |
| `G.P.assign(H·T·T, 0)` | 946 | inchangé : `tampon::assign(n, v)` a la même signature |
| sept `.data()` | 941-944, 951, 953, 967, 1258, 1260, 1273, 1274 | inchangés |

Aucun autre usage : ni itérateur, ni `size()`, ni copie, ni passage par valeur. C'est ce qui rend l'étape sûre.

## L'ordre, et ce qui se vérifie à chaque arrêt

1. **Déplacer les quatre membres** dans un bloc `atelier::tampon<R> q, k, v, P;` précédé de son commentaire.
2. **Réécrire le commentaire de l'étape 4a** : il affirme que `P` « n'a aucune raison de prendre la mémoire du
   GPU », ce que cette étape contredit. Dire ce qui a changé (les produits de l'attention y vont) et ce qui
   reste vrai (la mémoire est unifiée, donc la quantité ne change pas).
3. **`resize` → `dimensionner`** aux trois lignes de `q`, `k`, `v`.
4. **Construire.** *Critère* : 0 erreur.
5. **`atelier_eleve verifier`.** *Critère* : 6,97·10⁻⁷ / 1,1·10⁻⁵ / 0 / 1,26·10⁻¹², inchangés.
6. **Dix pas**, binaire neuf contre `atelier_eleve_ref` gardé exprès. *Critère* : perte, accord et norme des
   gradients **identiques chiffre pour chiffre** sur les dix lignes.
7. **Mesure alternée** du temps du pas, quatre tours A/B dans la même séance, charge relevée. *Critère* : pas
   d'écart hors du bruit. Une conversion qui coûterait du temps serait un défaut à comprendre avant d'aller plus
   loin, et non une étape à garder.

## Ce qui pourrait casser ailleurs, et pourquoi ce ne sera probablement pas le cas

- **Le repli silencieux.** `tampon` se replie sur la mémoire ordinaire quand le GPU refuse l'allocation, et le dit
  une fois. Il faut donc **lire la sortie** du pas 6, pas seulement ses chiffres : un repli rendrait l'étape 2
  inopérante sans rien casser. Vingt-huit tampons `P` de 10,2 Mo (T = 400) ou 67,1 Mo (T = 1 024) sont loin de
  `max_buffer_bytes()` sur 64 Go, mais c'est à la sortie de le dire.
- **La copie interdite.** `tampon` n'est pas copiable. `garde` en contient déjà six depuis l'étape 4a, donc elle
  est déjà non copiable et déplaçable, et `g_.resize(f.L)` s'en contente déjà : rien ne change de ce côté.
- **`assign` ne remplit pas une mémoire neuve de zéros**, là où `std::vector::assign` fait toujours son `memset`.
  Le comportement observable est identique — une page neuve est à zéro —, et c'est au mieux un `memset` de 10 Mo
  économisé à la première leçon. Cela ne peut donc pas changer un chiffre, mais c'est la seule différence de
  sémantique de l'étape, et elle méritait d'être nommée.

## Relecture 1 — ce qu'elle retire

Le plan prévoyait de convertir **aussi** `dP`, `dq`, `dk` et `dv`, les tableaux du retour. **Retiré.** `dP` est
déclaré **à l'intérieur** du lambda de `pour(f.KVH, …)` : c'est un tableau par fil, et un tampon GPU par fil est
une autre question — celle que l'étape 3 devra trancher. Les mélanger ici ferait d'une conversion vérifiable au
bit un changement de structure. `dq`, `dk` et `dv` sont déjà des tampons depuis l'étape 8.

Retiré aussi un relevé de la mémoire GPU totale avant et après : la mémoire est unifiée, l'étape 2 du chantier
l'a déjà établi en y mettant les poids, et un relevé qui ne peut rien réfuter n'est pas une vérification.

## Relecture 2 — ce qu'elle ajoute

- **Le pas 6 compare à un binaire, pas à un journal.** `atelier_eleve_ref` existe dans `build/macos-gulliver/bin/`
  et c'est lui qu'il faut lancer dans la même séance : comparer les dix pas d'aujourd'hui à un journal d'avant-hier
  ne compare rien, le corpus étant lu dans le même ordre mais la machine n'étant pas la même. C'est la leçon
  écrite au plan de l'étape 2 du chantier.
- **Le nom du modèle de sortie.** Les dix pas écrivent un GGUF ; il doit porter un nom neuf
  (`…-pas1-etape1.gguf`), jamais `granite-4.0-350m-eleve4.gguf`, que l'humain n'a pas encore installé et dont il
  n'existe qu'un exemplaire.
- **Le pas 7 ne se mesure que sur une machine calme** : charge relevée avant, et sous 2,5.

## Relecture 3 — ce qu'elle change

L'ordre des pas 5 et 6 était inversé : `verifier` contrôle les gradients sur un modèle minuscule en quelques
secondes, les dix pas demandent plusieurs minutes. Un `verifier` qui échoue épargne donc les dix pas, et il passe
devant — c'est l'ordre ci-dessus.

Et le critère du pas 7 était écrit « durée inchangée », ce qui n'est pas mesurable : deux mesures ne sont jamais
égales. Il devient « pas d'écart hors du bruit », le bruit étant celui que les quatre tours montrent eux-mêmes.
Une conversion d'allocateur ne peut de toute façon gagner ou perdre que ce que l'allocation coûte, et
`dimensionner` ne réalloue pas d'une leçon à l'autre : l'attente est l'égalité, et c'est elle qu'on vérifie.

---

# Pas 1, étape 2 : les deux produits de l'aller en lots (plan de codage, 2026-12-08)

## Ce que le pas 0 n'a pas mesuré, et qui décide de tout

Le banc du pas 0 range « une tête après l'autre dans le même tampon » : ses matrices sont **contiguës**,
`matrixBytes = rows · rowBytes`. Le vrai code ne ressemble pas à cela, et c'est le relevé qui le dit :

| Opérande | Dans le vrai code | Descripteur du lot |
|---|---|---|
| `q` | tête `h` à `q + h·hd`, lignes de `Dq` | `x_stride = Dq`, `x_matrix = hd` → **matrices qui se chevauchent** |
| `k`, `v` | tête de clés `kg = h/grp`, partagée par `grp` têtes | `w_matrix = 0` → **la même matrice répétée** |
| `P` | tête `h` à `h·T·T`, lignes de `T` | contigu, comme au banc |
| `O` | tête `h` à `h·hd`, lignes de `Dq` | chevauchant, comme `q` |

Deux descripteurs que MPS n'a jamais vus de nous : `matrixBytes` plus petit que `rows · rowBytes`, et
`matrixBytes = 0`. Rien ne dit qu'il les accepte, et un refus ou un résultat faux ici n'est pas un détail : c'est
l'étape entière. **Donc l'étape 2 commence par une épreuve, pas par un portage** — comme l'étape 3b, qui avait
éprouvé dans un test que MPS accepte un résultat de 100 352 lignes avant de s'engager sur 3d.

## L'ordre

1. **2a — éprouver les deux descripteurs** dans `test_atelier_tampon` : un lot de `H` produits aux formes de
   l'attention, opérande gauche entrelacé (`x_matrix = hd < rows · x_stride`) et opérande droit répété
   (`w_matrix = 0`), comparé au même calcul fait tête par tête par Accelerate. *Critère* : écart relatif nul ou de
   l'ordre de 10⁻⁷, et aucun message de MPS. Si MPS refuse, la parade est nommée d'avance (ci-dessous) et le plan
   continue sans elle.
2. **2b — `produit_gpu_lot()`** dans `calcul`, à côté de `produit_gpu()` : même rôle, `gemm_batch` au lieu de
   `gemm`, même `cmd_`, donc même `attendre_gpu()` et même `envoyer_gpu()`. Rien de neuf dans le pont Metal :
   `gemm_batch` y est depuis la 9.0.4.
3. **2c — sortir de la région parallèle.** Aujourd'hui `pour(H, …)` contient produit, softmax, produit. Après :
   un lot pour les scores, une attente, `pour(H, softmax)`, un lot pour la sortie, une attente. C'est bien parce
   qu'une liste de commandes Metal ne se partage pas entre fils qu'on en sort : le portage ne contourne pas le
   risque 6 du plan de l'étape 4, il le résout.
4. **2d — le témoin.** `ATELIER_ATTN_GPU=0` rend les deux produits au processeur **dans le même binaire**, comme
   les onze étapes précédentes. Sans témoin, une mesure alternée compare deux binaires, c'est-à-dire deux
   compilations, et non un changement.
5. **2e — vérifier**, dans cet ordre : `verifier`, puis dix pas témoin contre dix pas GPU, puis la mesure alternée
   à quatre tours. *Critères* : la perte à 0,0001 près et l'accord à 0,03 point, le bit n'étant plus tenable dès
   que MPS somme (critère du chantier depuis le 2026-12-08) ; et un écart de vitesse sans chevauchement.

## La parade, si MPS refuse un descripteur

Dupliquer `k` et `v` en « une copie par tête de requête » dans deux tampons de travail de `T · Dq` : les
descripteurs redeviennent réguliers et distincts. Coût : `2 · T · Dq` flottants copiés par couche, 3,3 Mo à
T = 400, soit 92 Mo par passe pour 28 couches — de l'ordre du centième de seconde, contre les 9,85 s que
l'attention coûte. C'est une parade chère en lignes de code, pas en temps.

## Ce qui pourrait casser ailleurs

- **Le pipeline des leçons.** Sous l'étape 11, deux `calcul<float>` vivent en parallèle sur deux fils, chacun avec
  **son** `cmd_` : relevé et vérifié dans le code (`c` et `c2`, `cmd_` membre de `calcul`). Les lots de
  l'attention s'y rangent comme les produits déjà portés, et il n'y a pas de liste partagée à craindre.
- **Le repli.** `gpu_possible()` répond pour un produit ; il faudra qu'il réponde pour **le lot entier**, et selon
  la règle « tous ou aucun » de l'étape 4b : un repli partiel sur des produits qui accumulent (`dv`, `dk` au
  retour) compterait deux fois un gradient. À l'aller, `S` et `O` s'écrivent avec `beta = 0` et ne courent pas ce
  risque — mais la fonction doit être écrite pour le retour dès maintenant.
- **Le seuil `ATELIER_GPU_MIN`.** Un produit de l'attention fait 20 MFLOP, loin sous les 100 millions de termes du
  garde-fou ; le lot en fait `H` fois plus. C'est le lot qu'il faut comparer au seuil, pas le produit, sinon
  l'étape ne s'allumera jamais.

## Relecture 1 — ce qu'elle retire

Le plan portait les deux produits de l'aller **et** ceux du retour d'un seul tenant, pour « n'avoir qu'une mesure
à faire ». **Retiré** : le retour écrit dans `dP`, qui est un tableau **par fil** déclaré dans le lambda, et le
sortir de la région parallèle demande un `dP` par tête (H · T · T, autant que `P`) ou une réorganisation. C'est
une décision à prendre sur une mesure, pas sur un pressentiment, et l'aller la donnera.

Retirée aussi une « mesure du coût de l'attente » : l'étape 9 l'a déjà chiffrée à 0,015 ms, et le plan de la 9.0.4
en a tiré 1,7 ms par leçon pour 112 attentes. La remesurer ne réfuterait rien.

## Relecture 2 — ce qu'elle ajoute

- **Le pas 2a est un test, pas un banc** : il doit vivre dans `test_atelier_tampon` et donc dans le test complet,
  parce qu'un descripteur que MPS accepte aujourd'hui est un descripteur qu'une version de macOS peut refuser
  demain, et le portage en dépend entièrement.
- **Le relevé « produits / softmax » de la 9.0.5 doit continuer de fonctionner après le portage.** Les
  `chrono_part` de l'aller enveloppent les produits tête par tête ; après le lot, il n'y a plus de produit dans la
  région parallèle. Les compteurs sont à déplacer avec le code, sinon le relevé mentira — et c'est précisément lui
  qui dira si le gain manquant vient du softmax resté au processeur.
- **Le nom du témoin se lit une fois.** Comme `pipeline`, par une lambda `const bool` à l'ouverture du fichier,
  jamais `getenv` dans la boucle.

## Relecture 3 — ce qu'elle change

L'ordre des pas 2c et 2d était inversé : le témoin venait après le portage. **Changé** : le témoin s'écrit
**avec** le portage, dans le même commit, parce que le code qui reste au processeur est celui qu'on déplace — le
garder sous un `if` est le seul moyen de ne pas l'écrire deux fois, et c'est ainsi que les onze étapes l'ont fait.

Et le critère de 2e disait « perte identique ». **Changé** en « 0,0001 de perte et 0,03 point d'accord », qui est
le critère du chantier depuis que MPS somme : écrire « identique » aurait fait échouer une étape juste.

## Résultat de l'étape 1 (Gulliver 9.0.6, 2026-12-08)

Fait tel que le plan l'écrivait, sans écart. `q`, `k`, `v` et `P` sont des `atelier::tampon<R>` ; `resize` est
devenu `dimensionner` aux trois projections ; `assign` n'a pas changé de signature ; les sept `.data()` sont
intacts ; le commentaire de l'étape 4a est réécrit.

| Contrôle | Résultat |
|---|---|
| Construction | 0 erreur |
| `atelier_eleve verifier` | 6,97·10⁻⁷ / 1,1·10⁻⁵ / 0 / 1,26·10⁻¹², inchangés |
| Dix pas contre `atelier_eleve_ref` (8.6.1, **avant tout le chantier**) | **identiques chiffre pour chiffre**, et les quatre tours identiques entre eux |
| Message de repli du tampon | **absent** : les 28 tampons de `P` sont bien sur le GPU |
| `test_atelier_tampon`, `test_metal`, `test_openapi gulliver` | tous les contrôles passés |

**Vitesse, quatre tours alternés contre le binaire 9.0.5 fabriqué pour l'occasion** (charges 3,8 à 7,9, dix pas
chacun) : 9.0.5 **64 / 67 / 65 / 66 s** (65,5), conversion **65 / 65 / 65 / 65 s** (65,0). Recouvrement complet,
donc **aucun écart hors du bruit** — ce que le critère demandait, et ce qu'un changement d'allocateur devait
donner, `dimensionner` ne réallouant pas d'une leçon à l'autre.

**Une faute de méthode rattrapée en cours de route** : la première série alternée comparait le binaire neuf à
`atelier_eleve_ref`, qui est le **8.6.1**, c'est-à-dire d'avant tout le chantier — 64 s contre 142 s. Cet écart
mesure les onze étapes du chantier, pas la conversion, et l'annoncer comme un gain aurait été une erreur grossière.
Le bon témoin a donc été recompilé (`git stash` sur le seul fichier touché), et c'est lui qui donne le chiffre
ci-dessus. La première série garde son utilité, et elle est même le contrôle le plus fort du lot : c'est elle qui
dit que les dix pas sont identiques à ceux d'avant le chantier.

## Résultat du pas 2a (Gulliver 9.0.7, 2026-12-08)

`test_lot_attention()` ajouté à `test_atelier_tampon` : deux lots aux formes de l'attention (H = 8, KVH = 2,
hd = 16, **T = 37**, pris non rond parce que le pas de `P` est la longueur de la leçon et n'est presque jamais
aligné), un lot par groupe de têtes de clés, comparés au même calcul tête par tête par Accelerate.

| Descripteur éprouvé | Résultat |
|---|---|
| opérande gauche dont les matrices **se chevauchent** (`x_matrix = hd`) | accepté, **écart relatif 0** |
| opérande droit **partagé** par les matrices du lot (`w_matrix = 0`) | accepté, **écart relatif 0** |
| **résultat entrelacé** (`y_matrix = hd`) | accepté, **écart relatif 0** |
| `alpha ≠ 1` dans un lot, pas de `P` non aligné | acceptés |

**La parade du plan est donc inutile** : il n'y a pas à dupliquer `k` et `v` par tête de requête, et les 92 Mo de
copies par passe n'auront pas lieu. Le portage peut lire les tampons dans leur disposition d'aujourd'hui.

**Une conséquence du relevé qui change la forme du portage** : comme `k` et `v` sont partagées par groupe, un
**seul** lot de H têtes est impossible — il ferait lire la même tête de clés par les H têtes de requêtes. Le
portage fera donc **KVH lots**, un par groupe, soit 2 à 4 noyaux au lieu de 16 selon le modèle. C'est moins bien
qu'un lot unique, et c'est tout de même la leçon de la 9.0.4 : ce qui coûtait, ce n'étaient pas les seize noyaux
en soi, mais seize noyaux trop petits pour remplir la puce ; un lot de grp têtes est grp fois plus gros.

## Résultat des pas 2b à 2d (Gulliver 9.1.0, 2026-12-08) — la mesure refuse l'étape

Le portage est écrit comme le plan le disait : `produit_gpu_lot()` et `gpu_possible_lot()` dans `calcul`, deux
phases d'attente de plus (`att:attn S`, `att:attn O`), le témoin `ATELIER_ATTN_GPU`, le softmax extrait en une
lambda employée par les deux chemins, et l'aller en **KVH lots** — un par groupe de têtes de clés, puisque
l'épreuve du pas 2a a montré qu'un lot unique est impossible.

**Et la première mesure le refuse.** Relevé à deux pas, témoin dans le même binaire, région de l'aller en temps
mural :

| Chemin | Région de l'aller | Détail |
|---|---|---|
| Processeur (témoin) | **1,061 s** | produits 0,705 s, softmax 0,356 s |
| GPU | **2,067 s** | attentes `att:attn S` 0,814 s + `att:attn O` 0,778 s |

Le GPU met donc **2,3 fois** ce que le processeur mettait sur le même travail, là où le banc de la 9.0.4 promettait
l'égalité sur les scores et +62 % sur la sortie.

**La cause probable est nommée, et le banc en porte la responsabilité** : il groupait les **seize** têtes en un
lot, alors que les clés et les valeurs sont partagées par groupe — sur l'apprenti des mesures, `KVH = 4`, donc
`grp = 4`. Les lots réels font **quatre** têtes, soit quatre fois moins de travail par noyau que ce qui a été
mesuré. C'est la quatrième fois de ce chantier qu'un relevé ne mesure pas ce qu'on croyait, et cette fois la faute
est dans le banc lui-même : il a inventé une disposition que le code n'a pas.

**Une seconde cause reste à écarter** : sous le pipeline des leçons, deux fils encodent sur le même GPU, et
l'attente de l'attention peut inclure le temps passé derrière les produits de l'autre fil. La mesure
`ATELIER_PIPELINE=0` sur les deux chemins le dira, et elle n'a pas été faite.

**Décision** : le témoin est **inversé** — le GPU de l'attention est éteint par défaut, `ATELIER_ATTN_GPU=1`
l'allume. La règle du projet est qu'une optimisation n'est gardée que si elle gagne en mesure alternée ; celle-ci
perd, donc elle ne s'allume pas. Le code est gardé parce que la cause est identifiée et que l'étape 3 s'écrit
dessus.

**Ce qu'il faut mesurer avant d'aller plus loin**, dans cet ordre :

1. `ATELIER_PIPELINE=0` sur les deux chemins, pour séparer « le lot de quatre est trop petit » de « le second fil
   encombre le GPU ». Deux causes très différentes : la première condamne l'approche sur ce modèle, la seconde
   demande seulement de ne pas attendre le GPU au milieu de l'attention.
2. Le banc refait **à la vraie disposition** : des lots de `grp` têtes, et non de `H`. Le chiffre de la 9.0.4 est
   à marquer comme ne décrivant pas le code.
3. Seulement ensuite, l'étape 3 (le retour) ou l'abandon de la voie des lots au profit d'un noyau d'attention
   dérivé d'`attention_nax`, qui traite toutes les têtes en une grille et ne souffre donc pas du partage des clés.

---

## Plan du pas 3 (2026-12-09) — refaire le banc des têtes à la vraie disposition

### Pourquoi ce plan existe

Le banc du pas 0 (`atelier_eleve gemm`, bloc « l'attention tête par tête ») a promis l'égalité sur les scores et
+62 % sur la sortie ; le vrai code, lui, met **2,3 fois** le temps du processeur. L'écart ne vient pas d'une erreur
de portage : il vient de ce que le banc **a mesuré une disposition que le code n'a pas**. Trois différences, toutes
dans le même sens :

| Ce que le banc fait | Ce que le code fait |
|---|---|
| un lot de **H** matrices (16 sur l'apprenti) | **KVH lots de `grp`** matrices (4 lots de 4) |
| matrices de `q` **côte à côte**, saut `T·hd`, `lda = hd` | `q` **entrelacé**, saut `hd`, `lda = Dq = H·hd` |
| une matrice de `k` **par tête**, saut `T·hd` | `k` **partagé** par le groupe, saut `0`, `ldb = Dkv` |
| résultat côte à côte, `ldc = N` | scores côte à côte (`ldc = T`), sortie **entrelacée** (`ldc = Dq`) |

La première différence divise par quatre le travail d'un noyau ; les deux autres changent la localité des lectures,
pour le GPU **comme pour le processeur** — un banc qui range tout côte à côte avantage les deux chemins, mais pas
forcément du même facteur. Tant que le banc mesure l'ancienne disposition, il ne peut servir à rien : ni à décider
du retour (pas 4), ni à comparer un futur noyau dérivé d'`attention_nax`. C'est l'instrument qu'il faut réparer
avant de s'en servir à nouveau.

### Ce que le banc doit mesurer

Pour chacun des quatre cas déjà présents (`scores Q·Kᵀ` et `sortie P·V`, à T = 400 et T = 1 024), **trois** temps
au lieu de deux, sur des tampons aux **vraies** formes (`q` de `T × Dq`, `k` et `v` de `T × Dkv`, `P` de `H × T × T`,
`O` de `T × Dq`) :

1. **processeur** : `pour(H, …)` avec les vrais pas de ligne, comme `calcul` le fait ;
2. **GPU, KVH lots de `grp`** : exactement les deux appels de `produit_gpu_lot()` du code ;
3. **GPU, un lot de H** : l'ancien chiffre, gardé pour **mesurer la perte** due au partage des clés — et marqué
   comme ne décrivant pas le code, puisqu'il ferait lire la même tête de clés par les H têtes de requêtes. Son
   résultat n'est donc **pas** vérifié ; seul son temps a un sens.

### Fichier par fichier, dans l'ordre

Un seul fichier : `gulliver/atelier/eleve.cpp`, dans `banc_gemm()`, bloc des `cas_tete` (lignes ~1898 à ~1985).

1. **Le commentaire d'en-tête du bloc.** Il dit aujourd'hui que « la seule forme qui ait un sens est de grouper
   toutes les têtes dans un seul envoi ». C'est faux depuis l'épreuve du pas 2a : le partage des clés l'interdit.
   Le réécrire pour dire ce que le bloc mesure maintenant, et **pourquoi il a fauté** — un banc qui a menti doit
   porter sa propre histoire, sinon la leçon se perd.
2. **Les tampons.** Remplacer les trois allocations `A`, `B`, `C` de `H` matrices contiguës par cinq tampons aux
   vraies formes, alloués une fois pour les quatre cas (ils ne dépendent que de T) : `q`, `k`, `v` (`T × Dq` et
   `T × Dkv` deux fois), `P` (`H · T · T`), `O` (`T × Dq`). `Dkv = KVH · hd`, lu dans `f`.
3. **Le chemin processeur.** `pour(H, …)` avec `kg = h / grp`, et les mêmes arguments de `mm()` que `calcul` :
   `mm(false, true, T, T, hd, 1, q + h·hd, Dq, k + kg·hd, Dkv, 0, P + h·T·T, T)` pour les scores,
   `mm(false, false, T, hd, T, 1, P + h·T·T, T, v + kg·hd, Dkv, 0, O + h·hd, Dq)` pour la sortie. L'échelle `as`
   reste à 1 : elle ne change rien au temps.
4. **Le chemin « KVH lots »**, les deux appels de `gemm_batch()` recopiés du code, dans une seule liste de
   commandes (le code en ouvre une par région, pas une par groupe).
5. **Le chemin « un lot de H »**, inchangé dans sa forme, mais lisant `q` et `P` à leur vraie disposition
   (`lda = Dq`, saut `hd`) avec `w_matrix = 0` : ainsi la seule chose qui le distingue du chemin 2 est **la taille
   du lot**, et la comparaison des deux isole enfin la cause soupçonnée.
6. **L'affichage.** Une colonne de plus, et le rapport calculé contre le chemin 2 (celui du code), pas contre le
   meilleur des trois : un banc qui affiche le meilleur des trois cacherait de nouveau l'écart.
7. **La vérification.** Écart relatif du chemin 2 contre le chemin 1 seulement, sur `P` puis sur `O`.

### Critères vérifiables

- `cmake --build build/macos-gulliver` sans erreur ni avertissement ;
- `atelier_eleve gemm build/apprentis/granite-4.0-350m-Q8_0.gguf 5` affiche les trois colonnes, et l'écart relatif
  du chemin 2 est de l'ordre de 10⁻⁷ ou moins (MPS ne somme pas dans l'ordre d'Accelerate ; l'épreuve du pas 2a
  donnait 0, mais elle portait sur des tampons neufs, pas sur un `P` rempli par un premier produit) ;
- `atelier_eleve verifier` rend 6,97·10⁻⁷ / 1,1·10⁻⁵ / 0 / 1,26·10⁻¹², **inchangés** ;
- le relevé par lots de `grp` est **cohérent avec la mesure du code** : le temps par couche des deux cas à T = 400,
  multiplié par 28 couches et par le nombre de leçons du pas, doit retrouver l'ordre des 1,59 s d'attente mesurés
  en 9.1.0. S'il ne le retrouve pas, c'est le banc qui a encore tort, et rien ne s'écrit sur sa foi.

### Ce qui pourrait casser ailleurs

- **Rien du chemin de calcul** : `banc_gemm()` est une commande à part, qu'aucun entraînement n'appelle. C'est la
  raison pour laquelle ce pas passe avant le retour : il ne risque rien.
- **La mémoire** : `P` pour H têtes à T = 1 024 fait 16 · 1 024² · 4 = 67 Mo, et le bloc alloue pour T = 1 024 même
  quand il mesure T = 400. Allouer au plus grand T une fois, et n'en lire que le début : 67 Mo sur 64 Go.
- **Le remplissage aléatoire** de `P` avant le cas « sortie » : le vrai `P` est une distribution (positive, de
  somme 1 par ligne), pas du bruit centré. Cela ne change pas le **temps** d'un produit, mais changerait l'échelle
  de l'écart relatif ; à dire dans la sortie plutôt qu'à corriger.

### Première relecture

- **Retiré** : une quatrième colonne « GPU, un noyau par tête » que j'avais prévue. Le pas 0 l'a déjà mesurée et
  condamnée (la latence d'un envoi dépasse le calcul) ; la remesurer coûte du temps de banc et n'éclaire aucune
  décision ouverte.
- **Ajouté** : le dernier critère, celui qui demande au banc de **retrouver la mesure du vrai code**. C'est le seul
  garde-fou contre la faute qui a coûté trois versions : un banc qui ne sait pas reproduire un chiffre déjà connu
  n'a aucune autorité pour en prédire un nouveau.
- **Changé** : le rapport affiché. Je l'avais laissé contre « le meilleur des trois » comme aujourd'hui ; c'est
  précisément la mécanique qui a laissé le chiffre flatteur en tête du relevé.

### Deuxième relecture

- **Ajouté** : au point 5, la précision que le chemin « un lot de H » doit lire **la vraie disposition**. Sans
  elle, la comparaison des chemins 2 et 3 mélangerait deux causes (taille du lot, localité des lectures) et ce
  plan refaisait la faute qu'il prétend réparer.
- **Retiré** : un essai à T = 2 048 que j'avais ajouté « pour voir la pente ». Aucune leçon ne fait 2 048 tokens
  dans cet atelier ; la pente intéressante est entre 400 et 1 024, déjà couverte.
- **Changé** : l'ordre des deux premiers points. Le commentaire passe devant le code, parce que ce qu'il faut
  d'abord fixer, c'est **ce que le bloc prétend mesurer** ; le code suit.

### Troisième relecture

- **Ajouté** : dans « ce qui pourrait casser », la remarque sur la nature de `P` (distribution contre bruit). Elle
  ne change pas la mesure, et c'est justement ce qu'il faut avoir écrit **avant** de lire un écart relatif
  inhabituel, pour ne pas le prendre pour un défaut du GPU.
- **Retiré** : du point 3, une variante du chemin processeur « sur un seul cœur, pour voir le gain brut ». Le
  commentaire du pas 0 dit déjà pourquoi c'est trompeur, et la relire ici affaiblirait la règle.
- **Changé** : le critère de l'écart relatif, passé de « 0 » à « de l'ordre de 10⁻⁷ ou moins ». Exiger zéro aurait
  fait échouer le pas sur une attente que l'épreuve du pas 2a ne soutient pas : elle comparait un produit unique
  sur des tampons neufs, pas une chaîne de deux produits.

### Quatrième relecture, écrite après la mesure du pipeline

Elle n'était pas prévue, et la mesure 1 l'a rendue nécessaire : les deux causes jouent, et **le pas entier ne se
comporte pas comme la région**.

- **Ajouté** : un quatrième chemin au banc, « KVH lots mais tout contigu » (requêtes recopiées côte à côte pour les
  scores, sortie écrite côte à côte pour P·V). La mesure du code donne la sortie P·V **1,8 fois** plus chère que
  les scores (0,650 s contre 0,366 s sans pipeline) à travail rigoureusement identique, et son résultat entrelacé
  est le seul suspect. Sans cette colonne, le banc n'aurait pas pu départager la taille du lot de l'entrelacement.
- **Changé** : le critère de cohérence avec le vrai code. Il demandait de « retrouver l'ordre des 1,59 s d'attente
  mesurés en 9.1.0 » ; ce chiffre était celui du pipeline allumé, où l'attente inclut le temps passé derrière
  l'autre fil. C'est à **1,016 s**, l'attente sans pipeline, que le banc doit se comparer.
- **Retiré** : rien.

## Résultat du pas 3 (Gulliver 9.1.1, 2026-12-09) — la voie des lots est close, et on sait pourquoi

### La mesure du pipeline (douze relevés, quatre configurations, trois tours)

Deux pas, `ATELIER_PROFIL=1 ATELIER_PAS=2`, apprenti Granite 4.0 350M, 4 788 leçons avec distributions, charge 1,7
à 4,2, même séance, configurations alternées.

| Configuration | Pas entier | tokens/s | Région de l'aller | Attente scores | Attente sortie |
|---|---|---|---|---|---|
| pipeline, processeur | 7,830 / 7,874 / 7,924 s | 1 540 / 1 532 / 1 522 | 1,057 / 1,091 / 1,081 s | — | — |
| pipeline, GPU | 7,835 / 8,004 / 8,226 s | 1 539 / 1 507 / 1 466 | 1,988 / 2,066 / 2,168 s | 0,755 / 0,786 / 0,838 s | 0,780 / 0,810 / 0,869 s |
| séquentiel, processeur | 11,902 / 13,398 / 11,860 s | 1 013 / 900 / 1 017 | 0,989 / 1,125 / 0,977 s | — | — |
| séquentiel, GPU | 11,390 / 11,428 / 11,733 s | 1 059 / 1 055 / 1 028 | 1,472 / 1,525 / 1,563 s | 0,358 / 0,363 / 0,378 s | 0,616 / 0,655 / 0,680 s |

Ce qu'elle dit, et c'est **plus nuancé que le relevé d'hier** :

1. **Les deux causes existent.** Sans pipeline, la région de l'aller passe de 0,983 à 1,498 s (×1,52) ; avec
   pipeline, de 1,076 à 2,074 s (×1,93). Le second fil **double** l'attente des scores (0,793 contre 0,366 s) et
   laisse celle de la sortie presque intacte (0,820 contre 0,650 s) : il encombre bien le GPU, mais il n'explique
   qu'un tiers de l'écart.
2. **Le pas entier ne suit pas la région.** Avec le pipeline, la configuration réelle, le pas passe de **7,876 à
   8,022 s** en moyenne : le GPU **perd 1,8 %** (1 531 → 1 504 tokens/s), là où la région perd 0,998 s. Les cœurs
   rendus pendant l'attente servent donc à quelque chose — presque assez pour annuler le retard, pas assez pour
   gagner. Sans pipeline, c'est l'inverse : le pas gagne 3 % (11,881 → 11,517 s, le tour 2 du témoin écarté comme
   aberrant à 13,398 s), alors que la région perd 0,515 s.
3. **La justesse est parfaite** : perte 2,3351 puis 2,2702, accord 53,80 puis 54,98 %, norme des gradients 32,309
   puis 33,078 — **identiques chiffre pour chiffre** entre les deux chemins, aux douze relevés. Le critère de
   0,0001 de perte était large : MPS, sur ces formes, somme comme Accelerate.

### Le banc réparé, et le verdict

`atelier_eleve gemm build/apprentis/granite-4.0-350m-Q8_0.gguf 5`, charge 3,2, quatre chemins à la disposition
du code :

| Configuration | T | processeur | 4 lots de 4 (le code) | 1 lot de 16 | 4 lots contigus | rapport | ms/couche |
|---|---|---|---|---|---|---|---|
| scores Q·Kᵀ | 400 | 1 219 GF/s | **306 GF/s** | 565 GF/s | 395 GF/s | ×0,25 | 1,07 ms |
| sortie P·V | 400 | 1 431 GF/s | **312 GF/s** | 1 402 GF/s | 655 GF/s | ×0,22 | 1,05 ms |
| scores Q·Kᵀ | 1 024 | 1 873 GF/s | **1 477 GF/s** | 3 232 GF/s | 2 652 GF/s | ×0,79 | 1,45 ms |
| sortie P·V | 1 024 | 1 804 GF/s | **1 059 GF/s** | 1 114 GF/s | 949 GF/s | ×0,59 | 2,03 ms |

Écart relatif du chemin du code contre le processeur : **0,0e+00** aux quatre cas — la justesse des douze relevés
n'était pas un hasard.

**La cause principale est la taille du lot, et le banc de la 9.0.4 mesurait bien ce qu'il annonçait — pour une
disposition interdite.** À T = 400, passer de quatre têtes par lot à seize fait ×1,85 sur les scores et **×4,49**
sur la sortie. C'est exactement le chiffre qui avait promis l'égalité et les +62 % : 1 402 GF/s contre 1 431 au
processeur. Mais GQA l'interdit, puisque les quatre têtes d'un groupe partagent une tête de clés.

**L'entrelacement est une cause secondaire, et elle est réelle** : rendre les matrices contiguës fait ×1,29 sur les
scores et **×2,10** sur la sortie — ce qui explique enfin pourquoi la sortie coûtait 1,8 fois les scores dans le
relevé à travail identique. Elle ne suffit pourtant pas : 655 GF/s contre 1 431 au processeur, et la recopie
resterait à payer (1,6 Mo par couche, de l'ordre du centième de milliseconde).

**Le banc reste à prendre avec prudence sur l'absolu** : 2,12 ms par couche aux deux cas de T = 400, soit 1,90 s
pour les 896 passages d'un relevé à deux pas, contre 1,016 s mesurés dans le code. Les leçons font 351 tokens en
moyenne et non 400, ce qui en explique un quart (0,77 en T²) ; le reste ne l'est pas, et le banc est donc
**pessimiste** pour le GPU — il ne retient que le meilleur de cinq essais, mais attend chaque chemin séparément là
où le code enchaîne. La hiérarchie des quatre colonnes, elle, est franche (facteurs 1,3 à 4,5) et c'est elle qui
décide.

### Décision : le pas de l'attention de X9 est clos

La voie des lots **ne peut pas gagner à la longueur des leçons de cet atelier**, et ce n'est plus une hypothèse :
le code tourne à un quart du débit du processeur sur ces formes, parce qu'un lot de quatre matrices de 400 × 400 × 64
ne remplit pas cette puce. Le témoin reste **éteint**.

**Le retour n'est pas porté**, et c'est la mesure qui l'évite : ses quatre produits ont les mêmes formes et le même
partage des clés que ceux de l'aller. Les porter serait écrire, mesurer et éteindre une seconde fois le même code.
C'est le premier pas de ce chantier qu'on s'épargne **parce que** le banc est maintenant juste.

**Le code du portage est gardé** : il est exact au bit près, il porte son témoin, il n'ajoute rien au chemin
ordinaire, et il est la base des deux seules suites que la mesure laisse ouvertes :

1. **un atelier à longues leçons** : à T = 1 024, le chemin du code est déjà à ×0,79 et ×0,59, et la pente va dans
   le bon sens ;
2. **un noyau qui traite toutes les têtes en une grille**, comme `attention_nax` (`engine/metal_kernels_nax.metal`,
   dérivé de MLX, licence MIT), que le partage des clés ne gêne pas du tout — mais il demanderait aussi la dérivée
   du softmax causal en Metal, et le critère de justesse du chantier passerait du bit à la tolérance.

Aucune des deux ne se justifie aujourd'hui : l'attention de l'aller ne pèse que 1,08 s sur les 7,88 s du pas
(13,7 %), le chantier X9 est dans ses rendements décroissants depuis l'étape 10, et son plus gros gain (le
pipeline, +39,1 %) est venu de l'organisation, non du portage.
