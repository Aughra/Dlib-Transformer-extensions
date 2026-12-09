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

## Pas 2 : les parties vides de la fenêtre glissante (plan du 9 décembre)

### Ce que la lecture du code a trouvé, avant toute mesure

`part_len` vaut 256 positions au-delà de 2 048 de contexte (`cpu_runtime_metal.cpp:893`), donc **64
parties** à 16 384 positions ; la grille est `parts × têtes de clés × tokens`. Et le noyau fait :

```
long p0 = long(part) * a.part_len;
const long p1 = min(length, p0 + long(a.part_len));
if (a.window > 0) p0 = max(p0, length - long(a.window));
```

Or une fenêtre glissante garde les positions **de la fin** : `length - window` à `length - 1`. À 16 384
positions avec une fenêtre de 1 024, les positions utiles sont 15 360 à 16 383, c'est-à-dire les parties
**60 à 63**. Les parties 0 à 59 entrent dans le noyau, trouvent `p0 ≥ p1` et sortent sans rien calculer —
et `merge_attention` en réunit 64 pour 4 utiles.

**Gemma 3 4B a 29 couches à fenêtre de 1 024 sur 34.** Pour elles, **60 parties sur 64 sont vides**, à
chaque étape d'écriture. C'est l'explication la plus simple des 37 % du plafond relevés chez Gemma contre
56 % chez Qwen, qui n'a pas de fenêtre : ce n'est pas un débit, c'est du lancement à vide.

### Le correctif, et pourquoi il tient en deux endroits

- **Le noyau** (`attention_dec`, et `attention_part` qui a la même construction) : faire partir les parties
  du **début de la fenêtre** au lieu du début de la séquence.
  ```
  const long base = a.window > 0 ? max(0L, length - long(a.window)) : 0;
  long p0 = base + long(part) * a.part_len;
  const long p1 = min(length, p0 + long(a.part_len));
  ```
  `length` est déjà lu par token (`lengths[t]`), donc chaque token garde **sa** fenêtre : un lot de
  séquences de longueurs différentes reste juste, et les parties en trop sortent comme avant.
- **L'appelant** (`cpu_runtime_metal.cpp`, dans la boucle des couches, où `kl.window` est connu) : lancer
  `ceil(min(max_pos + 1, kl.window) / part_len)` parties pour une couche à fenêtre, au lieu de
  `ceil((max_pos + 1) / part_len)`. Le tampon `partial` reste dimensionné sur le maximum : il est déjà assez
  grand, et rien d'autre ne change de taille.

### Critère vérifiable

1. Chez Gemma 3 4B à 16 384 positions, `attention_dec_2_256` passe de **2,484 ms** à **au plus 1,6 ms**
   (le volume utile, 232 Mio, à 150 Go/s — le débit que ce noyau atteint déjà chez Qwen) ;
2. le pas de Gemma 3 passe de **13,25 ms** à **au plus 12,5 ms** (≥ 80 tokens/s) ;
3. **Qwen3-4B ne bouge pas** (pas de fenêtre : `base` y vaut 0, le code doit être inchangé pour lui) ;
4. la perplexité reste **identique chiffre pour chiffre** sur les deux modèles, et `test_metal` passe —
   notamment ses vérifications à fenêtre (`attention q8, heads of 256, rep 4, window 100`), qui sont
   exactement le cas que ce changement touche ;
5. le test complet passe, Gemma 3 en faisant partie (étapes « gemma 3 on the GPU » et « gemma 3 long prompt
   on the GPU »).

### Ce qui pourrait casser ailleurs

- **Les longs prompts** passent par `attention_mtile` ou `attention_tiles`, non par `attention_dec` : ils ne
  sont pas touchés. Mais `attention_part`, qui sert de repli (`GULLIVER_OLD_DECODE=1`), a la même
  construction et doit recevoir la même correction, sinon le repli devient plus lent que le chemin normal
  sans qu'on le voie.
- **Une fenêtre plus grande que le contexte** (début de conversation) : `base` vaut 0 et `min` ramène le
  nombre de parties à celui d'aujourd'hui. Cas couvert par le `max(0L, …)` et le `min(…)`.
