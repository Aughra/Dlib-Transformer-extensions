# Plan — le partage des lectures entre les tokens d'une passe (chantier Vitesse)

> Ouvert le 2026-12-09 après la mesure 84 et la 9.1.5, qui ont établi, l'une dans la sonde et l'autre dans
> le moteur, qu'une passe de plusieurs tokens **relit le cache une fois par token** là où les produits par
> les poids partagent leur travail. Chiffres : passe de 8 tokens de Qwen3-4B Q4_K_M après 16 384 tokens,
> attention **×6,00** (7,795 → 46,739 ms, **73,5 %** de la passe) contre poids **×1,45** (par les
> accélérateurs neuronaux). Et à octets constants, servir 8 requêtes par lecture coûte **1,87** et non 8.

## La question, posée de façon à pouvoir y répondre sans écrire de noyau

Le moteur a **deux** chemins pour l'attention, choisis par une seule bascule
(`step = T <= metal_device::max_tokens`, soit 8) :

- le chemin des **étapes** : `attention_dec`, un groupe par (partie, tête de clés, token), donc une
  relecture du cache par token ;
- le chemin des **prompts** : `attention_mtile`, qui partage les lignes du cache entre les tokens d'une
  tuile, et surtout **`attention_flat`**, qui tourne sur les **accélérateurs neuronaux** — c'est-à-dire
  exactement le mécanisme qui fait que les poids, eux, ne coûtent que 1,45 fois.

La question n'est donc pas « comment écrire une tuile dans `attention_dec` » mais **« pour une passe de
8 tokens, le chemin des prompts bat-il le chemin des étapes ? »**. Si oui, le chantier se réduit à router
ces passes vers un chemin qui existe déjà, ce qui est sans commune mesure avec l'écriture d'un noyau.

## Ce que le pas touche, fichier par fichier

1. `gulliver/engine/cpu_runtime_metal.cpp` : une fonction `step_limit()`, lue une fois, qui vaut
   `metal_device::max_tokens` par défaut et le témoin `GULLIVER_STEP_MAX` sinon. Elle remplace
   `metal_device::max_tokens` aux **quatre** endroits qui décident du chemin, et nulle part ailleurs :
   - ligne 378, le dimensionnement des tampons (`T` arrondi à 32 au-delà) ;
   - ligne 395, l'allocation des entrées de prompt en demi-précision ;
   - ligne 884, la bascule `step` de la passe ;
   - ligne 1055, la même bascule recalculée dans la lambda des produits.
   **À ne pas changer** : la ligne 468 (`takes_gpu`), sinon une passe de 8 tokens ne serait plus admise sur
   le GPU du tout — `gpu_prompt_min_` vaut 24 — et irait au processeur, ce qui mesurerait autre chose ;
   ni la ligne 350 ni la 367, qui dimensionnent d'après la plus grande passe possible.
2. `gulliver/tests/bench_runtime.cpp` : un **contrôle de justesse** de la passe groupée. Il manque, et il
   est indispensable : rien ne vérifie aujourd'hui que les logits d'une passe de `draft` tokens valent ceux
   de `draft` passes d'un token. Le banc fait donc les deux sur deux séquences distinctes, avec les mêmes
   tokens, et compare les logits de chaque position.

## Pourquoi le contrôle de justesse n'est pas optionnel

Trois raisons, dont la dernière est décisive :

- Le témoin bascule des passes courtes vers un chemin dimensionné pour des passes longues ; si un tampon
  manque, le résultat est faux **sans que rien n'échoue**, et la mesure serait un chiffre sans signification.
- Le contrôle de justesse du démarrage (`check_gpu`) ne compare GPU et processeur que sur des passes d'un
  token : il ne touche pas ce chemin.
- Et si le chantier aboutit, le routage des passes de plusieurs tokens sera livré : il faut alors un
  contrôle permanent, pas un contrôle improvisé le jour de la mesure.

