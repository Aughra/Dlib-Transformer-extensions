# Plan — le seuil de découpage des têtes de l'attention d'écriture

> Chantier Vitesse, point 2 de l'ordre décidé avec l'humain : « lire les noyaux Metal de llama.cpp
> (`flash_attn_ext`) et de MLX (`sdpa_vector`) pour voir ce qu'ils font de mieux ». 2026-12-09.

## Ce que la lecture du code des concurrents a montré

Les trois moteurs calculent la même chose, avec trois géométries différentes. Pour une tête de
128 valeurs, cache en 8 bits :

| | Gulliver `attention_dec` | llama.cpp `flash_attn_ext_vec` | MLX `sdpa_vector_2pass_1` |
|---|---|---|---|
| Voies par position | 1 | 8 (`NL = 32/NE`, `NE = 4`) | 32 (`BD`) |
| Positions par simdgroup | 32 | 4 (`NE`) | 1, mais 4 préchargées (`TK`) |
| Octets contigus par instruction de lecture des clés | 16 | 64 | 256 |
| Têtes de requête du groupe traitées ensemble | **REP, toutes** | 1 (`NQPSG`) | 1 ; `HPT` dans la variante `_gqa` |
| Relectures du cache par pas | **1** | REP | REP, ou REP/`HPT` |
| Parties | longueur fixe (128 ou 256), nombre variable | **nombre fixe (32)**, longueur variable | nombre variable |
| Réduction du produit scalaire | `simd_sum` entier | `simd_shuffle_down` partiel | `simd_sum` entier |

**Le fait central** : Gulliver est le seul des trois à ne lire chaque octet du cache **qu'une fois**
par mot écrit. llama.cpp le relit REP fois (quatre pour Qwen3), MLX aussi sur son chemin ordinaire —
sa variante `sdpa_vector_2pass_1_gqa`, récente, ne descend qu'à REP/`HPT`, et son commentaire dit
explicitement pourquoi elle existe : « each K/V byte is read G / HPT times instead of G times ».

**Ce que ça démontre** : ils lisent deux à quatre fois plus d'octets que nous et vont pourtant 7 à
10 % plus vite. Ce noyau n'est donc pas borné par la mémoire — quatrième démonstration
indépendante du diagnostic des mesures 83, 86 et 87, cette fois par les concurrents et non par une
mesure de nous.

**Ce que ça désigne** : nous avons échangé des octets contre des **registres**. Traiter les REP têtes
ensemble divise les octets par REP, mais multiplie l'accumulateur par REP (`o[REP][PER]`, `sc[REP]`,
`pk[REP]`, `m[REP]`, `l[REP]`). Nos concurrents font l'inverse : ils gaspillent des octets — gratuits,
on vient de le voir — pour garder un accumulateur réduit, donc beaucoup de voies en vol. llama.cpp
lance 32 parties × 8 têtes de clés × 4 têtes de requête = **1 024 threadgroups** là où nous en
lançons 16 × 8 = **128** pour le même travail.

## Ce qui se vérifie, et pourquoi c'est bon marché

Ce choix-là, Gulliver l'a **déjà** : `regroup()` et `kv_div` (`metal_device.cpp`) savent lancer REP
fois plus de threadgroups à REP = 1, chacun relisant les mêmes clés. Le moteur s'en sert quand il
manque de travail, sous un seuil écrit en dur :

    while (gr.rep >= 4 && gr.rep % 2 == 0 && parts * gr.l.heads * tokens < 64)

**Le seuil est 64, et il a été réglé le 2026-11-23**, sur le 30B-A3B, avant les lectures larges des
clés, avant le réglage de `VPF`, avant que les parties partent de la fenêtre glissante. Le commentaire
du code garde sa mesure : +3,6 % à 512 positions, −12 % (estimé) à 4 096.

**L'hypothèse à tester, posée honnêtement.** Un threadgroup d'`attention_dec` tient `ATT_SG` = 4
simdgroups, donc 64 threadgroups font 256 simdgroups, soit environ treize par cœur sur les vingt du
Mac mini. Ce n'est pas « trois par cœur » : c'est à peu près ce qu'un cœur peut tenir en vol quand
chaque voie porte 40 à 56 registres. **L'hypothèse est donc faible**, et c'est ce qui la rend digne
d'être mesurée plutôt que supposée : le seuil est peut-être déjà au bon endroit, et c'est une réponse
acceptable. Ce qui a changé depuis novembre, en revanche, est réel : les lectures larges des clés, le
réglage de `VPF`, les parties qui partent de la fenêtre glissante — autant de choses qui déplacent le
coût en registres, donc le point d'équilibre.

**Une réserve à écrire d'avance.** La zone 1 024 à 8 192 positions n'a **pas** été comparée aux autres
moteurs : la mesure 88 portait sur 16 384. On n'y optimise donc pas contre llama.cpp ni MLX, mais
contre nous-mêmes — ce qui reste légitime (deux pour cent gagnés sont deux pour cent), à condition de
ne pas écrire que l'écart avec les concurrents s'est réduit.

**Une limite du mécanisme, qui borne le gain possible.** La boucle n'agit que tant que `rep >= 4` :
à REP = 4 (Qwen3) elle ne peut diviser qu'**une fois**, jusqu'à REP = 2, jamais 1. Le cache serait
relu deux fois, pas quatre. Le gain comme la perte sont donc à moitié de ce que la lecture des
concurrents suggère.