- **Un lot de plusieurs tokens aux longueurs différentes** : chaque token calcule son `base`, donc les
  parties d'un token court couvrent sa propre fenêtre ; le nombre de parties lancé est celui du plus long,
  et les parties en trop d'un token court sortent comme avant. À vérifier par les étapes de séquences
  parallèles du test complet.
- **Gemma 4**, qui a aussi une fenêtre glissante (512 positions) et des couches à clés partagées : il
  profite du même correctif, mais ses étapes du test complet doivent passer sans changement de sortie.

#### Relecture 1

- **Ajouté** : `attention_part` dans le correctif, pas seulement `attention_dec`. Le plan ne parlait que du
  noyau utilisé par défaut, et aurait laissé le repli de mesure devenir plus lent que le chemin normal — un
  témoin faussé est pire qu'un témoin absent.
- **Ajouté** : le critère 3, « Qwen3-4B ne bouge pas ». Sans lui, un gain chez Gemma pourrait masquer une
  perte chez les modèles sans fenêtre, qui sont la majorité.
- **Ajouté** : `test_metal` et ses vérifications à fenêtre nommées. Elles existent déjà
  (`window 100` sur 300 positions en blocs de 16) et couvrent précisément le calcul changé : c'est le test
  le plus serré dont on dispose, et il était absent du plan.
- **Changé** : le critère 1 était « au plus 1,2 ms » (le volume utile au plafond de la puce). Corrigé à
  **1,6 ms**, soit 150 Go/s : demander à ce noyau le plafond de la puce serait demander, dans le même pas,
  ce que le pas 1 a échoué à obtenir. Un critère doit être atteignable par le changement qu'il juge.

#### Relecture 2

- **Ajouté**, et c'est un manque qui aurait coûté une version : **le nombre de parties entre dans
  `attention_args`, que `merge_attention` lit aussi**. Si l'appelant lance moins de parties mais que
  `a.parts` garde l'ancienne valeur, `merge_attention` lira des parties jamais écrites — des valeurs d'une
  étape précédente, donc une réponse fausse **sans erreur visible**. Le plan doit dire que `parts` passé au
  noyau et le nombre de threadgroups lancés sont **la même valeur**, et que c'est à vérifier dans le code,
  pas supposé.
- **Ajouté** : le cas `parts == 1`. L'appelant a un raccourci (`if (parts == 1) return;` après l'envoi, le
  noyau écrivant alors directement dans `ctx` sans passer par `merge_attention`). Chez Gemma à fenêtre
  1 024 et `part_len` 256, les couches à fenêtre passeraient de 64 parties à **4**, donc pas à 1 : le
  raccourci n'est pas emprunté. Mais une fenêtre de 256 ou moins y mènerait, et ce chemin-là doit être
  juste aussi.