## Le critère, posé avant la mesure

Le chemin des étapes prend aujourd'hui **46,739 ms** d'attention pour une passe de 8 tokens (36 couches,
16 384 positions, Qwen3-4B). Le chemin des prompts est retenu comme piste si son attention tient sous
**30 ms**, c'est-à-dire s'il gagne au moins **36 %**. Entre 30 et 46 ms, la piste est notée mais ne justifie
pas de livrer un routage. Au-dessus, elle est écartée. Et dans tous les cas, **le temps de la passe
entière** est relevé, car le chemin des prompts change aussi les produits par les poids : un gain sur
l'attention payé par une perte plus grande ailleurs ne vaut rien.

## Ce qui pourrait casser

- **Les tampons.** C'est le risque principal, traité par le contrôle de justesse ci-dessus.
- **Les mélanges d'experts** : le chemin des prompts leur impose la forme des produits groupés
  (`moe_prompts`), que tous les modèles n'ont pas. Le témoin ne sera essayé que sur un modèle dense.
- **Le défaut du témoin.** Sans la variable d'environnement, `step_limit()` rend exactement
  `metal_device::max_tokens` : le comportement livré est inchangé, et c'est ce que le test complet vérifie.
- **Les couches à fenêtre glissante** : `part_len` vaut `max_pos + 1` quand `step` est faux (ligne 893), ce
  qui change la découpe ; sur Gemma 3 la mesure devra être refaite à part, pas déduite de Qwen.

## Relecture 1 — ce qu'elle retire

L'idée d'écrire tout de suite une tuile de 2 tokens dans `attention_dec` (gain estimé −26 % par la
mesure 84). C'est retiré de ce pas : écrire un noyau avant d'avoir mesuré le chemin qui existe déjà serait
reprendre l'erreur que la soirée a justement corrigée. Retirée aussi l'idée de mesurer d'abord sur Gemma 3 :
un seul modèle dense suffit à trancher, et Gemma a une fenêtre glissante qui ajoute une variable.

## Relecture 2 — ce qu'elle ajoute

Deux manques. (a) Le relevé du **temps de la passe entière** à côté de celui de l'attention : le chemin des
prompts change aussi les produits par les poids, et l'un peut manger l'autre — sans cette précaution on
pourrait livrer une régression en croyant livrer un gain. (b) La liste explicite des endroits **à ne pas
changer** (lignes 468, 350, 367), car c'est là qu'une erreur serait silencieuse : la passe tomberait sur le
processeur et la mesure comparerait le processeur au GPU sans le dire.

## Relecture 3 — ce qu'elle change

Deux choses. L'**ordre** : le contrôle de justesse du banc est écrit et vérifié **avant** d'ajouter le
témoin, sur le chemin actuel, de sorte qu'on sache qu'il passe quand rien n'a changé — sinon un échec ne
dirait pas si le contrôle est faux ou si le témoin casse quelque chose. Et le **critère**, qui portait
d'abord sur le rapport à une passe d'un token (×6,00 contre ×1,45) : il porte maintenant sur des
millisecondes mesurées, parce que le rapport se dégraderait mécaniquement si la passe d'un token devenait
plus lente, ce qui donnerait un faux succès.


---

## Résultat : le chemin des prompts est écarté, selon le critère posé avant la mesure

Mesuré le 2026-12-09, Qwen3-4B Q4_K_M, 16 384 tokens de prompt, passes de 8 tokens, 41 passes, profils GPU
**purs**. Machine **partagée** (charge de 13,3 au début et 3,75 à la fin) : les temps absolus de cette
séance sont gonflés d'environ un quart — `attention_dec` y donne 58,59 ms là où la séance de 2,0 de charge
donnait 46,74 — mais les deux chemins ont été mesurés **dans la même minute**, donc leur rapport tient.

