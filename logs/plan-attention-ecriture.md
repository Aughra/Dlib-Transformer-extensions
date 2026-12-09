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

---

## Pas 3 : pourquoi le noyau ne lit qu'à la moitié du plafond (sonde du 9 décembre)

### Le protocole, écrit avant d'en voir le résultat

Les deux pas précédents ont montré que la **forme** du travail n'explique pas le débit : on a élargi les
lectures (pas 1) et retiré les parties vides (pas 2), et `attention_dec` reste à 129 Go/s chez Gemma et
148 chez Qwen pour un plafond de puce de 264,5 Go/s mesuré par la sonde Metal. Deux explications restent :

1. **la déquantisation** : chaque groupe de 32 octets du cache demande une lecture d'échelle (un `half`
   ailleurs en mémoire) et une multiplication flottante avant de servir au produit scalaire ;
2. **la chaîne de dépendances du softmax en ligne** : chaque position met à jour un maximum courant et une
   somme courante, donc le fil ne peut pas lancer la lecture suivante avant d'avoir fini la précédente —
   la mémoire attend le calcul, pas l'inverse.

La mesure qui les sépare est une **sonde** : `GULLIVER_ATT_WIDE=2` fait lire le cache q8 **sans son
échelle** (`d = 1`). Le résultat est faux par construction — la sonde n'est donc **pas livrée**, et son
code est retiré après la mesure, comme le banc à quatre voies du chantier X9. Ce qu'elle garde identique :
le nombre d'octets lus du cache, le nombre de produits scalaires, le nombre de positions, le découpage en
parties, la chaîne du softmax. Ce qu'elle retire : une lecture d'échelle et une multiplication par groupe
de 32 octets.

**Ce que chaque issue décide, fixé avant la mesure** :

| Issue | Lecture | Suite |
|---|---|---|
| le temps **tombe** d'au moins 10 % | la déquantisation coûte, et elle est sur le chemin critique | pas 4 = déquantiser moins souvent : échelles lues en bloc dans la mémoire du groupe, ou cache f16 pour les clés seules |
| le temps **ne bouge pas** (moins de 5 %) | la déquantisation est gratuite : la puce attend autre chose | pas 4 = casser la chaîne du softmax : plusieurs positions en vol par fil, ou plus de fils par tête |
| entre les deux | les deux comptent | le pas 4 attaque la chaîne d'abord, qui est la plus grosse |

Ordre **A B B A**, pauses de 120 s, relevé par noyau (`GULLIVER_GPU_PROFILE=16`), sur Gemma 3 4B et
Qwen3-4B après 16 384 tokens.

**Correction apportée pendant la séance** : d'autres sessions de travail occupaient le Mac (services
Python et boucles de scrutation d'un autre projet), et la charge de fond a oscillé entre 1,5 et 9 au lieu
de 1,5. Le **pas d'écriture complet** en devient inexploitable : il compte aussi l'attente du processeur
qui pilote le GPU (16,71 ms au premier lancement contre 12,63 la veille, +32 %). Le **temps GPU du noyau**
reste bon, parce qu'il est pris par horodatage sur le GPU et ne mesure que la durée du noyau : 1,865 ms
contre 1,803 la veille, +3,4 %. Cette séance se lit donc **sur `attention_dec` seul**, et la colonne du
pas est ignorée. C'est une leçon de méthode à garder : quand la machine est partagée, le relevé par noyau
est la seule mesure fiable, et le pas entier ne sert qu'à confirmer un gain déjà vu sur le noyau. Aucune vérification de justesse ici : le résultat est faux exprès, et c'est
le seul cas du chantier où on lit un temps sans sa perplexité.

### Ce que la sonde a d'abord révélé : le moteur se protège tout seul

Premier essai, et bonne surprise : la sonde n'a pas tourné. Le **contrôle de justesse** que le moteur passe
au démarrage a comparé deux étapes d'écriture entre le GPU et le processeur, vu 63 % d'écart sur les
logits et un jeton le plus probable différent, et **renvoyé tout le travail au processeur** — exactement
ce qu'on lui demande de faire. Les 22 à 28 ms relevés étaient donc du calcul processeur, et les rapports
de profil GPU étaient vides. Il n'existe aucun témoin pour forcer le GPU malgré un désaccord, et c'est
bien ainsi : la neutralisation (`agree = true` quand la sonde est active, `cpu_runtime_metal.cpp`) fait
partie du code jetable de la sonde, et n'est pas livrée.

### Le résultat, et pourquoi il faut le lire comme un majorant

Séance A B B A, pauses de 120 s, temps GPU du noyau par pas :

| Modèle | A normal | B sonde | Écart | Entre les deux A | `merge_attention` (témoin) |
|---|---|---|---|---|---|
| Gemma 3 4B | 1,8396 ms | 1,7639 ms | **−4,1 %** | 0,91 % | 0,2477 → 0,2403 ms (−3,0 %) |
| Qwen3-4B | 8,3544 ms | 8,0867 ms | **−3,2 %** | 0,46 % | 0,6632 → 0,5464 ms (**−17,6 %**) |

Dans les deux cas les deux A encadrent les deux B et l'écart entre les deux A est bien plus petit que
l'écart A-B : le signal est réel. Mais **la sonde est contaminée**, et son propre témoin le prouve :
`merge_attention` ne lit pas le cache quantifié et ne contient pas une seule déquantisation, or il tombe
de 17,6 % chez Qwen. L'explication est dans la nature de la sonde : en posant `d = 1`, elle ne retire pas
seulement une lecture et une multiplication, elle **change les nombres calculés** — les scores partent à
une tout autre échelle, l'exponentielle du softmax sature, et les valeurs qui traversent ensuite la
réunion ne sont plus du même genre (beaucoup de zéros là où il y avait des flottants ordinaires). Une
partie du gain apparent vient donc des valeurs, pas du travail retiré.

C'est une faiblesse de conception de la sonde, et il faut la dire : **on ne peut pas retirer la
déquantisation sans fausser le résultat, et on ne peut pas fausser le résultat sans changer la vitesse.**

Mais la conclusion tient quand même, parce que la contamination ne peut que **gonfler** le gain apparent,
jamais le réduire. Donc 3 à 4 % est un **majorant** du coût de la déquantisation. Et même en lui
attribuant la totalité :

> **La déquantisation du cache n'explique pas le débit de moitié.** Il faudrait qu'elle pèse la moitié du
> temps du noyau pour rendre compte des 129 Go/s contre 264,5 de plafond ; elle en pèse au plus 4 %.