**Critère vérifiable** : à seuil relevé (128, 256), le débit d'écriture gagne-t-il à 1 024, 2 048,
4 096 et 8 192 positions, en mesures alternées, sans perdre ailleurs ?

**Pourquoi c'est bon marché** : un seul nombre change. Aucun noyau Metal n'est touché, aucun calcul
n'est modifié (le commentaire du code le dit : « Mêmes calculs par tête de requête »), donc la
justesse ne peut pas bouger — mais on la vérifie quand même.

## Les étapes, dans l'ordre

1. **Généraliser le témoin existant.** `GULLIVER_DEC_SPLIT` n'accepte aujourd'hui que `0` (garder un
   threadgroup par tête de clés). Lui faire accepter un nombre : le seuil. `0` garde son sens
   (aucun découpage), absent garde 64. Fichier : `gulliver/engine/metal_device.cpp`, la lambda
   `no_dec_split` et la boucle qui suit. Vérifier : le build passe, et `GULLIVER_DEC_SPLIT=0` donne le
   même débit qu'avant (le témoin n'a pas changé de sens).
2. **Relever le régime réel.** Sur le modèle de référence (Qwen3-VL 4B Thinking, 8 têtes de clés,
   REP = 4), vérifier par le profil (`GULLIVER_GPU_PROFILE`) **quel** noyau tourne à chaque seuil —
   `attention_dec_4_128` à 64, `attention_dec_2_128` ou `_1_128` au-dessus. Le profil sert ici à
   nommer le noyau, pas à chronométrer : il coûte 5 % et crée un encodeur par noyau (mesure 88).
   La zone où le seuil peut agir se calcule d'avance : `part_len` vaut 128 sous 2 048 positions et 256
   au-delà, donc 512 → 4 parties (32 threadgroups, découpé aujourd'hui), 1 024 → 8 parties
   (64, **pas** découpé, la condition étant stricte), 4 096 → 16 parties (128), 16 384 → 64 (512).
   **La zone à instruire est donc 1 024 à 8 192 positions**, et 512 sert de point de contrôle.
3. **Le point de contrôle, d'abord.** À 512 positions, le seuil de 64 découpe déjà : `GULLIVER_DEC_SPLIT=0`
   (aucun découpage) doit donc être **plus lent** que le réglage courant, d'environ les 3,6 % que
   novembre a mesurés. Si le banc ne reproduit pas ce signe-là, le reste des mesures ne veut rien dire
   et on s'arrête pour chercher la cause. C'est le garde-fou de la séance.
4. **Mesurer en alternance** (règle de mesure : A B A B dans la même séance, charge relevée) :
   `bench_runtime` sur 1 024, 2 048, 4 096 et 8 192 positions, **trois seuils** — 64 (actuel), 128 et
   256 —, trois tours chacun, assez de pas d'écriture pour sortir du bruit (au moins 32).
5. **Trancher, sur un critère posé d'avance.** On garde un seuil nouveau si, sur **au moins deux**
   longueurs, il gagne **2 % ou plus** et que les trois tours vont tous dans le même sens, **sans
   perdre** sur les autres longueurs mesurées. Le seuil gardé peut être 128 plutôt que 256 : il doit
   ne toucher que la zone où il gagne, et laisser les longs contextes au régime d'aujourd'hui, que
   novembre mesurait perdant de 12 %. Sinon → documenter que le seuil de novembre tient, et clore.
6. **Vérifier la justesse** si le seuil change : `perplexity_runtime … metal` par paquets de 8 tokens
   sur le modèle de référence, identique au chiffre connu.
7. **Documents et commit** : notes pour l'auteur (mesure nouvelle, partie Vitesse), feuille de route
   (point 2 : le reste de lecture de code est fait), tests de vitesse, mémo (le témoin), journal,
   reprise ; version `patch` si le code change, `minor` si un réglage nouveau apparaît.

## Ce qui pourrait casser ailleurs

- Le témoin `GULLIVER_DEC_SPLIT=0` est employé dans les mesures passées et peut-être dans un script :
  son sens doit être gardé à l'identique (`grep` avant de changer).
- `regroup()` sert aussi aux têtes que les noyaux ne prennent pas (REP = 7 de Qwen2.5) : la boucle du
  seuil ne doit pas changer ce chemin-là, qui part déjà de `rep = 1`.
- **Les sorties ne sont pas identiques au bit près** d'un REP à l'autre : la note du 2026-11-23 le dit
  (« le compilateur de Metal arrondit un peu autrement les instances à 2 et à 8 têtes »). La
  vérification de perplexité n'est donc pas une formalité, et un écart au dernier chiffre est attendu,
  pas un défaut ; ce qui se vérifie est qu'il reste au niveau du bruit de l'arrondi.
- Un seuil trop haut ferait relire le cache sur de longs contextes, là où novembre mesurait −12 % :
  le changement, s'il est gardé, doit rester **borné** et ne pas toucher le régime des longs contextes.
- Les têtes de 256 valeurs (Gemma 3) sont hors de la boucle (condition `hd == 64 || hd == 128`) :
  rien à vérifier de ce côté.
