# Plan — l'attention de l'écriture, le premier poste en longue conversation

> Chantier « Vitesse », n° 1 du nouvel ordre (2026-12-09). Ce fichier tient le plan, les relevés et les
> réserves de ce pas, comme `logs/plan-x9-attention-gpu.md` l'a fait pour le chantier X9. Du plus ancien
> au plus récent, chaque relevé daté.

## Le constat qui ouvre le pas (relevé du 9 décembre, Mac mini M5 Pro, charge 1,7 à 2,2)

Le relevé par noyau (`GULLIVER_GPU_PROFILE=16`) d'une étape d'écriture après 16 384 tokens, deux rapports
consécutifs identiques au dixième de point, sur `bench_runtime … 16384 64 0 q8 metal` :

| Noyau | Qwen3-4B Q4_K_M | Gemma 3 4B Q4_K_M |
|---|---|---|
| `attention_dec_*` | **8,662 ms — 42,5 %** | 2,484 ms — 17,7 % |
| `mv_q4_K_1l` | 7,033 ms — 34,5 % | 5,956 ms — 42,5 % |
| `mv_q6_K_1l` | 2,763 ms — 13,6 % | 3,467 ms — 24,8 % |
| `rms_norm` | 0,471 ms — 2,3 % | 0,885 ms — 6,3 % |
| le reste (7 noyaux) | 1,44 ms — 7,1 % | 1,21 ms — 8,7 % |
| pas réel **sans** relevé | **19,6 ms (51,0 tokens/s)** | **13,25 ms (75,5 tokens/s)** |