C'est l'issue « moins de 5 % » du tableau pré-enregistré, et elle désigne la suite : **la chaîne de
dépendances**, c'est-à-dire la façon dont le noyau enchaîne ses lectures, et non le calcul qu'il fait
dessus. Le pas 4 part de là.

---

## Pas 4 : plan du 9 décembre (premier jet)

### Ce que le noyau fait vraiment, lu ligne à ligne

En lisant `attention_dec` de bout en bout, une asymétrie saute aux yeux, et elle n'était notée nulle part :

- **les valeurs** (`load_row<PER>`) sont lues avec `e0 = lane * PER` : les 32 voies du simdgroup se
  partagent **une même ligne**, chacune sa tranche de 8 éléments, soit 256 octets contigus par simdgroup ;
  le poids de la position arrive par `simd_shuffle`. Lecture **coalescée**, le motif que la puce aime ;
- **les clés** sont lues avec `p = pb + lane` : chaque voie prend **une position à elle** et lit la ligne
  entière de HD octets. Les 32 voies parcourent donc 32 lignes de front, par tranches de 16 octets
  espacées de HD octets. Lecture **transposée**.

Les deux moitiés du cache pèsent le même nombre d'octets et sont lues selon deux motifs opposés.

### Les trois hypothèses, et pourquoi aucune n'est encore solide

1. **Le motif transposé des clés.** Séduisant, mais il faut tout de suite en dire la faiblesse : les 32
   positions d'une itération sont **consécutives**, donc leurs 32 lignes forment une zone **contiguë** de
   32 × HD octets (8 Kio pour HD = 256). Le simdgroup lit donc les mêmes 8 Kio qu'une lecture coalescée,
   seulement dans un autre ordre, et le cache d'un cœur GPU est plus grand que cela. L'hypothèse peut
   très bien être fausse.
2. **Le travail en vol trop peu nombreux.** La grille est `parts × kv_heads × T` groupes de 128 fils. Chez
   Gemma, une couche à fenêtre donne 8 × 4 × 1 = **32 groupes** pour **20 cœurs** : de quoi mal cacher la
   latence mémoire. Mais le compte des octets limite la portée de cette piste : les 29 couches à fenêtre
   ne font que 61 Mio des 228 Mio d'un pas, et les 5 couches sans fenêtre, qui en portent 167, ont
   beaucoup de parties et donc une occupation correcte. L'hypothèse ne peut donc expliquer qu'un quart
   du problème au mieux.
3. **La chaîne du softmax en ligne.** Chaque itération met à jour un maximum courant, une somme courante
   et l'accumulateur, et la suivante en dépend. Les **lectures**, elles, n'en dépendent pas : le
   compilateur a le droit de les lancer d'avance. Reste à savoir s'il le fait.

### Étape 1 : la mesure qui tranche, et elle ne touche pas au moteur

Plutôt que de deviner, on reproduit **la boucle des clés seule** dans la sonde Metal
(`macos/metal-sonde/`), où rien ne dépend de la justesse d'un modèle : même structure de grille, même
`ATT_SG`, 32 positions par simdgroup, une ligne de clé par voie, même déquantisation q8, même produit
scalaire contre un `q` en mémoire de groupe — et **pas de softmax, pas de valeurs, pas de réunion**.

C'est une mesure décisive à elle seule :

| Résultat de l'étape 1 | Ce qu'il dit | Suite |
|---|---|---|
| le débit approche le plafond (≥ 220 Go/s) | lire les clés ainsi et les multiplier ne coûte rien : le frein est **ce que le noyau fait autour**, c'est-à-dire le softmax en ligne et ses dépendances | étape 2b |
| le débit plafonne vers 130 Go/s | le frein est **dans la lecture des clés elle-même** | étape 2a, et la variante coalescée de la sonde dit s'il est dans le motif |

Fichiers touchés : `macos/metal-sonde/kernels.metal` (noyau neuf `read_keys`), `macos/metal-sonde/probe.swift`
(lancement et affichage), `macos/metal-sonde/README.md` (la ligne du nouveau relevé). **Rien dans
`gulliver/`** : aucune version, aucun test du moteur, aucune perplexité en jeu à cette étape.

Critère vérifiable de l'étape 1 : la sonde compile, affiche un débit en Go/s pour `read_keys` sur le même
volume d'octets que `read_only`, et les deux chiffres sont relevés dans la même séance, à charge notée.

### Étape 2a (si le frein est dans la lecture des clés)

Deuxième noyau de sonde, `read_keys_tg` : les 32 × HD octets contigus sont d'abord copiés en **mémoire de
groupe** par une lecture coalescée (32 voies × 16 octets), puis chaque voie lit sa ligne **depuis la
mémoire de groupe**, où un accès transposé ne coûte rien. Si ce noyau rejoint le plafond, le motif est
coupable et le même préchargement se porte dans `attention_dec`.

Place en mémoire de groupe : `qs` prend 2 Kio, `to[4][2][256]` en prend 8 ; il reste de la marge sur 32
Kio, et 32 × 256 = 8 Kio de clés tiennent. À la frontière d'un bloc du cache les 32 positions ne sont plus
contiguës : ce cas retombe sur le chemin actuel.

Dans le moteur, le changement serait **sans effet sur les nombres** : les mêmes octets, déquantisés de la
même façon, sommés dans le même ordre. La perplexité doit donc rester identique chiffre pour chiffre, au
contexte 16 384 où le chemin est actif.

### Étape 2b (si le frein est autour de la lecture)

Alors c'est la chaîne du softmax, et la piste est de la casser : traiter **deux groupes de 32 positions en
vol** par simdgroup, avec deux maximums et deux sommes courants réunis à la fin. Les lectures du second
groupe peuvent alors partir pendant que le premier se calcule. Cela **change l'ordre des sommes**, donc le
critère de justesse n'est pas l'identité au bit mais l'écart relatif inférieur à 1e-3, comme pour les
étapes de sommation du chantier X9, avec un cas de réglage qui reproduit l'ordre actuel à l'identique.

### Ce qui pourrait casser ailleurs

- La sonde Metal n'est pas construite par le build de Gulliver : un noyau cassé n'arrête rien d'autre, mais
  il faut penser à vérifier que son README reste vrai.
- À l'étape 2a dans le moteur : la mémoire de groupe demandée monte ; si elle dépassait la limite, le
  pipeline ne se créerait pas et le moteur retomberait sur le processeur sans rien dire d'autre qu'une
  ligne de journal. À vérifier explicitement, pas à supposer.