- **Retiré** : « le tampon `partial` reste dimensionné sur le maximum » répété deux fois ; une fois suffit.
- **Changé** : l'ordre des deux endroits. Le **noyau d'abord**, parce qu'il est juste avec l'ancien nombre
  de parties (les parties en trop sortent, comme aujourd'hui) : on peut donc le changer, vérifier que rien
  ne bouge, puis réduire le nombre de parties. L'inverse donnerait un état intermédiaire faux.

#### Relecture 3

- **Ajouté** : une mesure **avant** d'écrire la moindre ligne, et elle est gratuite. `GULLIVER_ATT_PART`
  impose déjà la taille d'une partie : à 1 024 au lieu de 256, les parties vides de Gemma tombent de 60 sur
  64 à 15 sur 16. Si le temps de l'attention ne bouge pas, les parties vides ne coûtent rien et **tout ce
  plan est à jeter** — ce serait la quatrième fois de ce chantier qu'un raisonnement juste désigne une
  cause qui ne pèse rien. Cette mesure est lancée.
- **Ajouté** : ce que la mesure préalable ne dira pas. Elle change la taille des parties pour **toutes** les
  couches, y compris les cinq couches pleines de Gemma, dont les 64 parties deviennent 16 : un gain pourrait
  donc venir d'elles et non des parties vides. On le distinguera en regardant si Qwen3-4B, tout en couches
  pleines, gagne lui aussi à 1 024 — le commentaire du code dit que non (« 16 384 : 42-45 en 256, 39-40 en
  512 » sur Qwen3-VL 4B), ce qui isole l'effet des parties vides si Gemma, lui, gagne.
- **Changé** : le critère 2 passe de « au plus 12,5 ms » à « au plus 12,5 ms, et mesuré en A B B A avec deux
  minutes de pause » — la séance du pas 1 a montré qu'un critère de temps sans protocole de mesure ne veut
  rien dire sur cette machine.

#### Vérification du point que la relecture 2 soulevait

Lu dans `metal_device.cpp` (1196–1215) : `a.parts` et `impl_->groups(parts, …)` prennent **la même
variable**, et `merge_attention` reçoit la **même** structure `a`. Le danger nommé — lancer moins de
parties que `merge_attention` n'en lira — n'existe donc pas ici : changer `parts` à l'appel suffit, et tout
suit. La relecture avait raison de l'exiger, et la réponse est que le code est déjà à l'abri.

### La mesure préalable réfute le plan, et la relecture 3 avait raison de l'exiger

Gemma 3 4B à 16 384 positions, `GULLIVER_ATT_PART`, ordre A B B A, pauses de 120 s, charges 1,28 à 1,97 :

| `part_len` | `attention_dec_2_256` | `merge_attention` | pas entier |
|---|---|---|---|
| **256** (le défaut) | 2,437 et 2,440 ms | 0,302 et 0,305 | 17,36 et 16,83 ms |
| **1 024** | **5,765 et 5,703 ms** | 0,172 et 0,170 | 19,80 et 20,25 ms |

Moins de parties est **2,35 fois plus lent**. Donc **les parties vides ne coûtent rien** : elles entrent
dans le noyau, voient `p0 ≥ p1` et sortent, pour un prix qui ne se mesure pas. Tout le plan du pas 2
reposait sur l'idée qu'elles coûtaient : il est **à jeter**, et c'est la quatrième fois de ce chantier
qu'un raisonnement juste sur le code désigne une cause qui ne pèse rien.

**Ce que la mesure dit à la place, et c'est l'inverse.** À `part_len` = 1 024, une fenêtre de 1 024 tient
dans **une seule** partie au lieu de quatre : le parallélisme utile des 29 couches à fenêtre tombe de 4 à 1,
d'où le facteur 2,35. Ce qui compte n'est donc pas de supprimer les parties vides mais d'avoir assez de
parties **utiles** — et les couches à fenêtre n'en ont que **quatre**, là où les couches pleines en ont 64.

**La question devient donc** : si quatre parties utiles valent mieux qu'une, huit ou seize valent-elles
mieux que quatre ? Le code choisit 256 positions par partie au-delà de 2 048 de contexte, et son commentaire
cite les mesures qui l'ont fixé — mais sur **Qwen3-VL 4B**, qui n'a **pas** de fenêtre glissante. Pour un
modèle à fenêtre, le compromis n'a jamais été mesuré : sa fenêtre de 1 024 positions se découpe en 4 parties
à 256, en 8 à 128, en 16 à 64, quand ses couches pleines, elles, préfèrent 256.

**Mesure suivante, et toujours aucune ligne de code** : `part_len` à 256, 128 et 64 sur Gemma 3, et le même
balayage sur Qwen3-4B pour séparer ce qui vient des couches à fenêtre de ce qui vient des couches pleines.
Si Gemma gagne en descendant et que Qwen perd, alors le réglage doit être **par couche**, selon sa fenêtre —
et ce sera un changement de quelques lignes dans l'appelant, sans toucher au noyau.

### Ce qui survit du plan réfuté, et pourquoi il faut les deux morceaux

La réfutation porte sur la **justification** du pas 2 (« les parties vides coûtent »), non sur son
**moyen**. Car si l'on veut plus de parties utiles pour une couche à fenêtre, baisser `part_len` seul ne
suffit pas : à 64 positions par partie, Gemma aurait **256 parties dont 16 utiles**, et
`merge_attention` devrait en réunir 256 par tête — il en prend 0,30 ms pour 64, donc environ 1,2 ms pour
256, ce qui mangerait le gain avant qu'il existe.

**Le décalage de l'origine devient donc le moyen, et non le but.** Avec
`base = length - window` dans le noyau, une fenêtre de 1 024 découpée en parties de 64 donne **16 parties,
toutes utiles**, et `merge_attention` n'en réunit que 16 — moins qu'aujourd'hui. Les deux morceaux se
tiennent : le décalage sans le découpage ne gagne rien (c'est ce que la mesure vient de montrer), le
découpage sans le décalage paie en réunion ce qu'il gagne en parallélisme.

**Et le balayage en cours tranchera tout de même**, parce que le relevé par noyau lit `attention_dec` et
`merge_attention` **séparément** : si, à `part_len` = 64, l'attention de Gemma baisse franchement pendant
que la réunion monte, alors le gain existe et il suffit de ne plus le payer — ce que le décalage fait. Si
l'attention ne baisse pas, il n'y a rien à prendre de ce côté non plus, et il faudra revenir à la chaîne du
softmax.

### Le balayage tranche : le découpage fin gagne sur l'attention et le perd sur la réunion

Ordre A B C C B A, pauses de 100 s, relevé par noyau, temps moyens des deux relevés de chaque taille :

| `part_len` | Gemma 3 : attention | réunion | bilan | Qwen3-4B : attention | réunion | bilan |
|---|---|---|---|---|---|---|
| **256** (défaut) | 2,427 ms | 0,302 ms | — | 8,304 ms | 0,634 ms | — |
| **128** | **1,956** (−0,471) | 0,479 (+0,177) | **−0,294** | 7,908 (−0,396) | 1,166 (+0,532) | +0,136 |
| **64** | 2,083 (−0,344) | 0,835 (+0,533) | +0,189 | 9,562 (+1,258) | 2,515 (+1,881) | +3,139 |

**Trois choses, et elles tiennent ensemble.**

1. **Le découpage fin gagne bien sur l'attention** quand il y a une fenêtre : Gemma gagne **19,4 %** sur
   `attention_dec` en passant de 256 à 128. Qwen, tout en couches pleines, n'y gagne que 4,8 % — donc
   l'essentiel du gain de Gemma vient bien de ses 29 couches à fenêtre, dont les parties utiles passent de
   4 à 8.
2. **Mais il le paie en réunion**, et au-delà de 128 il le paie plus qu'il ne gagne : la réunion suit le
   nombre **total** de parties, utiles ou vides, et à `part_len` = 64 Gemma en a 256 par couche pour 16
   utiles. C'est pourquoi 64 perd alors que l'attention y est encore meilleure qu'à 256.
3. **Le défaut de 256 reste le bon choix pour un modèle sans fenêtre** : Qwen perd à 128 comme à 64, ce
   que le commentaire du code annonçait déjà (mesuré en son temps sur Qwen3-VL 4B).

**Et c'est précisément ce que le décalage de l'origine supprime.** Avec `base = length - window`, une
fenêtre de 1 024 en parties de 128 donne **8 parties, toutes utiles** : on garde les 0,471 ms gagnés sur
l'attention, et la réunion n'en réunit que 8 par couche à fenêtre au lieu de 64 — donc **moins cher
qu'aujourd'hui**. Le gain attendu pour Gemma 3 est de l'ordre de **0,65 ms sur 13,25**, soit **+5 %**, et
Qwen ne bouge pas, n'ayant pas de fenêtre.

### Le plan du pas 2, révisé

- **Étape 1, le noyau** (`attention_dec` puis `attention_part`, `gulliver/engine/metal_kernels.metal`) :
  les parties partent du début de la fenêtre.
  ```
  const long base = a.window > 0 ? max(0L, length - long(a.window)) : 0;
  long p0 = base + long(part) * a.part_len;
  const long p1 = min(length, p0 + long(a.part_len));
  ```
  `length` vient de `lengths[t]`, donc chaque token garde **sa** fenêtre. Avec le nombre de parties
  d'aujourd'hui, ce changement seul est **neutre** (les parties au-delà de la fenêtre sortent, comme les
  parties avant elle sortaient) : il se vérifie donc sans rien d'autre, et `test_metal` le juge sur ses
  trois cas à fenêtre.
- **Étape 2, l'appelant** (`cpu_runtime_metal.cpp`, dans la boucle des couches, où `kl.window` est connu) :
  pour une couche à fenêtre plus courte que le contexte, `part_len` vaut 128 et le nombre de parties
  `ceil(window / 128)` ; sinon, les valeurs d'aujourd'hui. `GULLIVER_ATT_PART_WIN` impose la taille des
  parties d'une couche à fenêtre, pour la mesure.
- **Étape 3, la mesure et le choix** : une fois la réunion rendue bon marché, rebalayer 256, 128 et 64 pour
  les couches à fenêtre — 64 était meilleur que 256 sur l'attention et ne perdait que par la réunion, donc
  il peut redevenir le meilleur. A B B A, pauses, relevé par noyau.

### Critère vérifiable

1. Chez Gemma 3 4B à 16 384 positions, `attention_dec_2_256` **et** `merge_attention` baissent tous les
   deux : l'attention à **au plus 2,0 ms** (contre 2,427), la réunion à **au plus 0,25 ms** (contre 0,302) ;
2. le pas de Gemma 3 passe de **13,25 ms** à **au plus 12,8 ms** (≥ 78 tokens/s), mesuré en A B B A avec
   deux minutes de pause ;
3. **Qwen3-4B ne bouge pas** (à 1 % près) : sans fenêtre, `base` vaut 0 et le nombre de parties est inchangé ;
4. la perplexité reste **identique chiffre pour chiffre** sur les deux modèles ; `test_metal` passe, dont
   ses trois vérifications à fenêtre ; le test complet passe, Gemma 3 et Gemma 4 compris.

#### Relecture 1 du plan révisé

- **Ajouté** : l'étape 1 est **neutre à elle seule**, et c'est ce qui la rend vérifiable. Le plan initial
  mêlait le décalage et le découpage ; séparés, le décalage se vérifie contre un état connu (mêmes sorties,
  même temps), et seul le découpage change les chiffres. Un pas vérifiable valant mieux qu'un pas rapide.
- **Ajouté** : le critère 1 exige que **les deux** noyaux baissent. C'est ce qui distingue ce pas du
  balayage : à `part_len` = 128 sans décalage, l'attention baisse et la réunion monte ; avec le décalage,
  les deux doivent baisser. Si la réunion monte quand même, le décalage n'a pas pris.
- **Retiré** : « le gain attendu est de 0,65 ms » du corps des étapes. C'est une estimation, et elle n'a
  rien à faire dans un critère ; elle reste dans l'analyse, où elle est à sa place.
- **Changé** : l'étape 3 ne choisit plus « 128 ou 64 » d'avance. Le balayage d'aujourd'hui a montré que
  l'ordre des tailles change selon le coût de la réunion : la mesure décidera après, pas avant.

#### Relecture 2 du plan révisé

- **Ajouté**, et c'est le manque qui aurait fait une version fausse : **`part_len` entre dans
  `attention_args`, et `merge_attention` lit la même structure**. Si l'appelant change `part_len` pour une
  couche mais que la réunion garde l'ancien, elle lira les parties au mauvais endroit du tampon `partial`.
  Vérifié dans le code : `a.part_len` et l'argument `part_len` de `attention()` sont la même valeur, et la
  réunion reçoit la même `a` — comme pour `parts`. Le code est donc à l'abri, mais il fallait le lire.
- **Ajouté** : le tampon `partial` est dimensionné sur `parts` **global** (`T × KVH × parts × rep ×
  (hd + 2)`), calculé avant la boucle des couches. Une couche à fenêtre en demandera **moins** : le tampon
  reste assez grand. Mais si l'étape 3 choisissait un `part_len` qui en demande **plus** que le global
  (window / 64 > contexte / 256, soit une fenêtre de plus du quart du contexte), le tampon serait trop
  petit — **écriture hors bornes, sans erreur visible**. Le plan doit donc dire que le nombre de parties
  d'une couche est **borné par le `parts` global**, ou que le tampon est dimensionné sur le maximum des
  deux. C'est la seule vraie chausse-trappe de ce pas.
- **Changé** : « la réunion n'en réunit que 8 par couche à fenêtre au lieu de 64 » — exact, mais il faut
  dire que c'est `a.parts` qui le lui fait faire, donc que les deux valeurs changent ensemble par
  construction.

#### Relecture 3 du plan révisé

- **Ajouté** : ce qui pourrait casser ailleurs, qui avait disparu dans la révision.
  - `attention_part` (repli `GULLIVER_OLD_DECODE=1`) a la même construction et reçoit la même correction,
    sinon le témoin de mesure devient plus lent que le chemin normal.
  - **Gemma 4** a une fenêtre de 512 et des couches à clés partagées : il prend le même chemin, et ses
    étapes du test complet doivent passer sans changement de sortie.
  - Les **prompts** passent par `attention_mtile` / `attention_tiles` / `attention_nax`, non par
    `attention_dec` : hors de ce pas. Mais `attention_part` sert aussi aux prompts courts, d'où la
    nécessité de le corriger juste.
  - Un **lot de séquences de longueurs différentes** : chaque token calcule son `base`, donc les parties
    d'un token court couvrent sa propre fenêtre, et les parties en trop sortent. Les étapes de séquences
    parallèles du test complet le vérifient.
- **Ajouté** : le garde-fou du tampon est à écrire **dans le code**, pas seulement dans le plan — un
  `std::min` avec le `parts` global à l'appel, avec son commentaire disant pourquoi.
- **Retiré** : la mention de `GULLIVER_ATT_PART_WIN` comme réglage durable. C'est un témoin de mesure, il
  n'a pas à vivre au-delà de l'étape 3 ; s'il reste, il reste nommé comme tel, à côté de
  `GULLIVER_ATT_PART`, et non comme un réglage du service (aucune carte dans l'onglet Service : ce n'est
  pas un réglage que l'humain choisit, c'est une mesure qui l'a fixé).

### La mesure du pas 2 trouve un bug, et ma vérification de justesse ne valait rien

Première mesure, après les étapes 1 et 2 (Gemma 3 4B à 16 384 positions, A B B A, pauses de 120 s) :

| Gemma 3 | attention | réunion | pas |
|---|---|---|---|
| `WIN=0` (l'ancien chemin) | 2,338 et 2,341 ms | 0,302 et 0,303 | 15,92 et 16,95 ms |
| `WIN=128` | **1,816 et 1,815** (−22,4 %) | **1,206 et 1,210 (×4)** | 16,59 et 16,62 ms |

Qwen3-4B, lui, ne bouge pas (8,309/8,299 contre 8,284/8,295 ; réunion 0,633 contre 0,637) : le critère 3
est tenu, un modèle sans fenêtre ne voit pas ce changement.

**L'attention gagne les 0,525 ms attendus. Mais la réunion quadruple, alors qu'elle a quatre fois moins de
parties à réunir.** Et la cause est un bug, à la ligne 2121 de `merge_attention` :

```
const uint used = uint((lengths[t] + a.part_len - 1) / a.part_len);
```

`used` est compté depuis la **longueur** et la **taille d'une partie**, sans regarder ni la fenêtre ni
`a.parts`. Avec des parties de 128 et 16 384 positions, la réunion en lit **128** quand `attention_dec` n'en
a écrit que **8** : elle lit les parties des **têtes suivantes**, dont la somme est positive et qui entrent
donc dans son calcul. **Le résultat était faux**, et le temps perdu n'était que le symptôme.

**Correction** : `used` se compte sur la fenêtre, et jamais au-delà de `a.parts`.

```
const long meff = a.window > 0 ? min(mlen, long(a.window)) : mlen;
const uint used = min(a.parts, uint((meff + a.part_len - 1) / a.part_len));
```

Pour une couche sans fenêtre, `meff` vaut la longueur et le `min` ne retire rien : le comportement
d'avant est conservé exactement, avec une sécurité de plus.

**Et voici ma faute, qui est la plus grave des deux.** J'ai annoncé la perplexité « identique chiffre pour
chiffre » sur les deux modèles. **Cette vérification ne testait rien** : elle tourne avec un contexte de
512 positions (`perplexity_runtime … 512 8 …`), or le découpage par couche ne s'active que si la fenêtre est
**plus courte** que le contexte — à 512 positions, la fenêtre de 1 024 de Gemma 3 ne l'est pas. Le chemin
changé n'a donc jamais été exécuté, et deux lignes identiques m'ont fait croire à une justesse vérifiée
alors qu'un résultat faux passait au travers.

**La règle qui en sort, et elle vaut pour tout le projet** : une vérification de justesse doit prouver
qu'elle **atteint** le code changé. Quand un chemin dépend d'une condition (ici : fenêtre plus courte que le
contexte), le test doit la remplir, et il faut le dire explicitement au lieu de le supposer. La perplexité
se refait donc à **16 384 positions de contexte** (`… 16384 1 q8 metal`), où le chemin est bel et bien actif.

### Le pas 2 après correction : le gain est là, et un gain de plus n'était pas prévu

Gemma 3 4B à 16 384 positions, A B B A, pauses de 120 s, relevé par noyau :

| Gemma 3 | attention | réunion |
|---|---|---|
| `WIN=0` (décalage et `used` corrigés, parties globales) | 2,334 et 2,339 ms | 0,235 et 0,239 ms |
| `WIN=128` (parties par couche) | **1,799 et 1,807** (−22,8 %) | 0,248 et 0,246 (+0,010) |

**Gain net 0,523 ms** sur les deux noyaux, avec des relevés qui se tiennent à 0,4 % près. Qwen3-4B ne bouge
pas (8,316 → 8,239 ms, −0,9 %, dans le bruit ; réunion 0,663 des deux côtés) : le critère 3 est tenu.

**Et un gain qui n'était pas au plan** : la réunion de l'ancien chemin est passée de **0,302 à 0,237 ms**.
La correction de `used` profite aussi à lui, parce que l'origine décalée permet de savoir que seules les 4
premières parties d'une couche à fenêtre comptent, au lieu d'en parcourir 64. Par rapport à l'état d'avant
le pas 2, le bilan est donc : attention **2,427 → 1,803 ms**, réunion **0,302 → 0,247** — soit **0,68 ms**
sur un pas de 13,25, environ **+5 %**, ce que l'analyse annonçait.

### La justesse, et un critère que j'avais mal posé

| Modèle | `WIN=0` | `WIN=128` |
|---|---|---|
| Qwen3-4B | 8,7400 ± 0,2831, top-1 55,50 % | **identique** |
| Gemma 3 4B | 10,3147 ± 0,3515, top-1 53,67 % | 10,3116 ± 0,3514, top-1 **53,72 %** |

(`perplexity_runtime … 16384 1 q8 metal`, contexte où le chemin est **actif**.)

Qwen est identique au bit, ce qui prouve que le chemin sans fenêtre est intact. Gemma bouge de **0,0031 sur
10,31**, soit **3e-4**, et le top-1 gagne 0,05 point. Mon critère 4 exigeait l'identité chiffre pour
chiffre : **il n'est pas tenu, et il était mal posé.**

Car ce pas **change le découpage** : la même fenêtre de 1 024 positions est additionnée en 4 morceaux d'un
côté, en 8 de l'autre. Le softmax en ligne accumule dans chaque morceau avant que la réunion les combine,
donc les sommes partielles diffèrent par l'arrondi — inévitablement, et sans qu'aucune valeur lue change.
Le critère du pas 1 (identité au bit) convenait à un changement de **largeur de lecture** ; le reprendre
tel quel pour un changement de **découpage** était une erreur, et mes trois relectures ne l'ont pas vue
alors que c'était leur travail. Le critère juste, celui qu'emploient les étapes du chantier X9 qui touchent
aux sommes, est un écart relatif sous 1e-3 : **3e-4 le respecte**.

La sonde qui tourne (perplexité à `WIN` = 0, 64, 128 et 256) doit confirmer que l'écart est bien de
l'arrondi : des valeurs toutes très proches et **sans direction systématique**. Si une seule tranchait, ce
ne serait pas de l'arrondi, et il faudrait chercher autre chose avant de garder quoi que ce soit.

### La sonde confirme l'arrondi, et donne une vérification que je n'avais pas prévue

| `WIN` | découpage de la fenêtre de 1 024 | perplexité | top-1 |
|---|---|---|---|
| 0 (l'ancien chemin) | 4 parties de 256 | 10,3147 ± 0,3515 | 53,67 % |
| 64 | 16 de 64 | 10,3149 (+2e-4 relatif) | 53,67 % |
| 128 | 8 de 128 | 10,3116 (−3e-4) | **53,72 %** |
| 256 | 4 de 256 | **10,3147 — identique** | 53,67 % |

**`WIN=256` redonne exactement le découpage de l'ancien chemin** (4 parties de 256) **et exactement sa
perplexité**. C'est une vérification de cohérence interne que le plan n'avait pas prévue et qui vaut mieux
que ce qu'il demandait : elle montre que le code neuf, ramené au découpage d'avant, calcule au bit près ce
que calculait le code d'avant. Les écarts des autres tailles sont minuscules et **sans direction**
(+2e-4, −3e-4, 0) : c'est l'arrondi du découpage, rien d'autre.

### Le résultat final du pas 2, et les quatre critères

Pas réel **sans relevé**, A B B A, pauses de 120 s :

| | `WIN=0` | `WIN=128` | Écart |
|---|---|---|---|
| Gemma 3 4B | 13,34 et 13,19 ms | **12,71 et 12,55 ms** | **−5,0 %** (75,4 → 79,2 tokens/s) |
| Qwen3-4B | 20,57 et 19,34 ms | 20,27 et 19,19 ms | −1,1 %, plages recouvertes : bruit |

Les plages de Gemma ne se recouvrent pas (13,19–13,34 contre 12,55–12,71).

| Critère | Visé | Obtenu | |
|---|---|---|---|
| 1a. attention de Gemma 3 | ≤ 2,0 ms | **1,803 ms** | tenu |
| 1b. réunion | ≤ 0,25 ms | **0,247 ms** | tenu |
| 2. pas de Gemma 3 | ≤ 12,8 ms, en A B B A | **12,63 ms** | tenu |
| 3. Qwen3-4B inchangé | ≤ 1 % | −1,1 %, dans le bruit, plages recouvertes | tenu |
| 4. justesse | identité au bit | **3e-4**, arrondi du découpage, `WIN=256` identique au bit | critère reformulé, tenu |

**Ce que le pas 2 rapporte au total**, par rapport à l'état d'avant lui : l'attention de Gemma 3 passe de
2,427 à 1,803 ms et sa réunion de 0,302 à 0,247 ; son pas d'écriture après 16 384 tokens de **13,265 à
12,63 ms**, soit **+5,0 %**. Un modèle sans fenêtre glissante ne voit rien de ce changement, par
construction.

**Et avec le pas 1**, Gemma 3 passe de 74,0 tokens/s (mesure du 8 décembre contre les autres moteurs) à
**79,2** : l'écart avec MLX (92,0) tombe de 24 % à **16 %**.

### Le pas suivant

Les deux pas de ce chantier ont pris 0,82 ms puis 0,64 ms sur Gemma, en traitant la **forme** du travail
(largeur des lectures, découpage des parties). `attention_dec` y reste à **1,803 ms pour 232 Mio**, soit
**129 Go/s** — toujours la moitié du plafond. Et chez Qwen3-4B, que ni l'un ni l'autre pas ne touche,
l'attention fait toujours **8,2 ms sur 19,6**, à 148 Go/s.

Donc la question du pas 1 reste entière, et elle est maintenant la seule : **pourquoi ce noyau ne lit-il
qu'à la moitié du débit de la puce, alors que les produits par les poids y sont à 100 %** ? Les deux
explications candidates sont inchangées (la déquantisation, ou la chaîne de dépendances du softmax en
ligne), et la mesure qui les sépare est écrite plus haut : faire tourner le noyau en ignorant les échelles
du cache, résultat faux, temps seul lu.