| Chemin de la passe de 8 tokens | Attention | Passe entière |
|---|---|---|
| **Étapes** (`attention_dec_4_128` ×36) | **58,59 ms** (74,4 %) | 79,66 ms |
| **Prompts** (`attention_flat_128` ×36 et `kv_gather` ×36) | 76,74 + 19,55 = **96,29 ms** (96,0 %) | 140,69 ms |

**Le chemin des prompts est 1,64 fois plus lent sur l'attention et 1,77 fois sur la passe.** Le critère
demandait moins de 30 ms : la piste est **écartée**, et sans hésitation possible.

**Pourquoi, et c'était prévisible une fois le profil lu** : le chemin des prompts commence par `kv_gather`,
qui **recopie tout le cache** dans un tampon contigu avant de l'attaquer — 19,55 ms, un cinquième de son
coût. Cette copie est un bon calcul pour un prompt de 16 384 requêtes, qui l'amortit ; elle est absurde
pour 8. Et `attention_flat` est taillé pour des centaines de lignes de requête : avec 8 tokens, il tourne
à vide.

**Ce que la mesure a aussi montré, et qui vaut d'être noté** : le témoin laisse la passe d'**un** token sur
le chemin des étapes (`GULLIVER_STEP_MAX=1` veut dire « une étape, c'est au plus un token »), ce qui en fait
un **témoin interne** ; or la génération d'un token passe de 20,73 à 24,35 ms entre les deux lancements,
soit 17 % — la mesure de la dérive de la machine pendant la séance. C'est une raison de plus de ne juger
que sur le rapport, pris dans la même minute.

**Ce qui reste, et c'est maintenant la seule piste** : la **tuile dans `attention_dec`** — un groupe qui
traite plusieurs tokens au lieu d'un, pour que les lignes du cache servent plusieurs requêtes. La mesure 84
la chiffre à **−26 %** sur l'attention de la passe (deux tokens par groupe : 4 lancements à 8 requêtes,
0,3065 ms par couche, contre 8 lancements à 4 requêtes, 0,2078), soit environ **−19 % sur la passe de
8 tokens**, donc sur le gain du décodage spéculatif. Les noyaux à 8 requêtes par lecture
(`attention_dec_8_128`) **existent déjà** : ce qui manque est l'adressage — les 8 requêtes d'un groupe
viendraient de 2 tokens au lieu d'une seule tête, ce qui change la lecture des requêtes, l'écriture des
sorties, et demande un masque, les deux tokens ne voyant pas le même nombre de positions.