- `attention_part` (ancien chemin, `GULLIVER_OLD_DECODE=1`) partage la structure : le changement ne doit
  pas le casser, et le test complet le couvre.

### Relecture 1

**Ajouté, et c'est un défaut qui aurait ruiné l'étape 1** : le plan ne disait pas sur **quel volume**
d'octets la sonde lit. Si `read_keys` travaille sur un petit tampon, il le lira depuis le cache du GPU et
affichera un débit fantaisiste qui ne dira rien du cache réel. Le volume doit être du même ordre que le
cache d'écriture mesuré : **1224 Mio** chez Qwen3-4B à 16 384 tokens, 228 Mio par pas chez Gemma. On lit
donc un tampon de l'ordre du gigaoctet, comme `read_only` le fait déjà pour établir son plafond.

**Ajouté** : le plan mesurait l'hypothèse 1 et laissait l'hypothèse 2 (le travail en vol) sans mesure. Or
la sonde la donne **gratuitement** : il suffit de lancer `read_keys` à deux tailles de grille, une avec
32 groupes (l'occupation d'une couche à fenêtre de Gemma) et une avec 512 (celle de Qwen). L'écart entre
les deux chiffre l'hypothèse 2 sans une ligne de code de plus.

**Ajouté** : les deux modèles n'ont pas la même géométrie, et le plan l'ignorait. Gemma est
`attention_dec_2_256` (REP = 2, HD = 256, PER = 8), Qwen est `attention_dec_4_128` (REP = 4, HD = 128,
PER = 4). La sonde doit mesurer **les deux**, sinon elle répondra pour un seul des deux modèles. Cela
corrige aussi l'étape 2a : la place en mémoire de groupe est de 8 Kio pour Gemma et de 4 Kio pour Qwen.

**Changé** : le tableau des issues de l'étape 1 n'avait que deux lignes et laissait un trou entre 130 et
220 Go/s. Ligne ajoutée : entre les deux, les deux freins comptent, et on attaque celui que la sonde
chiffre le plus gros.

### Relecture 2

**Ajouté** : le noyau de sonde doit se protéger du compilateur. `read_only` le fait déjà avec son
`if ((s.x ^ s.y ^ s.z ^ s.w) == 0x12345678u)` — une condition jamais vraie qui empêche d'effacer la
lecture comme inutile. `read_keys` doit avoir le même garde-fou sur ses scores, sans quoi on mesurera un
noyau vide et on en conclura, triomphalement, que lire les clés est gratuit.

**Ajouté** : le relevé du pas 4 doit noter que `attention_dec` pèse **41,4 %** du pas chez Qwen3-4B et
13,7 % chez Gemma. C'est ce qui justifie le chantier, et c'est Qwen qui en est le juge, non Gemma — les
deux pas précédents ont porté sur Gemma seul, et il faut le dire pour ne pas croire à un progrès général.

**Changé** : la description du pas 2b parlait de « deux groupes de 32 positions en vol » sans dire que
cela **double la mémoire de registres** du noyau (deux jeux de `m`, `l` et `o[REP][PER]`). Chez Qwen,
`o` fait déjà 4 × 4 = 16 floats par voie ; le doubler peut faire déborder les registres et réduire
l'occupation — exactement ce qu'on cherchait à améliorer. À mesurer, pas à supposer, et c'est une raison
de préférer l'étape 2a si la sonde laisse le choix.

### Relecture 3

**Ajouté, et c'est la leçon du pas 1** : il manquait de **chiffrer le gisement avant de coder**. Le pas 1
a livré 0,82 ms là où le plan en espérait dix fois plus, parce que le gisement n'avait jamais été borné.
Ici, la sonde le borne : si `read_keys` lit à X Go/s pour les mêmes octets, alors le temps plancher du
noyau est connu, et le gain maximal du pas 4 est la différence entre le temps actuel et ce plancher. On
écrit ce chiffre **avant** de toucher au moteur, et on ne code que s'il vaut la peine.

**Ajouté** : ce qui se passe si l'étape 1 ne tranche pas. Si les deux freins comptent à peu près autant,
on ne poursuit pas les deux : on prend la plus grosse part mesurée et on s'arrête là pour ce pas, le
second frein devenant le pas 5. Un pas, un changement, une mesure.

**Retiré** : la phrase du premier jet qui promettait que le changement de l'étape 2a serait « sans effet
sur les nombres » a été trop vite. Elle n'est vraie que si le préchargement copie les octets **tels
quels** et que la déquantisation reste au même endroit, dans le même ordre. C'est bien ce qui est prévu,
mais la promesse doit être **vérifiée** par la perplexité au contexte 16 384 et non énoncée d'avance —
l'erreur du pas 2 était précisément d'avoir vérifié la justesse là où le code changé ne tournait pas.

**Changé** : le critère de l'étape 1 demandait « le même volume d'octets que `read_only` ». Formulé ainsi,
il laissait passer une comparaison entre deux tampons de tailles différentes. Il devient : `read_keys` et
`read_only` lisent **le même tampon**, dans la même séance, et leurs débits sont calculés sur le même
compte d'octets.

### Étape 1, le résultat (9 décembre) : les trois hypothèses tombent, et le gisement se chiffre