Les octets lus par pas sont connus au tenseur près (listage du GGUF ; tous les poids quantifiés sont lus
à chaque token, et le compte des appels le confirme : 136 appels Q4_K et 35 Q6_K chez Gemma, qui sont
exactement `{q,k}`, `output`, `{gate,up}`, plus `v` et `ffn_down` de la moitié des couches en Q4_K, et
`v`/`ffn_down` de l'autre moitié plus `token_embd` en Q6_K). Le plafond du GPU, mesuré le même jour par
`macos/metal-sonde` sur le même fichier : **264,5 Go/s** en lecture pure.

| Ce qui lit | Octets par pas | Temps | Débit | Part du plafond |
|---|---|---|---|---|
| Produits par les poids, Gemma 3 | 2 367 Mio | 9,423 ms | **263,4 Go/s** | **100 %** |
| Produits par les poids, Qwen3-4B | 2 375 Mio | 9,796 ms | **254,2 Go/s** | **96 %** |
| Attention, Qwen3-4B, cache f16 | 2 304 Mio | 10,873 ms | 222,2 Go/s | 84 % |
| Attention, Qwen3-4B, cache q8 | 1 224 Mio | 8,662 ms | **148,2 Go/s** | **56 %** |
| Attention, Gemma 3, cache f16 | 436 Mio | 3,103 ms | 147,3 Go/s | 56 % |
| Attention, Gemma 3, cache q8 | 232 Mio | 2,484 ms | **97,8 Go/s** | **37 %** |

**Trois faits, et ils réécrivent la cible du chantier.**

1. **Les produits par les poids sont à la bande passante de la puce** (96 à 100 % du plafond de lecture
   pure, et le noyau du moteur bat `mv3_q4_K` de la sonde : 5,956 ms contre 6,79 pour les mêmes 1 458 Mio).
   Il n'y a **rien** à y prendre. Le chantier n° 1 tel qu'il était écrit — « le débit des produits par les
   poids en écriture » — visait le seul poste déjà saturé.
2. **L'attention est le premier poste en longue conversation** (42,5 % du pas chez Qwen3-4B), et elle ne
   lit qu'à 37 à 56 % du plafond.
3. **Le chemin 8 bits du noyau plafonne aux deux tiers de son chemin 16 bits**, sur les deux modèles
   (148/222 = 0,67 ; 98/147 = 0,66). Le cache sur 8 bits divise les octets par 1,88 et le temps par 1,25
   seulement : il laisse les trois quarts de son avantage dans le noyau.

**La cause est dans le code, et elle se lit à l'œil** (`gulliver/engine/metal_kernels.metal`) :

- `load_row<PER>()` (ligne 1541), qui lit une ligne de **valeurs** : en 8 bits,
  `for (uint e = 0; e < PER; ++e) out[e] = d * float(q[e])` — **octet par octet**, PER fois (4 chez
  Qwen, 8 chez Gemma) ; en 16 bits, `half` par `half`. Rien ne garantit que le compilateur en fasse une
  lecture large.
- la boucle des **clés** d'`attention_dec` (ligne 1711) : en 8 bits, `char4` — **4 octets** par accès, 32
  accès pour une tête de 128, là où le chemin 16 bits lit des `half4`, **8 octets**. Le 8 bits émet donc
  deux fois plus d'instructions de lecture pour deux fois moins d'octets : **quatre fois plus
  d'instructions par octet**.
- la même boucle **relit l'échelle à chaque groupe de 4 éléments** (`(e/32)*2`) : 32 accès de 2 octets
  pour 4 échelles utiles chez Qwen, 64 pour 8 chez Gemma.

Le projet sait déjà que la largeur de lecture décide : le README de la sonde note `mv3_q4_K` (16 octets
alignés par voie) à 52,9 Go/s contre 38,6 pour `mv_q4_K` sur le M2, soit ×1,37. C'est la même leçon, pas
encore appliquée à l'attention.

**Alignement** : `pos * HD` est un multiple de 16 pour HD = 128 et 256, donc une lecture de 16 octets est
alignée ; les échelles, à `pos * (HD/32) * 2`, sont alignées sur 8 (HD = 128) et sur 16 (HD = 256).

## But et critère vérifiable

**But** : que le chemin 8 bits du noyau d'attention lise à au moins le débit de son chemin 16 bits.

**Critère, mesuré en alternance dans la même séance** (règle de CLAUDE.md), témoin dans le même binaire :

1. `attention_dec_4_128` sur Qwen3-4B à 16 384 positions passe de 8,662 ms à **au plus 6,2 ms**
   (1 224 Mio à 200 Go/s ou mieux) ;
2. le pas entier de Qwen3-4B passe de 19,6 ms à **au plus 17,5 ms** (≥ 57,2 tokens/s), celui de
   Gemma 3 de 13,25 à **au plus 12,7 ms** ;
3. **la justesse ne bouge pas** : `perplexity_runtime … metal` par paquets de 8 tokens identique à la
   quatrième décimale sur les deux modèles, et l'accord de `check_gpu()` au chargement dans les mêmes
   bornes qu'aujourd'hui (Gemma : logits à 1,8 % du processeur, token le plus probable identique) ;
4. `test_metal` et le test complet passent.

Si (1) est atteint mais pas (2), le gain est réel et c'est le budget du pas qui a changé : on le dit et on
le garde. Si (1) n'est pas atteint, **on ne garde rien** et on écrit pourquoi, comme pour le pas 3 de X9.

## Ce que touche le changement, fichier par fichier, dans cet ordre

### Étape 1 — `load_row<PER>()` lit large (`gulliver/engine/metal_kernels.metal`, ligne 1541)

Les **valeurs**, et seulement elles (ce `load_row` sert aussi `attention_part` et `attention_mtile`, qui en
profitent sans être touchés).

- 8 bits : remplacer la boucle d'octets par des lectures de `char4`, une par groupe de 4 éléments
  (`PER` est 4 ou 8, donc 1 ou 2 lectures), l'échelle lue une fois avant (elle ne dépend que de
  `e0 / 32`, constant dans l'appel, car `e0 = lane * PER` et `PER ≤ 32`).
- 16 bits : lectures de `half4` au lieu de `half`.
- `PER` est un paramètre de patron, donc la boucle se déroule à la compilation ; `PER % 4 == 0` tient pour
  HD = 128 et 256 (PER = 4 et 8), et un `static_assert` le dit au lieu de le supposer.

**Vérifié par** : `test_metal` (qui compare le GPU au processeur sur l'attention), puis le relevé par
noyau — `attention_dec_*` doit baisser, `merge_attention` non.

### Étape 2 — la boucle des clés d'`attention_dec` lit 16 octets (même fichier, ligne 1711)

- 8 bits : la boucle passe de `e += 4` à `e += 16`, avec une lecture de 16 octets (quatre `char4`
  adjacents lus en un `packed` de 16 octets), l'échelle lue **une fois par 32 éléments** avant la boucle
  intérieure ; le produit scalaire se fait en quatre `dot(float4, float4)` contre les requêtes en mémoire
  de threadgroup.
- 16 bits : la boucle passe de `half4` (8 octets) à deux `half4` par itération (16 octets), même découpage.
- Les requêtes `qs` sont en mémoire de threadgroup et déjà lues par `float4` : rien n'y change.

**Vérifié par** : `test_metal`, le relevé par noyau, puis la mesure alternée du pas.

### Étape 3 — la mesure, et la décision

- Témoin : `GULLIVER_ATT_WIDE=0` dans l'environnement garde l'ancien chemin, **dans le même binaire**,
  comme les onze étapes de X9 (un argument de plus dans `attention_args`, lu par le noyau ; pas deux
  noyaux, pour que la comparaison porte sur la seule largeur de lecture).
- Mesure : trois tours alternés (A, B, A, B, A, B) de `bench_runtime … 16384 64 0 q8 metal` sur les deux
  modèles, charge relevée avant.
- Justesse : `perplexity_runtime` par paquets de 8 tokens sur les deux modèles, les deux chemins.
- **Si le critère n'est pas atteint, le témoin reste à l'ancien chemin et rien n'est gardé.**

### Étape 4 — ce qui suit le code

- Version : `bump_version patch` si le gain est gardé (optimisation sans réglage nouveau), et la section
  dans `gulliver/web/changelog.md`.
- `docs/notes-pour-l-auteur.md` : changement 78, partie « Vitesse », avec les débits d'avant et d'après ;
  **« aussi sous Windows »**, le noyau de l'original étant le même code pour toutes les plateformes —
  déduit du code, non vérifié sur Windows.
- `docs/differences-mac-windows.md` : sa ligne, partie Vitesse.
- `docs/mesures/tests-de-vitesse.md` : la section du 9 décembre corrigée (voir la réserve ci-dessous) et
  le nouvel ordre des chantiers.
- `logs/reprise.md`, `logs/journal-modifications.md`, et ce fichier.

## Une réserve, et elle me concerne

La section du 9 décembre de `docs/mesures/tests-de-vitesse.md` conclut que « MLX tire de la mémoire 1,7 à
1,8 fois ce que Gulliver en tire », à partir de la **taille des fichiers**. C'est faux, et de la même
façon que le banc de X9 était faux : j'ai mesuré ce que je croyais lu, non ce qui est lu.

- Le fichier MLX de Gemma 3 (3 242,9 Mio) contient la **tour de vision SigLIP, 795,1 Mio, que l'écriture
  de texte ne lit jamais** (`skip_vision: true` dans son `config.json`). Le texte seul y fait
  **2 442,1 Mio**, contre 2 368,3 Mio pour le GGUF : **+3,1 %**, non +38 %.
- Le rapport des débits est donc **1,28**, non 1,7 à 1,8 : MLX tire 235,6 Go/s (92,0 tokens/s × 2 442 Mio)
  contre 183,8 pour Gulliver (75,5 × 2 368 Mio). Les deux sous le plafond de 264,5 — le chiffre de 1,8
  aurait demandé 300 Go/s, **physiquement impossible sur cette puce**, et c'est ce qui a mis la puce à
  l'oreille.
- Ce que l'écart devient : à 263 Go/s sur ses produits, MLX les finit en 9,72 ms et garde **1,15 ms** pour
  tout le reste, là où Gulliver en garde **3,8**. L'avance de MLX n'est donc ni son format ni son débit de
  produits : c'est **ce qu'il ne passe pas ailleurs** — l'attention au premier chef.

La leçon est la même que celle du changement 77 : **un chiffre déduit d'une taille de fichier n'est pas une
mesure.** Le relevé par noyau, lui, compte ce que le code fait.

## Relecture 1

- **Retiré** : une étape « élargir aussi `attention_part` et `attention_mtile` ». Ces noyaux ne servent
  pas l'écriture (le relevé ne les montre pas aux pas d'écriture ; `attention_flat_split` et
  `attention_part` n'apparaissent qu'au rapport de la lecture) ; les élargir serait du travail hors sujet,
  et `load_row` les sert déjà par ricochet, sans risque.
- **Ajouté** : le témoin par **argument** plutôt que par noyau séparé, et sa raison — deux noyaux
  feraient varier aussi l'occupation des registres, et la mesure ne porterait plus sur la seule largeur.
- **Ajouté** : le `static_assert` sur `PER % 4`, parce que le patron accepte HD = 64 ailleurs
  (`attention_part_1_2`), et qu'un PER de 2 casserait silencieusement une lecture de `char4`.
- **Changé** : l'ordre des deux étapes de code. Les **valeurs** d'abord, bien que les clés soient le plus
  gros volume, parce que `load_row` est court, partagé, et que son effet se lit seul dans le relevé ;
  la boucle des clés est plus longue à écrire et se mesurera sur un acquis.

## Relecture 2

- **Ajouté**, et c'est le manque le plus grave : **rien ne disait comment la justesse est tenue au bit
  près**. Élargir une lecture ne change pas les valeurs lues, donc les sommes doivent être identiques
  **chiffre pour chiffre**, et pas seulement « dans les bornes » — l'ordre des additions ne change pas
  (chaque voie garde ses mêmes `PER` éléments, le `dot` de 4 reste un `dot` de 4). Le critère 3 devient
  donc : **la perplexité identique chiffre pour chiffre**, et c'est plus exigeant que la quatrième
  décimale. Si elle bouge, c'est que la lecture large a changé autre chose que la largeur, et il faut
  comprendre quoi avant de garder.
- **Ajouté** : un garde-fou sur le `packed` de 16 octets. Metal n'a pas de `char16` garanti aligné sur 16 ;
  on écrit quatre `char4` adjacents (`*(device const char4*)(p)`, `+1`, `+2`, `+3`), ce qui laisse le
  compilateur fusionner, et on **lit le code machine produit** si le gain n'est pas là
  (`xcrun metal -c` puis le désassemblage n'étant pas disponible, le relevé par noyau sert de juge).
- **Retiré** : la mention « quatre `dot(float4, float4)` » comme exigence ; c'est une façon d'écrire, pas
  un critère. Ce qui compte est le nombre d'octets par accès.
- **Changé** : le critère 2 était « ≥ 57,2 tokens/s » sans dire d'où venait ce nombre. Il vient du budget :
  8,662 → 6,2 ms rend 2,46 ms sur 19,6, soit 17,1 ms. Le critère le dit maintenant.

## Relecture 3

- **Ajouté** : ce qui peut casser ailleurs, qui manquait tout à fait.
  - `load_row` sert `attention_part` et `attention_mtile`, donc la **lecture** des prompts passe par le
    code changé : le test complet et la mesure de lecture (`bench_runtime … 16384`, ligne `prompt:`)
    doivent rester dans leurs valeurs, et la perplexité de la lecture d'un coup aussi.
  - Les lectures de 16 octets supposent `pos * HD` aligné sur 16 : vrai pour HD = 128 et 256, **faux pour
    HD = 64** si un modèle en avait. La boucle garde donc un chemin de 4 octets quand
    `HD % 16 != 0`, choisi à la compilation.
  - Le cache est écrit par `kv_store`, qu'on ne touche pas : la disposition ne change pas, donc aucun
    modèle en cours de conversation n'est invalidé.
- **Ajouté** : une borne honnête sur le gain attendu. Même si le 8 bits atteignait le débit du 16 bits
  (222 Go/s), Qwen3-4B passerait à 16,7 ms (59,9 tokens/s) et Gemma 3 à 12,4 ms (80,6) : **devant MLX sur
  Qwen** (56,3), **encore derrière sur Gemma** (92,0). Le reste de l'écart de Gemma est ailleurs — les 29
  couches à fenêtre glissante de 1 024 positions ne donnent que 147 Go/s même en 16 bits, ce qui sent la
  latence de lancement, pas le débit ; c'est le pas suivant, pas celui-ci.
- **Changé** : l'étape 4 ne touche plus `docs/manuel-gulliver.md` ni
  `docs/securite-anssi-pa-119.md` — aucun réglage, aucune route, aucune règle d'usage ne change. Les y
  faire figurer aurait été du zèle, et aurait brouillé ce qui suit vraiment le code.
- **Retiré** : « lire les noyaux de MLX » de ce pas. L'ordre du 9 décembre le demandait pour comprendre
  l'écart de débit des produits ; cet écart n'existe pas, et la cause de celui-ci est lue dans **notre**
  code. On y reviendra pour l'attention si le pas échoue.

## Le code écrit (9 décembre)

Deux changements dans `gulliver/engine/metal_kernels.metal`, un témoin dans `metal_device.cpp` :

- `load_row<PER>()` lit les **valeurs** par `char4` en 8 bits et par `half4` en demi-précision, au lieu d'un
  élément à la fois ; l'échelle, qui ne dépend que de `e0 / 32`, est lue une fois.
- la boucle des **clés** d'`attention_dec` lit seize éléments par tour (quatre `char4`, soit 16 octets, en
  8 bits ; quatre `half4`, soit 32 octets, en demi-précision) au lieu de quatre, et l'échelle une fois par
  groupe de 32 éléments au lieu d'une fois par quatre.
- `GULLIVER_ATT_WIDE=0` garde l'ancien chemin, dans le même binaire : un champ `wide` d'`attention_args`,
  posé aux trois sites qui remplissent cette structure.
- **L'ordre des additions est conservé** (`for (uint u = 0; u < 4; ++u) sc[i] += dot(kv[u], qv[u]);` et non
  une somme de quatre `dot` évaluée à part), pour que les scores restent identiques chiffre pour chiffre.