**Ce qui est livré ici** (Gulliver 9.1.6, sans changement de comportement) : le témoin `GULLIVER_STEP_MAX`
et, plus utile, un **contrôle de justesse de la passe groupée** dans le banc, qui manquait — les logits
d'une passe de `draft` tokens sont comparés à ceux de `draft` passes d'un token sur le même contexte
(8 positions sur 8 d'accord sur le token le plus probable, logits à 0,13 à 0,22 %). Sans lui, la mesure
ci-dessus n'aurait rien valu : un tampon trop petit sur le chemin des prompts aurait donné des temps
plausibles et des résultats faux.

---

## Plan de la tuile — un groupe pour plusieurs tokens (seule piste restante)

### L'idée, et ce qui est déjà mesuré

Aujourd'hui, le groupe `(partie, tête de clés, token)` lit tout le cache de sa partie pour **un** token et
en sert ses `REP` têtes de requête. La tuile fait qu'un groupe serve `TOK` tokens : il lit le cache **une
fois** pour `REP × TOK` requêtes. La mesure 84 donne la courbe du coût à octets constants chez Qwen3-4B
(`REP` y joue exactement le rôle de `REP × TOK`) : 4 requêtes 0,2078 ms par couche, 8 requêtes 0,3065. Donc
`TOK = 2` remplace 8 lancements à 4 requêtes (1,662 ms par couche) par 4 lancements à 8 requêtes
(1,226 ms) : **−26 %**. Au-delà, les registres ferment la porte — 16 requêtes demanderaient 64 nombres
d'accumulateur par voie, et le changement 81 a mesuré ce que coûtent 64 nombres : 56 %.

### Ce que le pas touche, dans cet ordre

1. **La sonde d'abord** (`macos/metal-sonde/`), pour chiffrer ce que la mesure 84 ne contient **pas** :
   - le **masque** : le token `k` d'une passe voit `L + k` positions, donc un test par position et par
     token, là où un seul token n'a qu'une borne commune ;
   - l'**adressage croisé** des requêtes : les `REP × TOK` lignes de `qs` ne viennent plus d'une seule tête
     d'un seul token mais de `TOK` tokens, donc d'adresses séparées par `q_stride` ;
   - l'écriture des sorties, dispersée de la même façon.
   Un noyau `read_keys_tile<REP, HD, SGS, TOK>` ajoute ces trois coûts à `read_keys_full`. **Critère** : si
   le total dépasse **0,24 ms par couche** (contre 0,3065/2 = 0,153 attendu par requête-paire, et 0,2078
   aujourd'hui), la tuile ne gagne plus assez et le pas s'arrête là.
2. `gulliver/engine/metal_kernels.metal` : un paramètre de patron `TOK` à `attention_dec`, à 1 par défaut
   (le noyau d'aujourd'hui, inchangé au bit près), et les instances `TOK = 2` pour les couples
   `(REP, HD)` réellement utilisés — pas les onze, seulement ceux des modèles installés.
3. `gulliver/engine/metal_device.cpp` : les noms des nouveaux noyaux et le choix du noyau selon `TOK`.
4. `gulliver/engine/metal_device.h` et `.cpp` : `attention()` prend le nombre de tokens par groupe et
   divise la troisième dimension de la grille ; `attention_args` gagne `tok` ; `merge_attention` doit lire
   `partial` avec la **même** indexation — c'est le point où une erreur serait silencieuse.
5. `gulliver/engine/cpu_runtime_metal.cpp` : choisir `TOK = 2` quand la passe a au moins 2 tokens, et
   garder 1 sinon ; un témoin `GULLIVER_ATT_TOK` pour les mesures.

### Ce qui pourrait casser, et comment on le verra

- **L'indexation de `partial`** entre le noyau et `merge_attention` : une erreur y donne un résultat faux
  sans rien faire échouer. C'est le contrôle de justesse de la passe groupée (livré en 9.1.6) qui le voit,
  et il faut le lancer **à chaque pas** de ce chantier, pas à la fin.
- **Le masque**, qui doit être exact pour les deux tokens : un token qui verrait une position de trop
  lirait le futur. Le contrôle de justesse le verrait aussi, puisqu'il compare à des passes d'un token.
- **Les couches à fenêtre glissante**, dont la base de parties a déjà été corrigée en 9.1.3 : la tuile
  doit garder `base = max(0, length - window)` **par token**, donc deux bases quand les longueurs diffèrent.
  Gemma 3 est le modèle d'essai de ce point, et il ne se déduit pas de Qwen.
- **Une passe de 3, 5 ou 7 tokens** : la tuile laisse un groupe à moitié vide. Le noyau doit traiter un
  dernier groupe incomplet, et c'est le cas que les tests oublient le plus facilement : les brouillons
  acceptés partiellement produisent justement des passes de longueur quelconque.
- **Le chemin processeur**, qui ne change pas, mais dont le contrôle de justesse du démarrage compare les
  sorties : si le GPU change d'organisation, l'écart doit rester dans les mêmes bornes.

### Relecture 1 — ce qu'elle retire

L'idée d'instancier `TOK = 2` pour les onze couples `(REP, HD)` : seuls ceux des modèles installés sont
utiles, et chaque instance de plus allonge la compilation des noyaux au démarrage. Retirée aussi l'idée de
viser `TOK = 4` dans le même pas : la courbe de la mesure 84 dit que les registres s'y opposent, et un pas
qui tente deux choses à la fois ne dit pas laquelle a échoué.

### Relecture 2 — ce qu'elle ajoute

Trois manques, dont un grave. (a) Le cas d'une passe de **longueur impaire** (3, 5, 7 tokens) — c'est le cas
**normal** avec un brouillon partiellement accepté, et l'oublier donnerait un moteur qui marche sur le banc
et se trompe en usage réel. (b) Les **couches à fenêtre glissante**, qui ont deux bases quand les deux
tokens de la tuile ont des longueurs différentes. (c) Le fait que le contrôle de justesse doit tourner **à
chaque pas** et non à la fin, puisqu'il est le seul garde-fou contre une erreur d'indexation silencieuse.

### Relecture 3 — ce qu'elle change

Deux choses. L'**étape 1 devient bloquante** : la mesure 84 ne contient ni le masque, ni l'adressage croisé,
ni la dispersion des sorties, et c'est précisément ce genre d'écart entre l'instrument et le vrai travail
qui a coûté la soirée du 9 décembre ; on chiffre donc ces trois coûts dans la sonde **avant** de toucher au
moteur, avec un critère écrit d'avance. Et le `TOK = 1` par défaut n'est plus « une valeur par défaut » mais
une **exigence vérifiable** : le noyau à `TOK = 1` doit être identique au bit près à celui d'aujourd'hui, ce
qui se vérifie en comparant la perplexité **et** le temps avant tout autre changement — sans quoi une
régression sur le chemin ordinaire, qui sert à chaque mot écrit, passerait inaperçue derrière un gain sur un
chemin rare.


### Résultat de l'étape 1 : le critère est franchi, et mieux qu'estimé

Mesuré le 2026-12-09, charge 2,31, géométrie du moteur, volume égal dans les trois cas :

| Cas (Qwen3-4B, HD 128, REP 4) | ms par couche | Passe de 8 tokens |
|---|---|---|
| Référence : 4 requêtes, borne commune (le noyau d'aujourd'hui) | 0,2151 | 1,721 ms |
| + **masque par token**, **adressage croisé** des requêtes, **sorties dispersées** | 0,2043 | 1,634 (−5,0 %) |
| **La tuile : 8 requêtes pour une lecture** (2 tokens par groupe) | 0,3076 | **1,230 (−28,5 %)** |

**Les trois coûts que la mesure 84 ne contenait pas ne coûtent rien.** Le deuxième cas est même 5 % plus
rapide que la référence, ce qui tient au masque : il élague du travail que la borne commune faisait faire.
C'est dans le bruit, mais le signe compte — on craignait un surcoût, il n'y en a pas.

**Le critère** demandait moins de 0,24 ms par couche : la tuile tient 0,3076 pour **huit** requêtes, soit
0,1538 par paire, et le gain net sur une passe de 8 tokens est de **−28,5 %**, au-dessus des −26 % estimés.
**L'étape 1 est franchie**, et le chantier passe à l'étape 2, le noyau du moteur.

**Ce que cela vaudra dans le moteur, si la mesure se transporte** : l'attention d'une passe de 8 tokens
passe de 46,74 à environ 33,4 ms, et la passe de 63,6 à 50,3 ms, soit **−21 %** — donc autant sur le gain du
décodage spéculatif, qui vaut aujourd'hui +16 à +35 % selon le duo de modèles.

---

## Résultat de l'étape 2 : le moteur ne gagne rien, et dit pourquoi

Écrit, compilé, vérifié juste, mesuré, **puis retiré**. Mesuré le 2026-12-09, Qwen3-4B Q4_K_M, passes de
8 tokens, deux séries alternées (`GULLIVER_ATT_TOK=1` et `2`), temps du noyau d'attention lus dans le
profil GPU (les horloges des noyaux, insensibles à la charge de la machine) :

| Contexte | `TOK=1` (noyau d'aujourd'hui) | `TOK=2` (la tuile) | Écart |
|---|---|---|---|
| 2 048 | 6,254 et 6,254 ms | 6,470 et 6,474 ms | **+3,5 %** |
| 16 384 | 61,01 puis 57,78 ms | 60,81 puis 56,96 ms | **nul** (la dérive de la machine entre les deux séries, 5 %, dépasse l'écart entre les variantes) |

Justesse : `draft check` donne 8 positions sur 8 d'accord sur le token le plus probable dans les quatre
cas, logits à 0,1258 % — le noyau tuilé est juste. Ce n'est donc pas une erreur d'indexation : c'est un
gain qui n'existe pas.

### Pourquoi la sonde promettait −28,5 % et le moteur ne donne rien

Le calcul des octets tranche. Une passe de 8 tokens, 36 couches, 8 têtes KV, 128 de dimension, cache en
q8, deux tenseurs (K et V) :

| Cas | Octets lus par passe | Temps | Débit obtenu |
|---|---|---|---|
| `TOK=1`, contexte 16 384 | 9,66 Go | 57,8 ms | 167 Go/s |
| `TOK=2`, contexte 16 384 | 4,83 Go | 57,0 ms | **85 Go/s** |

La tuile **divise la lecture par deux et met le même temps**. Donc, à la passe groupée, l'attention de
Gulliver n'est pas limitée par la lecture du cache : elle est limitée par le calcul. Le plafond de lecture
de la puce (276 à 291 Go/s) n'est atteint ni dans un cas ni dans l'autre, et le noyau à `TOK=2`, qui fait
deux fois plus d'arithmétique par octet lu, tient le même temps : la lecture était déjà masquée.

La sonde, elle, mesurait un régime **limité par la mémoire** — une grille large balayant un volume qui ne
tient pas dans les caches —, où diviser les octets par deux paie plein pot. Le reproche de la mesure 80 est
corrigé (la géométrie du moteur est respectée depuis la mesure 82), mais il restait un second décalage, plus
fin : la bonne géométrie et le bon volume ne garantissent pas le **bon facteur limitant**.

### Ce que ce résultat ferme

Il explique d'un seul coup les trois refus de ce chantier, qui semblaient indépendants :

| Chantier | Octets économisés | Temps gagné |
|---|---|---|
| Cache d'attention en 4 bits | −47 % | −10,6 % |
| Chemin des prompts pour 8 tokens | (recopie le cache) | 1,64× plus lent |
| La tuile de 2 tokens | −50 % | **0 %** |

Aucune optimisation qui réduit les octets lus ne paie à la passe groupée. Le chantier « lire moins » est
clos ; ce qui reste, s'il reste quelque chose, est du côté « calculer moins » ou « occuper mieux ».

### Décision : retirer le code

Le code est juste et compile, mais il ne gagne rien. Le garder derrière `GULLIVER_ATT_TOK`, comme on garde
`GULLIVER_OLD_DECODE`, imposerait à **tout** futur changement de `attention_dec` — le noyau le plus chaud
du moteur — de rester correct pour un chemin qui ne sert pas : un coût de maintenance permanent contre un
gain nul. Les quatre fichiers sont donc revenus à leur état committé (`attention_args` sans `q_tokens`,
`attention_dec` sans paramètre `TOK`, les huit noyaux `_t2` retirés, `metal_device::attention` sans
argument `tok`), et la non-régression est vérifiée : 58,7 ms d'attention, aucun noyau `_t2` dans le profil,
justesse 8 sur 8.

Ce qui reste du travail : la mesure ci-dessus, le noyau `read_keys_tile` de la sonde (un instrument, pas du
code de production), et la structure exacte du code, décrite dans ce plan, si le facteur limitant changeait
un jour de puce.