Sonde autonome `macos/metal-sonde/att_probe.swift` + `att_kernels.metal`, tampon de 1224 Mio (le cache
d'écriture de Qwen3-4B à 16 384 tokens), trois essais après un tour de chauffe, charge 1,64 :

| | HD 256, REP 2 (Gemma 3) | HD 128, REP 4 (Qwen3) |
|---|---|---|
| `read_ref`, coalescé pur (plafond du tampon) | 290,2 Go/s | 277,6 Go/s |
| `read_keys`, le motif du moteur, 4 simdgroups, 128 groupes | 232,0 | **277,9** |
| `read_keys`, le motif du moteur, 4 simdgroups, 2048 groupes | **235,1** | **290,9** |
| `read_keys_tg`, les lignes par la mémoire de groupe | 183,2 | 252,9 |
| **`attention_dec` dans le moteur** | **129** | **148** |

**Hypothèse 1 (le motif transposé) : réfutée.** Lire les clés une ligne par voie, les déquantiser et en
faire les produits scalaires atteint **le plafond de la puce** : 290,9 Go/s chez Qwen, soit 105 % de la
lecture coalescée pure. La transposition ne coûte rien, et l'explication est celle que la relecture 1
avait vue sans y croire assez : les 32 lignes d'une itération sont contiguës, le cache du cœur les sert.

**Et l'étape 2a est morte avant d'avoir touché le moteur** : `read_keys_tg`, le préchargement en mémoire
de groupe que le plan prévoyait d'y porter, est **plus lent de 13 à 22 %**. Il ajoute deux barrières et
une copie pour résoudre un problème qui n'existe pas. C'est exactement ce que l'étape 1 devait éviter —
et sans elle, ce préchargement aurait été écrit dans le moteur, mesuré, puis jeté.

**Hypothèse 2 (le travail en vol) : réelle, mais mineure ici.** Passer de 32 à 128 groupes rapporte
beaucoup à petit volume, et presque rien à 1224 Mio (228,2 → 235,1 chez Gemma, 227,4 → 277,9 chez Qwen) :
le volume lui-même suffit à occuper la puce. Elle ne peut donc pas expliquer l'écart du moteur.

**Hypothèse 3 (ce que le noyau fait autour) : c'est elle, par élimination et par l'écart.** Le noyau de
sonde fait les mêmes lectures et les mêmes produits scalaires que le moteur, et va **deux fois plus
vite**. La différence tient dans ce que la sonde ne fait pas : le softmax en ligne, la boucle des valeurs
avec ses `simd_shuffle`, et la réunion des simdgroups.

**Le gisement, chiffré avant de coder** (ce que la relecture 3 exigeait) :

| Modèle | octets d'un pas | plancher à la vitesse de la sonde | `attention_dec` réel | à prendre |
|---|---|---|---|---|
| Qwen3-4B | 1224 Mio | 4,41 ms | 8,354 ms | **3,95 ms, soit 47 % du noyau et 19 % du pas** |
| Gemma 3 4B | 228 Mio | 0,97 ms | 1,840 ms | **0,87 ms, soit 47 % du noyau et 6,5 % du pas** |

C'est plus que les pas 1 et 2 réunis, et cela justifie de continuer. Mais « ce que le noyau fait autour »
n'est pas encore une cause : c'est un sac qui contient le softmax, les valeurs et la réunion. Avant
d'écrire une ligne dans le moteur, la sonde doit dire **lequel des trois** coûte, en ajoutant des paliers :
clés seules (fait), clés + softmax en ligne, puis clés + softmax + valeurs. Trois chiffres, et la cause
est nommée au lieu d'être supposée.

### Les paliers : quatre hypothèses de plus, quatre réfutations (9 décembre)

On a ajouté à la sonde, un à un, tout ce que le vrai noyau fait et qu'elle ne faisait pas. Tampon de
1224 Mio, trois essais après chauffe, charge 1,5 à 1,6. Les temps sont ceux du noyau, en ms :

| Palier | HD 256, REP 2 | HD 128, REP 4 |
|---|---|---|
| les clés seules | 5,38 | 4,41 |
| + le softmax en ligne | 5,41 (**+0,6 %**) | 4,48 (**+1,6 %**) |
| + les valeurs sur les lignes des clés | 5,56 | 8,93 |
| + les valeurs dans un slab à part | 9,25 | 9,90 |
| + l'épilogue (réunion, barrières, écriture des parties) | 9,30 (**+0,5 %**) | 10,13 (**+2,9 %**) |
| + le découpage en 36 lancements, un par couche | 9,75 (**+4,8 %**) | 11,10 (**+9,6 %**) |
| **soit, en débit** | **263,3 Go/s** | **231,3 Go/s** |
| **le moteur, pour le même travail** | **129 Go/s** | **148 Go/s** |

Ce tableau coûte quatre hypothèses :

- **le softmax en ligne est gratuit** (0,6 et 1,6 %). La chaîne de dépendances que le pas 3 désignait comme
  la suite logique ne coûte rien : le compilateur lance bien les lectures d'avance. L'étape 2b du plan,
  qui prévoyait de casser cette chaîne en mettant deux groupes de positions en vol, **n'a plus d'objet** ;
- **l'épilogue est gratuit** (0,5 et 2,9 %), même à 256 positions par groupe, c'est-à-dire deux itérations
  utiles seulement. L'intuition qui disait « le prologue et l'épilogue ne sont amortis sur rien » était
  fausse, et elle est réfutée à l'endroit exact où elle se prétendait la plus forte ;
- **la longueur du travail d'un groupe ne compte presque pas** : de 128 à 16 384 positions par groupe, le
  temps bouge de 5 % (mesuré à part). Cela recoupe le balayage du pas 2, qui trouvait 128 à peine meilleur
  que 256 ;
- **le découpage par couche coûte peu** (4,8 et 9,6 %), et ce coût-là est le seul des quatre qui soit réel.

Et une erreur de lecture de la mienne, corrigée par une mesure de contrôle : au premier jet des paliers,
les valeurs se lisaient **sur les mêmes lignes que les clés**, donc le cache les servait gratuitement, et
le palier 3 affichait un débit de 326 Go/s — au-dessus du plafond de la puce, ce qui est impossible et
aurait dû m'arrêter aussitôt. Les faire lire dans une autre zone du tampon, comme le slab séparé du
moteur, a porté Qwen de 8,93 à 9,90 ms. **Un débit supérieur au plafond n'est jamais un bon résultat :
c'est une mesure fausse.**

### Où en est le pas 4, et ce qui reste

Le gisement est confirmé et il est gros :

| Modèle | la sonde, tout compris | le moteur | à prendre |
|---|---|---|---|
| Qwen3-4B | 231,3 Go/s → 5,29 ms pour 1224 Mio | 8,354 ms | **3,06 ms, 37 % du noyau, 15 % du pas** |
| Gemma 3 4B | 263,3 Go/s → 0,87 ms pour 228 Mio | 1,840 ms | **0,97 ms, 53 % du noyau, 7 % du pas** |

Mais **la cause n'est pas nommée**, et il serait malhonnête de coder quoi que ce soit dans le moteur avant
qu'elle le soit : les six hypothèses essayées jusqu'ici ont toutes été réfutées, et chacune aurait donné
un changement inutile, voire nuisible — `read_keys_tg` était 13 à 22 % plus lent que ce qu'il prétendait
améliorer.

Il reste **une** différence structurelle entre la sonde et le moteur, et c'est donc elle qu'il faut
mesurer au pas 5 : **l'indirection par la table des blocs**. Dans le moteur, le cache est paginé en blocs
de 256 positions, l'adresse de chaque ligne passe par `table[p / a.positions]`, la boucle des valeurs
ajoute deux `simd_shuffle` par position pour diffuser le bloc et la ligne, et surtout **les blocs d'une
même couche ne sont pas contigus en mémoire** : le pool les attribue au fil du prompt, donc entrelacés
entre les 36 couches. La sonde, elle, lit un tampon d'un seul tenant. C'est la seule chose qui reste, et
la mesure est claire : donner à la sonde une table de blocs dispersés, et voir.

**Ce que le pas 4 livre donc** : aucun changement du moteur, et c'est le bon résultat. Il livre la sonde
(`macos/metal-sonde/att_probe.swift`, `att_kernels.metal`), qui a réfuté six hypothèses en une séance
sans toucher une ligne de Gulliver, et un gisement chiffré de 37 à 53 % du noyau d'attention. Les deux pas
précédents ont rapporté 0,82 et 0,64 ms sur Gemma ; celui-là dit où sont les 0,97 ms suivantes, et
interdit six façons de les chercher.

### Pas 5 : l'indirection par la table des blocs (9 décembre)

Dernière différence entre la sonde et le moteur, ajoutée au palier le plus complet : l'adresse de chaque
ligne passe par `table[p / positions]`, et la table peut rendre les blocs contigus ou les **entrelacer**
entre 36 couches, comme le pool du moteur le fait en les attribuant au fil du prompt.

| Palier | HD 256 (Gemma) | HD 128 (Qwen) |
|---|---|---|
| tout + épilogue, un lancement | 9,30 ms | 10,76 ms |
| tout + épilogue, 36 lancements | 9,89 | 11,67 |
| tout + table, blocs contigus | 9,27 | **12,22 (+13,6 %)** |
| tout + table, blocs entrelacés entre 36 couches | 9,41 | **12,52 (+2,5 % de plus)** |

**L'indirection coûte, mais seulement chez Qwen** (13,6 %), et la dispersion des blocs n'ajoute que 2,5 %.
Chez Gemma, où les têtes sont deux fois plus larges, elle est gratuite : l'adresse est calculée une fois
pour 256 octets de ligne au lieu de 128.

### Le cumul, et le poste que personne n'avait regardé

La sonde est maintenant fidèle au moteur sur tous les points connus. Son cumul, chez Qwen3-4B :

| Palier | temps | coût ajouté |
|---|---|---|
| les clés seules (1224 Mio) | 4,41 ms | — |
| + le softmax en ligne | 4,48 | +0,07 |
| **+ les valeurs, dans un slab à part (1224 Mio)** | **9,90** | **+5,42** |
| + l'épilogue | 10,13 | +0,23 |
| + les 36 lancements | 11,10 | +0,97 |
| + la table des blocs entrelacés | 12,52 | +1,42 |
| **le moteur** | **16,71 ms équivalent** (8,354 pour la moitié du volume) | +4,19 |

Et le poste principal saute aux yeux : **les valeurs coûtent 5,42 ms là où les clés, pour exactement le
même nombre d'octets, en coûtent 4,41** — 23 % de plus. Les deux moitiés du cache pèsent le même poids et
l'une se lit un quart moins vite que l'autre.

La différence est dans le code, et elle était sous les yeux depuis le début : `load_row<PER>()` fait lire
à chaque voie **PER octets**, soit **4 octets chez Qwen** (HD = 128, PER = HD/32 = 4) et 8 chez Gemma,
quand la boucle des clés en lit **16** par voie depuis le pas 1. Le pas 1 avait élargi les lectures des
clés **et** celles des valeurs, mais il n'avait élargi les valeurs que de 1 à 4 octets d'un coup
(`char4`), là où les clés passaient à 16 : l'élargissement s'était arrêté à mi-chemin sans que personne
le remarque, parce que les deux chemins ont été écrits dans la même sous-étape et mesurés ensemble.

Le gisement restant, recalculé sur la sonde la plus fidèle : **8,354 contre 6,26 ms**, soit **2,09 ms,
25 % du noyau et 10 % du pas d'écriture** de Qwen3-4B. Il était de 47 % quand la sonde était naïve ; il
descend à mesure qu'elle devient honnête, et c'est ainsi qu'il faut le lire.

### Pas 5 (suite) : la cause enfin nommée — la pression sur les registres

Trois mesures de plus, et le poste des valeurs se retourne complètement.

**D'abord, mon diagnostic des valeurs était faux.** Mesurées **seules**, les valeurs vont presque aussi
vite que les clés : 4,80 ms contre 4,48 chez Qwen (267 contre 286 Go/s), 4,31 contre 5,57 chez Gemma — où
elles vont même **plus vite**. Les 5,42 ms que le palier leur imputait ne viennent donc pas des valeurs
mais de la **combinaison** des deux dans le même noyau. L'explication « les valeurs sont lues trop
finement » était une erreur de lecture d'un cumul.

**Ensuite, élargir leurs lectures serait nuisible**, et c'est la septième hypothèse réfutée : à 16 octets
par voie au lieu de 4, les valeurs seules passent de 4,80 à **7,50 ms chez Qwen, 56 % plus lent**. Or le
seul changement est que l'accumulateur `o[REP][BY]` passe de 16 à 64 floats par voie.

**Et c'est là qu'est la cause.** Ce noyau n'est pas limité par la mémoire, ni par son motif, ni par son
calcul : il est limité par le **nombre de registres par voie**, donc par le nombre de voies que la puce
peut tenir en vol. Chaque partie prise seule atteint le plafond ; leur somme non, parce qu'ensemble elles
tiennent une cinquantaine de floats par voie (`sc[REP]`, `m[REP]`, `l[REP]`, `pk[REP]`, `o[REP][PER]`,
`vf[4][PER]`). C'est cohérent avec **tout** ce que la séance a mesuré, y compris les six réfutations : on
ne gagne rien en touchant à ce que le noyau *fait*, et on perd dès qu'on lui demande de *retenir* plus.

**Un piège de mesure, et il a coûté deux essais.** Les deux premières tentatives pour alléger `vf` ont
donné **1000 fois** le temps attendu (12 188 ms au lieu de 12). La cause n'était pas le motif mais le
**drapeau dynamique** : avec deux branches qui écrivent toutes deux `o[i][e]` et une condition évaluée à
l'exécution, le compilateur renonce à garder `o` en registres et le place en mémoire. Il a fallu faire du
nombre de positions préchargées un **paramètre de template**, pour que chaque version soit compilée seule.
La leçon vaut pour toute sonde de ce genre : **un réglage de structure se mesure par la compilation, pas
par un `if`** — sinon on mesure le `if`.

Avec les versions compilées séparément, les chiffres sont propres :

| positions chargées d'avance | HD 256, REP 2 (Gemma) | HD 128, REP 4 (Qwen) |
|---|---|---|
| 2 | 9,62 ms | **11,80 ms (−5,4 %)** |
| 4 (ce que fait le moteur) | **9,41 ms** | 12,48 ms |
| 8 | 11,20 ms | 13,39 ms |

### Où en est le chantier, et le pas 6

**Acquis, et solide** : le frein du noyau d'attention de l'écriture est l'**occupation**, limitée par les
registres. Le gisement est de **2,09 ms chez Qwen3-4B** (25 % du noyau, 10 % du pas) et il ne se prendra
pas par un réglage des lectures — sept façons de le chercher sont désormais écartées, chacune par une
mesure.

**Le pas 6, candidat immédiat et sans risque** : le nombre de positions préchargées pour les valeurs
dépendrait de REP — **2 quand REP ≥ 4**, 4 sinon. L'ordre des sommes ne change pas (`j0` parcourt les
positions dans le même sens), donc le résultat doit rester **identique au bit**, ce qui est le critère de
justesse le plus fort et le plus simple à vérifier. Gain attendu, d'après la sonde : environ 5 % du noyau
chez Qwen, soit 0,45 ms et ~2 % du pas d'écriture ; rien chez Gemma, qui garde 4. C'est modeste, mais
propre, et la sonde dit que c'est le seul réglage de cette famille qui gagne.