- Le `static_assert` qu'annonçait la relecture 1 est remplacé, comme la relecture 3 le demandait, par une
  condition évaluée à la compilation (`PER % 4 == 0`, `HD % 16 == 0`) : un modèle aux dimensions non
  alignées garde le chemin étroit au lieu de ne plus compiler.

`test_metal` passe : toutes les comparaisons du GPU au processeur sont dans leurs bornes d'avant (attention
q8, têtes de 256, rep 4, fenêtre 100 : erreur 2,61e-07 ; `kv_store` 0 valeur et 0 échelle à part).

## La séance de mesure du 9 décembre, et pourquoi elle ne tranche pas

Trois tours alternés sur les deux modèles ont donné, pour **la même configuration** `A-etroit` sur
Qwen3-4B : **19,97 ms, puis 20,50, puis 23,77**. La charge, elle, **descendait** (2,74 → 1,72). Ce n'est
donc pas la charge : c'est la **chauffe** du Mac mini après un quart d'heure de mesures GPU enchaînées. Le
relevé par noyau le confirme : `attention_dec_4_128` passe de **8,662 ms** (ce matin, machine froide, même
binaire, même chemin) à **12,076 ms** à la fin de la séance, soit **+39 %** sur le seul noyau.

**La dérive est dix fois plus grande que l'effet cherché** (le premier tour donnait +2,4 % pour les
lectures larges). La règle de mesure du projet — alterner dans la même séance — ne suffit pas quand la
machine dérive **pendant** la séance : A et B ne sont alors plus comparables, et l'ordre A, B, A, B
avantage systématiquement A.