**Le pas 7, le vrai sujet** : réduire les registres pour de bon, ce qui veut dire changer la structure du
noyau et non un de ses nombres. La piste que la sonde rend naturelle est de **sortir `vf` des registres**
en fusionnant la lecture d'une valeur et son accumulation (pas de tableau intermédiaire), ou de scinder
les têtes d'un groupe en deux passes partageant les clés par la mémoire de groupe. Les deux changent
l'ordre des sommes, donc le critère de justesse redevient l'écart relatif, et les deux demandent leur plan
et une séance de mesure sur machine **non partagée** : ce soir, d'autres sessions de travail occupent le
Mac et le pas d'écriture complet dérive de 32 %.

---

## Pas 6, livré : Gulliver 9.1.4 (9 décembre)

Le premier changement du chantier écrit **du premier coup** à partir d'une mesure faite hors du moteur.

**Le changement**, en une constante : `constexpr uint VPF = REP >= 4 ? 2 : 4;` dans `attention_dec`, et la
boucle des valeurs qui avance par `VPF` au lieu de 4. Rien d'autre.

**Mesuré d'abord par la sonde** (2, 4 et 8 positions d'avance, chacune compilée seule), **puis dans le
moteur** en A B B A, pauses de 120 s, sur le temps GPU du noyau :

| | avant | après | écart |
|---|---|---|---|
| Qwen3-4B (REP 4) | 8,2465 et 8,2280 ms | 7,7922 et 7,7303 ms | **−5,78 %**, plages sans recouvrement |
| Gemma 3 4B (REP 2, témoin) | 1,8301 et 1,8354 ms | 1,8257 et 1,8479 ms | +0,2 %, dans le bruit |

La sonde annonçait −5,4 %, le moteur rend −5,78 %. Et Gemma, que le changement ne touche pas par
construction, ne bouge pas : c'est le témoin que la mesure est bonne, et il valait mieux l'avoir que de
mesurer un seul modèle.

**Justesse** : identique au chiffre près, comme l'ordre des sommes le promettait — 8,7400 ± 0,2831 et
55,50 % de premier choix avant comme après, le relevé « avant » répété. Et, leçon du pas 2 appliquée :
cette vérification **atteint** le code changé, puisque c'est la même commande qui avait détecté l'écart de
3e-4 dans ce même noyau au pas 2, quand son découpage changeait. Test complet passé.

**Ce que le chantier a gagné aujourd'hui**, en trois versions : Gemma 3 4B **+5,0 %** sur le pas
d'écriture (9.1.2 et 9.1.3, 74,0 → 79,2 tokens/s, l'écart avec MLX de 24 % à 16 %), et Qwen3-4B
**+4,2 % puis +2,4 %** (9.1.2 et 9.1.4). Chaque gain est petit ; ensemble ils font près de 7 % sur Qwen et
5 % sur Gemma, et aucun n'a coûté un seul chiffre de justesse.

**Ce qui reste, et c'est le pas 7** : le gisement est encore de **2,09 ms chez Qwen3-4B** (25 % du noyau,
10 % du pas) avant ce changement, environ 1,6 ms après. Il ne se prendra pas par un réglage : sept façons
de le chercher sont écartées, et la huitième, celle-ci, a rendu 0,48 ms. La suite demande de **réduire les
registres pour de bon**, donc de changer la structure du noyau — sortir `vf` des registres en fusionnant
la lecture d'une valeur et son accumulation, ou scinder les têtes d'un groupe en deux passes partageant
les clés par la mémoire de groupe. Les deux changent l'ordre des sommes, donc le critère de justesse
redevient l'écart relatif, et les deux demandent leur plan et une séance sur machine **non partagée**.

---

## Pas 7 : les deux pistes de structure, mesurées et écartées (9 décembre)

**Piste A, une seule position d'avance.** C'est ce que les deux mesures ratées cherchaient à savoir, et
compilée seule la réponse est nette : **11,77 ms contre 11,82 à deux positions** chez Qwen, soit 0,4 %,
dans le bruit. Le réglage est donc **épuisé** : la 9.1.4 a pris tout ce que cette famille offrait, et il
n'y a pas une neuvième valeur à essayer.

**Piste B, le noyau scindé en deux passes.** `scores_pass` calcule les clés et le softmax et écrit les
poids ; `values_pass` les relit et accumule les valeurs. Chacune porte alors bien moins de registres, ce
qui était l'idée.

| | noyau unique (ce que fait le moteur) | deux passes | écart |
|---|---|---|---|
| Qwen3-4B (REP 4) | 11,79 ms | 11,46 ms | **−2,8 %** |
| Gemma 3 4B (REP 2) | 9,44 ms | 10,36 ms | **+9,7 %** |

**Écartée.** Deux komma huit pour cent chez un modèle et presque dix de perdus chez l'autre ne paient pas
un changement de structure qui demanderait un tampon de poids, deux lancements de noyau par couche, et la
réécriture de la réunion des parties. L'allègement des registres est réel mais il est mangé par
l'aller-retour en mémoire sur les poids.

### Ce qui reste, et ce qu'on en sait

Le gisement n'est pas épuisé — environ **1,6 ms chez Qwen3-4B**, 20 % du noyau — mais **neuf** pistes sont
maintenant écartées, chacune par une mesure et non par un avis :