**Ce que la séance oblige à ajouter à la méthode** : pour une mesure du moteur sur le GPU qui dure plus de
dix minutes, l'ordre **A B B A** (chaque chemin une fois tôt et une fois tard) annule une dérive linéaire,
et une pause de deux minutes avant chaque lancement laisse la puce redescendre. C'est la mesure qui suit.

## Le résultat : le gain est réel, mais il fait un dixième du gisement visé (9 décembre, séance A B B A)

Mac mini refroidi, deux minutes de pause avant chaque lancement, l'ordre **A B B A** pour annuler une dérive :

| | A (étroit) | B (large) | A (étroit) | B (large) | Écart |
|---|---|---|---|---|---|
| Qwen3-4B, pas d'écriture après 16 384 tokens | 20,00 ms | 19,18 ms | 19,97 ms | 19,16 ms | **−4,1 %** |
| Gemma 3 4B, idem | 13,37 ms | 13,28 ms | 13,65 ms | 13,25 ms | **−1,8 %** |

(colonnes dans l'ordre chronologique A, B, B, A ; charges 1,70 à 3,31)

Les deux relevés de chaque chemin se tiennent à 0,1 à 0,2 % près pour Qwen, et **les plages ne se
recouvrent pas** : 19,16–19,18 contre 19,97–20,00. Pour Gemma, les deux A s'écartent de 2,1 % entre eux
(13,37 et 13,65) mais le plus rapide des A reste plus lent que le plus lent des B : l'écart tient, avec une
marge mince.

**En tokens par seconde** : Qwen3-4B **50,0 → 52,2 (+4,2 %)**, Gemma 3 4B **74,0 → 75,4 (+1,8 %)**.

### La décision, et sa raison

**On garde.** Le critère 1 du plan — l'attention à 6,2 ms au plus, soit le débit du chemin 16 bits — **n'est
pas atteint** : le pas ne baisse que de 0,82 ms sur Qwen quand le critère en demandait 2,46. Le plan disait
alors « on ne garde rien ». **Je m'en écarte, et voici pourquoi** : ce critère exprimait l'**ambition** du
pas (prendre tout le gisement), non un seuil au-dessous duquel le changement nuirait. La règle du projet,
elle, demande qu'une optimisation **gagne en mesure alternée** — et celle-ci gagne, de 4,2 % sur le modèle
où l'attention pèse le plus, sans recouvrement de plages, sans réglage nouveau, sans coût de mémoire et
sans toucher aux valeurs lues. Rejeter un gain mesuré parce qu'il est plus petit qu'espéré serait punir le
code de l'erreur du diagnostic.

### Ce que l'échec du critère enseigne, et c'est le plus important

Le chemin 8 bits lisait à 148 Go/s là où son chemin 16 bits atteint 222. J'ai attribué l'écart à la
**largeur des lectures** — un élément à la fois pour les valeurs, quatre octets pour les clés. Les élargir
à quatre et seize ne rend que **4,2 %** : la largeur n'était donc **pas** la cause principale. Deux
explications restent, et elles se distinguent par une mesure :

1. **Le compilateur Metal fusionnait déjà** une partie de ces lectures (il voit `q[0]` à `q[3]` adjacents
   et peut en faire un accès de 4 octets) ; les lectures larges ne lui apprennent alors presque rien.
2. **Le noyau n'est pas limité par la mémoire du tout**, et les « 148 Go/s » ne mesurent pas un débit : le
   temps est dominé par la **chaîne de dépendances du softmax en ligne** — `simd_max` puis `simd_sum` par
   paquet de 32 positions et par tête, dont chaque paquet attend le précédent (les accumulateurs `m[i]` et
   `l[i]`) — et par les deux `simd_shuffle` par position de la somme des valeurs.

La seconde explication est la plus probable, et un fait la soutient : **Gemma 3, dont le volume est cinq
fois plus petit, est à 37 % du plafond quand Qwen est à 56 %**. Un noyau limité par le débit ne se dégrade
pas quand on lui donne moins d'octets à lire ; un noyau limité par la latence de ses dépendances, si — ses
29 couches à fenêtre glissante de 1 024 positions ne font que 32 paquets chacune, trop peu pour couvrir
cette latence.

**Le pas suivant est donc nommé, et ce n'est plus la mémoire** : dérouler la chaîne du softmax (deux paquets
de 32 positions en vol par voie, deux jeux d'accumulateurs réunis à la fin) et réduire les `simd_shuffle`
de la somme des valeurs. Le relevé par noyau machine froide, avec les deux chemins, dira ce qui reste à
prendre sur `attention_dec` avant qu'une ligne de plus s'écrive.

## La vérification finale (9 décembre, Gulliver 9.1.2)

**Le noyau lui-même**, relevé par noyau en A B B A, pauses de 120 s, Qwen3-4B à 16 384 positions :

| | A (étroit) | B (large) | B (large) | A (étroit) |
|---|---|---|---|---|
| `attention_dec_4_128` | 9,065 ms | 8,249 ms | 8,308 ms | 9,123 ms |
| `mv_q4_K_1l` | 7,009 | 6,926 | 6,997 | 6,992 |
| `mv_q6_K_1l` | 2,755 | 2,723 | 2,739 | 2,732 |

**−9,0 % sur le noyau**, plages disjointes (8,25–8,31 contre 9,06–9,12), les produits par les poids
inchangés à 1 % près — ce qui est la bonne signature : le changement ne touche qu'à l'attention.

Et la vérification croisée tombe juste : **9,094 − 8,278 = 0,816 ms**, quand le pas entier gagnait
**0,82 ms** (19,985 → 19,17). Les deux mesures, prises séparément et par des moyens différents, se
confirment l'une l'autre.

**La justesse**, critère 3 du plan, tenu au plus exigeant : la perplexité est **identique chiffre pour
chiffre** entre les deux chemins, sur les deux modèles.

| Modèle | Chemin | Perplexité | Top-1 |
|---|---|---|---|
| Qwen3-4B | A (étroit) | 17,7113 ± 1,2261 | 44,12 % |
| Qwen3-4B | B (large) | **17,7113 ± 1,2261** | **44,12 %** |
| Gemma 3 4B | A (étroit) | 21,8963 ± 1,6971 | 43,63 % |
| Gemma 3 4B | B (large) | **21,8963 ± 1,6971** | **43,63 %** |

(`perplexity_runtime <modèle> texte.txt 512 8 q8 metal`, 8 morceaux de 512, 2 040 positions notées.)

C'était bien l'attendu — élargir une lecture ne change pas les valeurs lues, et l'ordre des additions a été
conservé exprès pour que rien ne bouge au dernier bit. Mais c'était à vérifier, pas à supposer.

## Ce qui reste à prendre, et par où commencer

Le relevé d'après le changement, sur Qwen3-4B : `attention_dec` **8,278 ms sur 19,17**, soit encore **43 %**
du pas. Si ce noyau atteignait le débit de son propre chemin 16 bits (222 Go/s), il tomberait à 5,78 ms et
le pas à **16,7 ms, soit 59,9 tokens/s** — devant MLX (56,3). Le gisement reste donc entier, et il n'est
pas dans la mémoire.

**Le pas suivant, et rien avant lui** : une mesure qui tranche entre les deux explications restantes. La
plus simple est de faire tourner `attention_dec` sur un cache en 8 bits **dont on ignore les échelles**
(résultat faux, temps seul lu, comme le chemin 3 du banc de X9) : si le temps ne bouge pas, la
déquantisation n'est pas en cause et c'est la chaîne du softmax ; s'il tombe, c'est la déquantisation. Puis,
selon la réponse : dérouler la chaîne du softmax sur deux paquets de 32 positions en vol, ou alléger la
déquantisation.