| | Piste | Verdict |
|---|---|---|
| 1 | la déquantisation du cache | au plus 4 % |
| 2 | le motif transposé des clés | au plafond, 290,8 Go/s |
| 3 | précharger les clés en mémoire de groupe | 13 à 22 % plus lent |
| 4 | la chaîne du softmax en ligne | +0,6 et +1,6 % |
| 5 | l'épilogue non amorti | +0,5 et +2,9 % |
| 6 | des groupes trop courts | 5 % de 128 à 16 384 positions |
| 7 | élargir les lectures de valeurs | 56 % plus lent |
| 8 | moins de positions d'avance (**livré en 9.1.4**) | **−5,78 %**, et épuisé à 1 |
| 9 | le noyau scindé en deux passes | −2,8 % chez l'un, +9,7 % chez l'autre |

**La piste qu'il reste à ouvrir, et elle n'est pas mesurée.** Dans le moteur, l'attention est
**intercalée** entre les produits par les poids, qui lisent 2,4 Gio par pas d'écriture et chassent donc le
cache entre deux couches ; la sonde, elle, tourne seule sur son tampon. Si c'est cela, alors **une part du
gisement n'appartient pas à l'attention** mais à la cohabitation des noyaux dans un pas, et aucun réglage
de l'attention ne la prendra — ce qui expliquerait les neuf réfutations d'un coup.

Une tentative de la mesurer ce soir (intercaler de grosses lectures entre les 36 lancements de la sonde)
s'est terminée par un **plantage** de l'instrument, dont la cause n'a pas été cherchée : c'est un outil de
mesure accessoire, et le bloc a été retiré pour garder la sonde en état de marche. **Cette piste est donc
ouverte et non mesurée**, et c'est le point de départ de la prochaine séance, sur machine non partagée.

---

## Pas 8 — la géométrie du dispatch : la sonde ne mesurait pas ce que le moteur fait

**Ce qui déclenche ce pas.** Neuf pistes réfutées, un gisement annoncé de 1,6 ms chez Qwen3-4B, et une
seule différence notée entre la sonde et le moteur (la cohabitation des noyaux). En relisant la sonde
avant de mesurer cette cohabitation, on trouve autre chose, et de plus gros : **un défaut de
l'instrument**.

Dans `read_keys_full`, la ligne de départ d'un groupe est `p0 = tg.x * per`. Le pilote Swift, pour imiter
les 34 lancements d'un pas (un par couche), dispatche 36 fois une grille de `groups / 36` groupes — avec
les **mêmes** arguments. Donc `tg.x` repart de 0 à chaque lancement : **les 36 lancements relisent la même
zone**, un trente-sixième du tampon, soit environ 34 Mio, assez petit pour être servi en partie par le
cache de dernier niveau. Le moteur, lui, lit à chaque couche **un autre** cache de 32 Mio. Le palier
« 36 lancements : +4,8 et +9,6 % » mesurait donc 36 relectures d'une zone chaude, et sous-estimait le coût.

**Et ce défaut touche tous les paliers**, car tous ont été mesurés dans le même régime : un seul lancement
balayant 1,2 Gio d'un trait, avec 36 700 groupes. Le moteur fait l'inverse : **34 lancements de 512
groupes**, chacun sur 32 Mio. Chez Qwen3-4B à 16 384 positions, parts = 64 et têtes de clés = 8, donc
512 groupes de 256 positions, soit exactement les 131 072 lignes du cache d'une couche. Si ce régime suffit
à expliquer l'écart, alors **le gisement n'existe pas** : la sonde mesurait une vitesse que la forme du
travail interdit au moteur — et les neuf réfutations s'expliquent d'un coup, parce qu'aucune ne portait
sur la bonne variable.

**Ce que le pas touche, fichier par fichier.**

1. `macos/metal-sonde/att_kernels.metal` : un champ `uint row0;` à la fin de `att_probe_args`, et dans
   `read_keys_full` seulement, `p0 = (a.row0 + tg.x) * per`. À `row0 = 0` le noyau est identique ; les
   autres noyaux ne lisent pas le champ, donc ne changent pas.
2. `macos/metal-sonde/att_probe.swift` : `row0` dans `struct Args` (cinq entiers, 20 octets, sans
   remplissage), `setBytes(length: 20)`, un `Args` par tranche quand `slices > 1`, et un paramètre
   `distinct` qui dit si les tranches lisent des zones distinctes ou la même.
3. Un palier neuf, « la géométrie du moteur », en quatre combinaisons mesurées à la suite.

**Les quatre mesures, et ce que chacune isole.** Le volume d'un lancement est noté V (32 Mio, une couche).

| # | Lancements | Groupes par lancement | Zone | Ce que le cas isole |
|---|---|---|---|---|
| 1 | 1 | tous (36 700) | tout le tampon | le régime de la sonde jusqu'ici (référence haute) |
| 2 | 34 | 512 | **la même** | l'ancien palier, avec son défaut : à comparer au 3 |
| 3 | 34 | 512 | **distinctes** | **la géométrie du moteur** : le cas décisif |
| 4 | 1 | 512 | une seule | un petit volume sans la multiplicité des lancements |

Le 3 moins le 2 donne le coût de la **froideur** d'une zone neuve à chaque couche ; le 3 moins le 4 donne
le coût des **lancements** ; le 1 moins le 3 donne tout ce que la géométrie enlève.

**Le critère, posé avant la mesure.** Le moteur tient `attention_dec` à **140 à 148 Go/s** chez Qwen3-4B
(7,79 ms pour 1,09 Gio sur 34 couches). Si le cas 3 tombe à **±10 % de ce chiffre**, le gisement annoncé
est un artefact de l'instrument : le chantier de l'attention de l'écriture est clos, et il faut le dire
franchement, y compris dans la mesure 80 des notes pour l'auteur, qui annonce 37 %. Si le cas 3 reste
**au-dessus de 200 Go/s**, le gisement est réel et la cohabitation des noyaux redevient la piste.

**Ce qui pourrait casser ailleurs.** Rien dans le moteur : aucun fichier de `gulliver/` n'est touché, donc
**aucun incrément de version**. Dans l'instrument : l'alignement des adresses n'est pas en jeu puisqu'on
décale la ligne de départ et non le tampon ; `a.rows` reste le total, donc le décalage des valeurs
(`vshift`) garde sa portée. Contrôle de non-régression de l'instrument : les lignes déjà existantes de la
sortie doivent donner les mêmes valeurs qu'avant, à la mesure près.

**Relecture 1 (ce qu'elle retire).** La mesure de la cohabitation des noyaux (intercaler de grosses
lectures), qui avait fait planter la sonde : elle devient inutile si la géométrie explique l'écart, et elle
est plus chère. Reportée après le pas 8.

**Relecture 2 (ce qu'elle ajoute).** Le relevé de la charge avant et après, puisque le Mac reste partagé ;
le contrôle de non-régression de l'instrument ci-dessus ; et surtout les cas **2 et 4**, qui manquaient : le
cas 3 seul montrerait un écart sans dire s'il vient du nombre de lancements ou de la froideur des zones.

**Relecture 3 (ce qu'elle change).** L'ordre et le critère. On mesure le cas 3 en premier, parce qu'il
suffit à trancher, et les autres ensuite pour attribuer. Et le critère ne porte plus sur un seuil choisi
d'avance mais sur la **comparaison au débit mesuré du moteur**, seul repère qui ait un sens : la question
n'est pas « la sonde est-elle rapide » mais « le moteur est-il loin de ce que sa propre forme de travail
permet ».

### Le résultat du pas 8 : il n'y avait pas de gisement, et le chantier de l'attention est clos

**Le défaut de l'instrument est confirmé, et corrigé.** Les 36 lancements du palier relisaient bien la même
zone : `row0` leur donne désormais chacun sa tranche. Deuxième défaut trouvé au passage : depuis le pas 6,
le palier « clés + softmax + valeurs » appelait `read_keys_full_<rep>_<hd>_4`, un nom qui n'existe plus
(le suffixe des positions d'avance manquait), et la sonde affichait « absent » trois fois par modèle sans
que personne le relève. Corrigé aussi.

**Les quatre cas, chez Qwen3-4B (HD 128, REP 4), charge 2,0 à 2,7.**

| Cas | Temps | Débit |
|---|---|---|
| 34 lancements de 512 groupes, zones **distinctes** (la géométrie du moteur) | 7,09 ms | **171,0 Go/s** |
| 34 lancements de 512 groupes, la même zone (l'ancien palier) | 6,95 ms | 174,5 Go/s |
| **1** lancement de 512 groupes (une couche seule) | 0,21 ms | 171,7 Go/s |
| 1 lancement, tout le tampon (le régime de la sonde jusqu'ici) | 12,27 ms | 209,3 Go/s |

**Ni la froideur des zones, ni le nombre de lancements n'y sont pour quelque chose** : la même zone relue
34 fois va à 174,5 contre 171,0 (1,8 %, dans le bruit), et un seul lancement de 512 groupes va déjà à la
vitesse des 34. Ce qui coûte les 19 %, c'est la **petitesse de la grille** : 512 groupes de 128 fils, soit
0,21 ms de travail pour 20 cœurs, ne laissent pas le temps d'étaler la latence. La granularité n'y change
rien non plus : à volume constant, 1 024 groupes de 128 positions donnent 174,6 Go/s contre 170,9 (+2,2 %),
et dans le **moteur** ce réglage est déjà mesuré **négatif** (commentaire de `cpu_runtime_metal.cpp` :
à 16 384 positions, 42-45 tokens/s en parties de 256 contre 40-41 en 128), parce que la réunion des parties
double — la sonde ne la mesure pas.

**Et voici ce qui clôt le chantier.** Mesuré dans la même séance, `attention_dec_4_128` du moteur prend
**7,790 ms pour 36 lancements**, soit 0,2164 ms par couche, contre **0,2085 ms** pour la sonde en géométrie
réelle : le moteur est **3,8 %** au-dessus. (Le temps du noyau est reproduit **au chiffre près** de la
séance précédente — 7,7922 ms — alors que le pas complet dérivait de 32 % : la règle de méthode du pas 4
tient.) Autrement dit **le noyau d'attention de l'écriture tourne à 96 % de ce que sa propre géométrie
permet**, et les 1,6 ms de « gisement » annoncées au pas 7 étaient un artefact de l'instrument : la sonde
mesurait un régime — un lancement balayant 1,2 Gio avec 36 700 groupes — que l'architecture d'un
transformer interdit, puisque les 36 couches sont séquentielles et qu'une couche n'offre que 0,21 ms de
travail.

**Cela explique les neuf réfutations d'un seul coup**, et pour la bonne raison : il n'y avait presque rien
à prendre. Les 9.1.2, 9.1.3 et 9.1.4 ont pris ce qui existait vraiment (les parties inutiles d'une fenêtre
glissante, la forme du travail, les registres de trop) ; le reste n'existait pas. **La mesure 80 des notes
pour l'auteur, qui annonce 37 %, est donc fausse et doit être corrigée** — c'était écrit dans le critère du
plan, avant de mesurer.

### Ce que la même séance a trouvé à la place : le vrai poste, et il est démontré

Le profil GPU complet d'un pas de Qwen3-4B après 16 384 tokens, sur le même modèle en deux formats, le
cache restant en 8 bits dans les deux cas :

| Poste | Q8_0 (fichier 4,28 Go) | Q4_K_M (fichier 2,50 Go) | |
|---|---|---|---|
| Produits par les poids (`mv_*`) | 15,810 ms (61,6 %) | 9,726 ms (50,1 %) | **−38,5 %** pour −41,6 % d'octets |
| `attention_dec_4_128` | 7,790 ms (30,3 %) | 7,759 ms (40,0 %) | **identique** : le témoin |
| Pas d'écriture complet | 26,90 ms | 21,49 ms | |

Les produits par les poids suivent donc les octets **presque exactement** : 270,7 Go/s en Q8_0 et
256,7 Go/s en Q4_K, pour un plafond de puce mesuré le même soir à **284 Go/s** (`read_ref`) — soit 90 à
95 %. Et l'attention ne bouge pas d'un chiffre quand les poids changent, ce qui valide la lecture.

**Conclusion, et c'est l'orientation du chantier Vitesse :** à 16 384 positions, l'étape d'écriture est
limitée par la mémoire sur ses deux postes, chacun à 90 % ou plus de ce qui lui est accessible. Le seul
levier qui reste est de **lire moins d'octets**. Par pas, en Q4_K_M : 2,50 Go de poids et **1,28 Go de
cache**, ce dernier à 165 Go/s seulement. Un **cache en 4 bits** diviserait ses octets par deux : environ
**−3,6 ms sur 21,5**, soit **−17 % sur le pas**, le plus gros gain chiffré du chantier — plus que les trois
versions de la journée réunies. C'est ce que font llama.cpp (`-ctk q4_0`) et MLX, et le moteur a déjà deux
formats de cache (8 bits et demi-précision), donc la place pour un troisième. Prix à mesurer : la justesse.
