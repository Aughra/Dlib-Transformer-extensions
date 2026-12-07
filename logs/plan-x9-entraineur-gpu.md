# Plan de codage — X9 : l'entraîneur de l'atelier sur le GPU

Plan écrit le 2026-12-06, pendant que les deux entraînements de X1 occupaient le processeur (donc sans compiler :
tout ce qui suit vient de la lecture du code). Relu trois fois ; ce que chaque relecture a changé est dit à la fin.
Le plan n'a pas été envoyé en relecture à l'humain, comme le veut la règle « avancer sans s'arrêter ».

## Ce que la lecture du terrain établit

| Fait | Où |
|---|---|
| Tout le calcul de l'entraîneur passe par **une fonction**, `mm`, enveloppe de `cblas_sgemm` | `gulliver/atelier/eleve.cpp`, l. 65 (float) et 72 (double) |
| **30 appels** : 10 dans la passe avant, 20 dans la passe arrière | l. 303 à 502 |
| Trois combinaisons de transposition, 10 appels chacune : `(—, —)`, `(—, ᵀ)`, `(ᵀ, —)` ; jamais `(ᵀ, ᵀ)` | idem |
| Le GPU a déjà un `gemm` f32 et f16, par `MPSMatrixMultiplication` | `engine/metal_device.h` l. 138, `metal_device.swift` l. 372 |
| …mais ses transpositions sont **écrites en dur** : `transposeLeft: false, transposeRight: true` | `metal_device.swift` l. 384 |
| Le GPU peut **allouer** un tampon partagé et en donner l'adresse au processeur, ou **envelopper** des pages existantes sans copie | `metal_device.h` l. 77 et 86 ; `metal_device.swift` l. 281 et 292 |
| Le bloc du vocabulaire est trois gros produits : la projection à l'aller, ses deux gradients au retour | `eleve.cpp` l. 357, 427, 428 |
| Entre deux produits, du code processeur : normes RMS, SiLU, rotation des positions, softmax de l'attention, perte | partout dans `avant` et `arriere` |
| `verifier` calcule en `double` ; Metal n'a pas de `double` | `eleve.cpp` l. 72 |

## Étape 0 — mesurer où va le temps, avant d'écrire une ligne de Metal

Un calcul d'ordre de grandeur sur le dos d'une enveloppe donne au bloc du vocabulaire **environ un quart** du
travail arithmétique, pas la majorité : trois produits de `Rn × V × D` contre des couches qui, passe arrière
comprise, pèsent près de trois fois plus. Un quart, c'est un gain plafonné à ×1,35 même en rendant le vocabulaire
gratuit. Mais ces chiffres sont **estimés**, et un plan ne se fonde pas sur une estimation.

1. Instrumenter `mm` du chemin processeur : un compteur de temps et de FLOPs par site d'appel (le numéro de ligne
   suffit comme étiquette), affiché à la fin de l'entraînement derrière une variable d'environnement
   (`ATELIER_PROFIL=1`), sur le modèle de `ATELIER_ROWS` déjà en place chez le maître.
2. Faire un entraînement **court** (une dizaine de pas) sur une machine au repos, charge relevée.
3. Classer les 30 sites par temps. Trois cas, et le plan bifurque ici :
   - le vocabulaire domine (plus de la moitié) → étape 3 seule peut suffire ;
   - les couches dominent → il faut les étapes 4 et 5, et l'étape 3 n'est qu'un échauffement ;
   - les petits produits par tête d'attention pèsent → les grouper avant tout le reste.

Critère : un tableau des 30 sites, temps et part, dans ce fichier. Rien ne s'écrit en Metal avant lui.

### Comment instrumenter (plan de l'étape 0, relu trois fois)

- `mm` reçoit un paramètre par défaut `std::source_location` : les **30 appels ne changent pas d'un caractère**, et
  chaque site s'étiquette tout seul par sa ligne et le nom de sa fonction (`avant`, `arriere`). C++23 est le
  standard du projet depuis 7.13.1.
- Une table statique de taille fixe, indexée par la ligne modulo sa taille, de `std::atomic<uint64_t>` : les
  produits par tête d'attention sont appelés **depuis plusieurs fils** (`pour(H, …)`), donc des compteurs
  ordinaires seraient faux. On range les nanosecondes, le nombre d'appels, et `M · N · K` (les FLOPs se déduisent :
  deux opérations par terme).
- Tout est derrière un booléen statique lu une fois (`ATELIER_PROFIL=1`) : profil éteint, le coût est un test.
- À la fin de l'entraînement, un tableau **trié par temps décroissant** avec la part de chacun **et la part
  cumulée** : c'est la part cumulée qui dit où il devient inutile de porter davantage.

*Première relecture (suppression)* : retiré l'idée d'une table associative par chaîne de caractères, et celle de
calculer les FLOPs à la main à chaque site — `mm` connaît `M`, `N` et `K`, cela suffit.
*Deuxième relecture (ajout)* : les atomiques, après avoir vu que `pour(H, …)` appelle `mm` depuis plusieurs fils ;
et la distinction passe avant / passe arrière, gratuite puisque `source_location` donne le nom de la fonction.
*Troisième relecture (changement)* : le tableau de sortie donne la part **cumulée** et non seulement la part de
chacun ; et l'horloge n'est lue que si le profil est allumé, pour que la mesure ne se mesure pas elle-même.

## Ce que l'étape 0 a répondu (2026-12-06, Mac mini M5 Pro, charge 1,9 à 4,7, `nice -n 10`)

Dix pas d'entraînement, `ATELIER_PROFIL=1 ATELIER_PAS=10`, sur l'apprenti Granite 4.0 350M (D = 1024, F = 2048,
V = 100 352) et les 4 788 leçons. Les trente sites sont relevés ; en temps **mural** (les six sites de l'attention
tournent dans dix-huit fils, leur temps additionné valait 28,6 % alors qu'ils ne pèsent que 8,0 %) :

| Part du temps d'entraînement | |
|---|---|
| Les gros produits séquentiels (projections QKVO, MLP) | ~56,5 % |
| Le bloc du vocabulaire (projection et ses deux gradients) | 17,1 % |
| L'attention tête par tête, six sites | 8,0 % |
| Le reste : normes, SiLU, softmax, AdamW, lecture des leçons | 18,4 % |

Les gros produits tournent déjà à **1 400 à 2 100 GFLOP/s** sur le processeur : Accelerate exploite les
accélérateurs matriciels du M5. D'où une étape 0 bis, que le plan n'avait pas prévue : **le GPU fait-il mieux ?**
(`atelier_eleve gemm apprenti.gguf`, mesures alternées, formes lues dans le modèle)

| Forme | Processeur | GPU | Rapport |
|---|---|---|---|
| vocabulaire, 400 × 100 352 × 1024 | 2 472 GF/s | 4 604 GF/s | **×1,86** |
| MLP porte et montée, 400 × 2 048 × 1 024 | 1 785 | 3 297 | **×1,85** |
| MLP descente, 400 × 1 024 × 2 048 | 1 793 | 3 013 | **×1,68** |
| attention requêtes, 400 × 1 024 × 1 024 | 1 353 | 1 159 | ×0,86 |
| attention sortie, 400 × 1 024 × 1 024 | 1 373 | 1 123 | ×0,82 |

Deux conclusions, dont une mauvaise nouvelle qu'il vaut mieux connaître avant d'écrire mille lignes de Metal.

1. **Le GPU ne gagne que sur les matrices larges.** Il donne ×1,7 à ×1,9 dès qu'une dimension dépasse deux mille,
   et il **perd 15 à 20 %** sur les carrés de 1 024 — c'est-à-dire sur les quatre projections de l'attention. En
   mettant ces parts ensemble, le portage complet des produits vaut de l'ordre de **×1,25**, pas un facteur. X9
   reste à faire, mais ce n'est pas le chantier décisif qu'on croyait, et le dire maintenant évite de le vendre
   trop cher. Le vrai facteur, s'il existe, est ailleurs : la demi-précision sur le GPU (×2 de plus, mais la
   justesse de l'entraînement est alors à prouver), ou les 18,4 % qui ne sont pas des produits.
2. **Bonne nouvelle inattendue : aucun risque numérique.** Sur les cinq formes, le résultat du GPU est identique à
   celui d'Accelerate **au bit près** (écart relatif exactement 0, échelle des valeurs 0,13 à 0,18, vérifié deux
   fois et l'échelle affichée exprès pour qu'un zéro ne puisse pas cacher un résultat nul). Les tolérances prévues
   aux étapes suivantes se révèlent donc larges ; on les garde, car rien ne garantit que cela tienne sur toutes les
   formes, mais la dérive de calcul n'est pas le danger qu'on redoutait.

**Ordre revu en conséquence** : porter d'abord ce qui gagne (le bloc du vocabulaire, puis les deux produits du MLP),
laisser les quatre projections de l'attention sur le processeur — où elles sont plus rapides —, et mesurer après
chaque bloc. Le seuil de l'étape 3 n'est plus une taille à trouver : c'est « une dimension au-dessus de deux
mille », à confirmer.

## Étape 1 — généraliser le pont `gemm` aux trois transpositions

Petit changement, sans lequel les deux tiers des appels n'ont pas de chemin GPU.

- `gulliver_mtl_gemm` reçoit deux booléens de plus, `ta` et `tb`, passés à `MPSMatrixMultiplication`.
- Les descripteurs suivent : l'opérande gauche est `K × M` quand `ta`, `M × K` sinon ; le droit `N × K` quand `tb`,
  `K × N` sinon ; le résultat reste `M × N`. Les `rowBytes` restent les pas donnés par l'appelant.
- `metal_device::gemm` prend les deux drapeaux, par défaut `false, true` : **aucun appelant existant ne change**.
- Piège noté : MPS préfère des `rowBytes` multiples de 16 octets. Les dimensions du modèle sont des multiples de 4
  floats, donc ce devrait passer, mais les sous-vues par tête d'attention (pas `Dq`, départ `h · hd`) sont à
  regarder. Si MPS refuse ou rame, `MPSMatrixDescriptor.rowBytesFromColumns` donne le pas recommandé.

Critère : `tests/test_metal` reçoit trois produits de référence, un par transposition, comparés au BLAS du
processeur sur des matrices à dimensions non rondes (par exemple 37 × 53 × 91), écart relatif ≤ 10⁻⁵.

### Plan d'exécution de l'étape 1 (écrit le 2026-12-06, relu trois fois)

**Ce que touche le changement, fichier par fichier, dans cet ordre.**

1. **`gulliver/engine/metal_device.swift`**, `gulliverMtlGemm` (ligne 371). Deux paramètres de plus, `ta` et `tb`,
   placés **avant** `half` pour que l'ordre reste lisible, et répercutés à deux endroits :
   - `MPSMatrixMultiplication(... transposeLeft: ta, transposeRight: tb ...)` au lieu des `false, true` figés ;
   - les descripteurs, qui décrivent la matrice **telle qu'elle est en mémoire**, avant transposition : la gauche
     est `inner × rows` quand `ta`, `rows × inner` sinon ; la droite `cols × inner` quand `tb`, `inner × cols`
     sinon. Le résultat reste `rows × cols`. C'est le seul endroit où une erreur est possible, et elle se verrait
     immédiatement sur le test.
2. **`gulliver/engine/metal_device.cpp`** : la déclaration `extern "C"` (ligne 38) prend les deux `bool` ; `gemm`
   et `gemm_half` les transmettent.
3. **`gulliver/engine/metal_device.h`** : `gemm` et `gemm_half` reçoivent `bool ta = false, bool tb = true`, après
   `alpha` et `beta` qui ont déjà des valeurs par défaut. **Aucun appelant existant ne change** : les défauts
   reproduisent exactement le comportement d'aujourd'hui, `Y = alpha · X · W^T + beta · Y`.
4. **`gulliver/tests/test_metal.cpp`** : une fonction `test_gemm_transposes(metal_device&)`, bâtie comme
   `test_matvec_f32`, et son appel dans `main` juste après `test_matvec_f32`. Les **quatre** combinaisons de `ta`
   et `tb` — pas seulement les trois nouvelles : la quatrième est le chemin que le moteur emploie déjà, et la
   mesurer ici prouve que la généralisation ne l'a pas abîmé. Dimensions non rondes, `M = 37`, `N = 53`, `K = 91`,
   référence calculée en `double` sur le processeur, écart relatif rapporté à la somme des valeurs absolues,
   seuil 10⁻⁵, plus un contrôle que les colonnes au-delà de `N` ne sont pas touchées.

**Les pas des matrices.** MPS veut des `rowBytes` multiples de la taille de l'élément, et travaille mieux sur des
multiples de 16 octets. Le test prend donc des pas **décalés mais alignés** (colonnes + 4 flottants) : décalés pour
que le test attrape une confusion entre pas et nombre de colonnes, alignés pour ne pas échouer sur un sujet qui
n'est pas le sien. Les pas non alignés — ceux des sous-vues par tête d'attention, de pas `Dq` — ne sont **pas**
couverts ici : un refus de MPS est une assertion fatale, non rattrapable, qui ferait tomber tout le test. Ils seront
éprouvés à part, à la main, avant l'étape qui en a besoin ; le résultat sera noté ici.

**Ce qui se vérifie, et dans quel ordre.**

| Après | Commande | Ce qu'on attend |
|---|---|---|
| 1 à 3 | construction de Gulliver | aucune erreur, **aucun avertissement** |
| 4 | `build/macos-gulliver/tests/test_metal` | les quatre produits passent, écart ≤ 10⁻⁵ |
| 4 | le test complet | 0 échec : le moteur emploie `gemm` et `gemm_half` à chaque réponse |
| 4 | `perplexity_runtime … metal`, paquets de 8 | perplexité inchangée au chiffre près |

**Ce qui pourrait casser ailleurs.**

- Les appelants du moteur (`engine.cpp`) passent par les valeurs par défaut : le risque n'est pas qu'ils changent
  de résultat, mais qu'une erreur dans les descripteurs ne se voie que sur les transpositions neuves, jamais
  employées en production tant que l'étape 3 n'est pas faite. D'où la quatrième combinaison dans le test, et la
  perplexité en contrôle.
- Le pont C++/Swift est une frontière `@_cdecl` sans vérification de types : un paramètre ajouté au mauvais rang
  compilerait des deux côtés et donnerait n'importe quoi. Les deux `bool` sont donc ajoutés **au même rang** dans
  les trois fichiers, et le test le prouve.
- **Version** : `patch`. Rien de visible pour l'utilisateur, aucune route, aucun réglage — une capacité interne
  préparatoire. (Choix de l'agent ; l'étape 0 était `minor` parce qu'elle ajoutait la commande `gemm`.)

---

**Première relecture — ce qu'elle a supprimé.** Le plan prévoyait de tester les pas non alignés dans la foulée,
pour savoir tout de suite si les sous-vues par tête passeraient. Supprimé : un `rowBytes` que MPS refuse déclenche
une assertion fatale, qui emporterait les quatre-vingts contrôles de `test_metal` au lieu d'en signaler un. La
question est réelle, mais elle s'éprouve à la main, pas dans le test de non-régression.

**Deuxième relecture — ce qu'elle a ajouté.** La quatrième combinaison, `false, true`, que j'avais écartée comme
« déjà couverte ailleurs » : c'est précisément le chemin de production, et une généralisation qui le casserait ne
se verrait sinon qu'à la perplexité, bien plus tard et bien plus difficilement. Ajoutés aussi le contrôle des
colonnes au-delà de `N` — une erreur de pas écrit hors zone sans fausser le résultat lu — et la ligne « perplexité
inchangée », parce que `test_metal` seul ne prouve pas que le moteur entier n'a pas bougé.

**Troisième relecture — ce qu'elle a changé.** La place des deux drapeaux dans la signature : je les mettais en
dernier, après `half`, par facilité d'écriture côté Swift. Ils passent **avant** `half`, parce que `half` décrit le
type des données et `ta`/`tb` la forme du produit : grouper ce qui va ensemble rend une erreur de rang moins
probable sur une frontière `@_cdecl` qui ne vérifie rien. Changée aussi la description des descripteurs, que
j'avais écrite « la gauche est `M × K` quand `ta` » — c'est l'inverse : le descripteur décrit la mémoire **avant**
transposition, donc `K × M`. L'erreur était dans le plan ; elle aurait été dans le code.

## Étape 2 — les tampons : un allocateur, pas des copies

C'est le point qui décide du gain. Les poids, leurs gradients, les deux moments d'AdamW et les activations de
l'entraîneur vivent aujourd'hui dans des `std::vector<float>`. Copier tout cela vers le GPU à chaque produit
annulerait tout.

La mémoire du Mac est unifiée, et `metal_device::allocate` rend un tampon dont `contents()` est une adresse
processeur ordinaire. Donc :

- un petit allocateur de l'atelier, `tampon<float>`, qui prend sa mémoire au GPU et s'utilise comme un tableau de
  `float` côté processeur (`data()`, `size()`) **et** comme un `metal_view` côté GPU ;
- `poids<float>`, `gradients` et les états d'AdamW passent à ce type ; le chemin processeur continue de lire et
  d'écrire exactement les mêmes octets, sans un `#ifdef`, et reste le juge ;
- quand le GPU est absent (ou `ATELIER_GPU=0`), l'allocateur rend de la mémoire ordinaire : le programme tourne
  comme avant.

Critère : avec l'allocateur en place mais **aucun** produit porté, un entraînement court donne la même perte et le
même accord qu'avant, au chiffre près, et la même vitesse à 2 % près.

### Plan d'exécution de l'étape 2 (écrit le 2026-12-07, relu trois fois)

**Le choix de fond : allouer, ou envelopper ?** Metal sait faire les deux. `allocate` rend un tampon neuf dont
`contents()` est une adresse processeur ordinaire ; `wrap` enveloppe sans copie les pages d'une mémoire qui existe
déjà — celle d'un `std::vector`, par exemple. Envelopper serait le plus petit changement : `poids::all` resterait un
`std::vector<float>`, et le critère de vitesse serait vrai d'avance, puisque la mémoire ne changerait pas. Écarté
pour deux raisons. `makeBuffer(bytesNoCopy:)` exige une adresse alignée sur la page : c'est vrai d'un `malloc` de
1,4 Go, qui passe par `mmap`, mais pas garanti pour les tableaux plus petits — une hypothèse qu'aucune compilation
ne vérifie. Et surtout l'étape 3 a besoin de tampons **réutilisés d'une leçon à l'autre** (risque 3) : un allocateur
sait le faire, une enveloppe posée sur un vecteur qui se réalloue, non. `wrap` reste le plan B si la mesure condamne
la mémoire du GPU.

**Ce que touche le changement, fichier par fichier, dans cet ordre.**

0. **Relever les références, avant d'écrire une ligne.** `atelier_eleve verifier` (0,5 s) et un entraînement de dix
   pas sur l'apprenti Granite 4.0 350M et les 4 788 leçons de `lecons-dist-mixtes.bin`, lambda 1, lot 16 — la
   configuration du relevé de l'étape 0. Le tirage de l'entraînement est déterministe (`std::mt19937 rng(1234)`),
   donc la perte, l'accord et la norme des gradients de chaque pas doivent se retrouver **chiffre pour chiffre**
   après le changement ; sans ce relevé, le critère « même perte » n'aurait rien à comparer. Sorties gardées dans
   `build/x9/ref-verifier.log` et `build/x9/ref-10pas-A.log`.
1. **`gulliver/atelier/tampon.h`** (fichier neuf). Deux choses, et rien d'autre :
   - `atelier::gpu_atelier()` : le GPU de l'atelier, ouvert **une seule fois**, à la première demande ; `null` quand
     la machine n'en a pas ou quand `ATELIER_GPU=0`. Paresseux parce que `metal_device::open` compile les noyaux :
     `atelier_eleve verifier`, qui calcule en `double`, ne doit pas payer cela.
   - `template <typename T> class tampon` : un tableau de `T` qui prend sa mémoire au GPU quand `T` est `float` et
     qu'un GPU répond, et de la mémoire ordinaire sinon. Interface réduite à ce que `poids::all` emploie
     aujourd'hui : `assign(n, v)`, `size()`, `data()`, `operator[]`, `begin()`, `end()` — plus `sur_gpu()` et
     `vue(i)`, l'opérande GPU qui commence à l'élément `i`.
2. **`gulliver/atelier/eleve.cpp`** : `#include "tampon.h"`, et `poids<R>::all` passe de `std::vector<R>` à
   `atelier::tampon<R>`. C'est tout : les quinze endroits qui lisent `all` (l. 835, 879, 890-899, 926-963,
   1196-1237) sont écrits avec `data()`, `size()`, `operator[]`, `begin()`, `end()` et une boucle `for` par
   intervalle — l'interface a été dessinée pour qu'aucun d'eux ne change d'un caractère.
3. **`gulliver/tests/test_atelier_tampon.cpp`** (fichier neuf), sa cible dans `gulliver/CMakeLists.txt` sur le
   modèle de `test_metal` (il lie `metal_device.cpp` et le pont Swift), et **deux** étapes dans
   `gulliver/tools/test_macos.sh` : une par défaut, une avec `ATELIER_GPU=0`, parce que la variable est lue une
   seule fois par exécution et que les deux chemins doivent être éprouvés.
4. **Version, notes de version, journal, reprise, et ce plan**, qui reçoit le résultat de la mesure.

**La conception de `tampon<T>`, et les trois pièges qu'elle évite.**

| Décision | Pourquoi |
|---|---|
| Le `metal_buffer` est tenu par un `std::shared_ptr` | `metal_view` garde l'**adresse** du `metal_buffer`, pas sa valeur. Un `tampon` déplacé changerait cette adresse et laisserait des vues pendantes ; le pointeur partagé la fixe une fois pour toutes. |
| Déplaçable, **non copiable** | `charger()` renvoie un `poids<float>` par valeur : le déplacement suffit. Une copie de 1,4 Go par mégarde est un bug, et le compilateur la refuse au lieu de la rendre lente. |
| `vue(i)` fabriquée à la demande, jamais gardée | Une vue gardée dans l'objet devrait être refaite à chaque déplacement ; fabriquée à l'appel, elle est juste par construction. Elle ne doit pas survivre à son tampon : c'est la règle de `metal_view` partout dans le moteur. |
| Pas de seuil de taille à l'allocation | `poids::all` est un seul grand tableau ; un seuil ne servirait à rien aujourd'hui et créerait à l'étape 3 la surprise d'un tampon sans vue. Le seuil de l'étape 3 porte sur la taille du **produit** (`M·N·K`), pas sur celle de l'allocation. |
| `assign(n, 0)` n'écrit rien sur un tampon neuf du GPU | `makeBuffer` rend des pages vierges, donc déjà à zéro, alors que `std::vector::assign` fait un `memset` de 1,4 Go. Écrire ces zéros serait payer deux fois ce que le système a déjà fait. |
| Repli annoncé, jamais silencieux | GPU absent ou allocation refusée (plus de `max_buffer_bytes()`) : mémoire ordinaire, et un message **une seule fois**. Un repli muet ferait disparaître tout le gain du chantier sans que rien ne le dise. |

**La mesure : le témoin est dans le même binaire.** `ATELIER_GPU=0` donne exactement le chemin d'avant — un
`std::vector`, son `memset`, sa mémoire. L'alternance A (mémoire ordinaire) / B (mémoire du GPU) / A / B se fait
donc avec **un seul programme**, dans la même séance, à la même compilation : la seule chose qui diffère est la
provenance des octets, et c'est précisément ce qu'on veut mesurer. Garder l'ancien binaire pour comparer aurait
mêlé à la mesure tout ce que la recompilation change par ailleurs.

**Ce qui se vérifie, et dans quel ordre.**

| Après | Commande | Ce qu'on attend |
|---|---|---|
| 1 à 2 | construction de Gulliver | aucune erreur, **aucun avertissement** |
| 3 | `build/macos-gulliver/tests/test_atelier_tampon` | `all checks passed`, et le tampon annoncé sur le GPU |
| 3 | `ATELIER_GPU=0 … test_atelier_tampon` | `all checks passed`, et le tampon annoncé en mémoire ordinaire |
| 2 | `atelier_eleve verifier` | les trois écarts de `ref-verifier.log`, à l'identique (le chemin `double` ne bouge pas) |
| 2 | `ATELIER_PAS=10 atelier_eleve instruire …` | perte, accord et norme des gradients des dix pas **chiffre pour chiffre** comme `ref-10pas-A.log` |
| 2 | la même commande, alternée `ATELIER_GPU=0` / défaut / 0 / défaut | temps par pas à **2 %** près |
| 3 | le test complet (`test_macos_copie.sh`) | 0 échec |

Le test unitaire passe **avant** la mesure : si la vue était fausse, la mesure chronométrerait un programme qui
donne de faux résultats, et la séance serait perdue.

**Ce qui pourrait casser ailleurs.**

- `poids<R>` devient non copiable, puisqu'un de ses membres l'est. Si un endroit du code la copiait, la compilation
  le dira — et ce sera une bonne nouvelle : une copie de poids est toujours une erreur ici.
- `atelier_eleve verifier` emploie `poids<double>` : `tampon<double>` ne demande jamais le GPU (Metal n'a pas de
  `double`), donc ce juge de dernier recours reste au bit près ce qu'il était. C'est la ligne la plus importante du
  tableau de vérification.
- `std::fill(d.all.begin(), d.all.end(), 0.0f)` à chaque pas : des `T*` comme itérateurs, donc le même `memset`
  qu'avec un vecteur. Rien ne change, ni en justesse ni en vitesse.
- La boucle d'AdamW parcourt quatre tableaux de 1,4 Go par pas. C'est de la bande passante pure, et c'est là qu'une
  mémoire Metal plus lente que `malloc` se verrait. Le critère des 2 % est écrit pour cela ; s'il tombe, le plan B
  est `wrap`, et je le dirai au lieu de garder le changement.
- L'offset d'une vue : `vue(i)` vaut `i · 4` octets, et MPS n'accepte pas n'importe quel offset. Les décalages des
  poids sont des multiples de `D` flottants (4 Kio sur l'apprenti), donc largement alignés ; le test éprouve
  néanmoins un offset non nul exprès.
- **Version** : `minor`. Pas une correction : un réglage nouveau (`ATELIER_GPU`) et un programme de test de plus
  dans le test complet. (Choix de l'agent.)

---

**Première relecture — ce qu'elle a supprimé.** Trois choses. Un seuil de taille sous lequel l'allocateur aurait
rendu de la mémoire ordinaire : inutile ici, et source de surprise plus tard. Le portage des **activations**
(`x_`, `z_`, les `garde` de chaque couche) dans cette étape : elles sont allouées par leçon, et des allocations
Metal par leçon coûteraient plus que tout ce que l'étape 3 peut gagner — le critère des 2 % tomberait pour une
raison qui n'a rien à voir avec la mémoire unifiée. Elles passeront à l'étape 3, avec réutilisation. Et `resize()`
dans l'interface du tampon : personne n'en a besoin, `poids::all` est dimensionné une fois par `disposer`.

**Deuxième relecture — ce qu'elle a ajouté.** L'étape 0, le relevé des références avant de toucher au code : sans
la perte et l'accord des dix premiers pas d'aujourd'hui, « même perte au chiffre près » ne compare rien. Le témoin
`ATELIER_GPU=0` comme méthode de mesure, qui met A et B dans le même binaire. Et, dans le test, le contrôle de la
**vue** : un `gemm` lu depuis la mémoire du tampon, comparé au BLAS. Sans lui, le test prouverait que `tampon` est
un tableau, pas qu'il est un opérande du GPU — c'est-à-dire la seule chose qui compte.

**Troisième relecture — ce qu'elle a changé.** L'ordre : le test unitaire était en dernier, après la mesure ; il
passe avant, pour ne pas chronométrer un programme faux. Le critère de justesse, qui disait « la même perte
qu'avant » : il dit maintenant « perte, accord et norme des gradients, chiffre pour chiffre », ce qui est
atteignable puisque le tirage est déterministe, et ce qui fait voir une dérive dès le premier pas au lieu du
dixième. Et `assign` : le plan gardait l'appel tel quel, ce qui aurait fait écrire 1,4 Go de zéros sur une mémoire
que le système rend déjà vierge — le cas `v == 0` sur un tampon neuf est maintenant explicite dans la conception.

## Ce que l'étape 2 a donné (2026-12-07, Mac mini M5 Pro)

Dix pas d'entraînement sur l'apprenti Granite 4.0 350M et les 4 788 leçons, lot 16, lambda 1 — la configuration du
relevé de l'étape 0 —, en mesures alternées A (mémoire ordinaire, `ATELIER_GPU=0`) / B (mémoire du GPU) dans la
même séance et avec le même binaire.

**Justesse : identique, chiffre pour chiffre.** Au dixième pas, les huit exécutions et la référence d'avant le
changement donnent la même perte (1,7901), le même accord (60,80 %) et la même norme de gradients (7,836). Le
chemin `double` de `atelier_eleve verifier` est lui aussi inchangé (6,97·10⁻⁷, 1,1·10⁻⁵, 1,26·10⁻¹²). C'était
attendu — le processeur écrit les mêmes octets, où qu'ils soient — mais c'est le genre d'évidence qui se vérifie.

**Vitesse : aucune différence mesurable.** Quatre tours alternés, huit exécutions, charge relevée de 2,3 à 4,6 :

| Tour | A, mémoire ordinaire | B, mémoire du GPU |
|---|---|---|
| 1 | 143 s, 543 tokens/s | 144 s, 540 tokens/s |
| 2 | 143 s, 547 tokens/s | 145 s, 531 tokens/s |
| 3 | 144 s, 541 tokens/s | 143 s, 540 tokens/s |
| 4 | 145 s, 534 tokens/s | 143 s, 541 tokens/s |
| **Moyenne** | **143,75 s, 541 tokens/s** | **143,75 s, 538 tokens/s** |

Le temps total est le même au dixième de seconde près, et l'écart sur les tokens/s (0,6 %) est plus petit que la
dispersion de A sur lui-même (534 à 547, soit ±1,2 %). Prendre la mémoire au GPU ne coûte donc **rien** au chemin
processeur : la mémoire du Mac est bien une seule mémoire, et le `storageModeShared` ne la ralentit pas pour le
processeur qui la lit.

Les **deux premiers tours**, pris seuls, disaient le contraire : −1,7 % sur les tokens/s, les deux B plus lents que
les deux A sans chevauchement. J'ai écrit ici qu'il y avait un coût de 1,5 % « réel et assumé » avant de lancer les
deux tours suivants, qui l'ont démenti (+0,1 %). Quatre mesures alternées, c'est le minimum que demande la règle du
projet ; sur un écart de l'ordre du pourcent, ce minimum ne suffit pas, et il faut doubler avant de conclure.

**Ce que le test unitaire a prouvé.** `test_atelier_tampon` : un produit de matrices encodé par MPS sur trois
tampons de l'atelier, avec un décalage de quatre lignes dans celui du résultat, donne le même résultat que le BLAS
du processeur — écart relatif **exactement 0** (échelle 2,681), comme à l'étape 0 bis. Et `ATELIER_GPU=0` passe les
mêmes contrôles en mémoire ordinaire, la vue du GPU exceptée.

**Ce qui n'est pas couvert.** Les activations (`x_`, `z_`, les `garde` de chaque couche) restent des
`std::vector` : elles sont allouées par leçon, et des allocations Metal par leçon coûteraient plus que ce que
l'étape 3 gagnera. Elles passeront au tampon à l'étape 3, avec réutilisation d'une leçon à l'autre.

## Étape 3 — le premier bloc porté : le vocabulaire

Trois produits énormes qui se suivent, séparés par le seul calcul de la perte. On les porte ensemble, pas un par un :
une synchronisation pour les trois, au lieu d'une par produit.

- `avant` : la projection (l. 357) sur le GPU ; `finish()` ; la perte reste sur le processeur (elle lit `z_`, que le
  GPU vient d'écrire dans la mémoire partagée).
- `arriere` : les deux gradients (l. 427, 428) sur le GPU, encodés à la suite, un seul `finish()`.
- Un seuil : au-dessous de `M · N · K` à fixer par la mesure, `mm` reste sur le processeur — l'encodage d'un produit
  coûte des dizaines de microsecondes, qu'un petit produit ne rentabilise pas.

Critère : perte et accord d'un entraînement court identiques au chemin processeur à 10⁻⁴ près (l'ordre des additions
change, pas le calcul) ; temps par pas mesuré **en alternance** processeur / GPU dans la même séance.

### Plan d'exécution de l'étape 3 (écrit le 2026-12-07, relu trois fois)

**Ce que l'étape peut rapporter, dit d'avance.** Le bloc du vocabulaire pèse 17,1 % du temps d'entraînement
(relevé de l'étape 0) et le GPU y va 1,86 fois plus vite (étape 0 bis) : le gain plafonne donc à
17,1 × (1 − 1/1,86) ≈ **7,9 %** du temps total, moins le coût des synchronisations. C'est modeste et c'est normal
— l'étape 0 avait déjà corrigé l'idée que ce bloc était l'essentiel du travail. Annoncer la borne maintenant évite
de présenter 6 % comme une déception ou comme un succès.

**Les trois produits, tels qu'ils sont écrits.**

| Où | Produit | Opérandes |
|---|---|---|
| `avant`, l. 485 | `z_[Rn × V] = ls · sel[Rn × D] · E[V × D]ᵀ` | `sel` local, `E` dans `w.all` (tampon), `z_` membre |
| `arriere`, l. 555 | `dE[V × D] += ls · z_[Rn × V]ᵀ · sel[Rn × D]` | `z_`, `sel`, `dE` dans `d.all` (tampon) |
| `arriere`, l. 556 | `dsel[Rn × D] = ls · z_[Rn × V] · E[V × D]` | `z_`, `E`, `dsel` local |

Les poids et les gradients sont déjà des tampons depuis l'étape 2 ; il manque `sel`, `z_` et `dsel`. Entre le
premier produit et les deux autres, `perte()` lit et réécrit `z_` sur le processeur : une synchronisation y est
inévitable, et c'est pour cela que les deux produits de la passe arrière sont encodés **ensemble**.

**Le découpage en trois sous-étapes, chacune compilée, testée, commitée.** Un portage en un seul commit serait
irrattrapable quand il se trompe, et surtout les deux premières sous-étapes ne touchent pas du tout au GPU : si
un chiffre bouge là, le GPU n'y est pour rien, et c'est une information précieuse.

**3a — réutiliser le `calcul` d'une leçon à l'autre.** Aujourd'hui `instruire` construit un `calcul<float>` neuf
par leçon (l. 1212), donc tous ses tableaux sont réalloués seize fois par pas. Des allocations Metal par leçon
coûteraient plus que ce que l'étape gagne ; il faut donc d'abord sortir le `calcul` de la boucle. Ce n'est pas un
pari : `evaluer` (l. 811) enchaîne déjà toutes ses leçons sur un seul `calcul`, et ses résultats sont justes — mais
`evaluer` ne fait que des passes avant, et la passe arrière n'a jamais été enchaînée. D'où le critère.
*Critère* : perte, accord et norme des gradients des dix premiers pas **chiffre pour chiffre** comme
`build/x9/ref-10pas-A.log`. Un écart signifierait qu'un tableau de `calcul` est lu avant d'être écrit : il faudrait
le trouver, pas le contourner.

**3b — `sel`, `z_` et `dsel` en tampons réutilisés.** `z_` est déjà un membre ; `sel` et `dsel` deviennent les
membres `sel_` et `dsel_`. Les trois passent à `atelier::tampon<R>`, qui gagne pour l'occasion une méthode
`dimensionner(n)` : elle n'alloue que si `n` dépasse la capacité déjà obtenue, et ne touche pas aux valeurs. Sans
elle, chaque leçon réallouerait les 160 Mo de `z_` (400 × 100 352 flottants). `assign(n, v)` garde son rôle
distinct — dimensionner **et** remplir.
*Critère* : les mêmes dix pas, chiffre pour chiffre, **et** le temps par pas comparé au binaire de l'étape 2 mis
de côté (`build/x9/atelier_eleve-8.7.0`) : à ce point aucun produit n'est porté, donc le témoin `ATELIER_GPU=0` ne
compare rien, et la seule différence possible vient des allocations évitées.

**3c et 3d — les produits sur le GPU, la passe avant puis la passe arrière.** Un seul endroit décide : une fonction de `calcul` qui tente le GPU et
renvoie `false` quand elle ne peut pas, auquel cas `mm` fait le travail comme avant. Elle ne tente rien si l'un
des opérandes n'a pas de vue, si le GPU est absent, ou si `M · N · K` est sous un seuil — l'encodage d'un produit
coûte des dizaines de microsecondes, qu'un petit produit ne rentabilise pas. Le seuil se règle par
`ATELIER_GPU_MIN` et sa valeur par défaut sort de la mesure, pas d'une intuition.
- **3c**, `avant` : le produit du vocabulaire encodé, puis `finish()` — la perte lit `z_` juste après. C'est la
  forme `(—, ᵀ)`, celle que l'étape 1 et le moteur ont déjà éprouvée, donc la plus sûre des trois ; et **3c seule
  peut être plus lente** que le processeur, puisqu'elle ajoute une synchronisation sans en retirer aucune.
- **3d**, `arriere` : les deux produits encodés à la suite, **un seul** `finish()` avant de rendre la main,
  puisque la boucle d'AdamW lira `d.all` sur le processeur. Formes neuves, dont celle à 100 352 lignes. Le gain de
  l'étape 3 ne se juge qu'ici.
- `poids<R>` gagne `vue(off)`, qui donne `all.vue(off)` : les produits ont besoin des vues de `E` et de `dE`, pas
  de leurs pointeurs.
*Critère* : perte et accord des dix pas à 10⁻⁴ près du chemin processeur — le GPU n'additionne pas dans le même
ordre, donc l'égalité exacte n'est pas exigible ici, contrairement à 3a et 3b ; l'écart **réel** est relevé et dit,
l'étape 0 bis ayant montré les deux identiques au bit près sur ces formes. `atelier_eleve verifier` inchangé (il
calcule en `double`, jamais sur le GPU) et `atelier_eleve comparer` donnant le même écart qu'avant contre le moteur
de Gulliver, qui est le juge le plus direct de ce bloc. Et le temps par pas en alternance `ATELIER_GPU=0` / défaut,
quatre tours au moins.

**Les pas des matrices, vérifiés avant d'écrire le code.** MPS veut des `rowBytes` multiples de 16 octets.
`z_` a pour pas `V` = 100 352 flottants (401 408 octets, multiple de 16) ; `sel`, `dsel`, `E` et `dE` ont pour pas
`D` = 1 024 flottants (4 096 octets). Tous alignés, et les décalages des vues (`w.E` vaut 0, `d.E` vaut 0) le sont
aussi. Les pas non alignés que l'étape 1 a laissés de côté ne concernent donc pas cette étape.

**Ce qui pourrait casser ailleurs.**

- `calcul` sorti de la boucle garde ses tableaux d'une leçon à l'autre. Tout tableau que la passe avant **lit**
  avant de l'écrire donnerait un résultat faux, et la sous-étape 3a est là pour l'attraper. Les suspects sont les
  `resize()` (qui ne remettent rien à zéro) dont le code suppose du zéro — `G.P` est un `assign(0)` explicite,
  `dxf` et `dx` sont locaux à `arriere` et mis à zéro, les autres sont écrits en entier.
- `evaluer` est appelé **pendant** l'entraînement (validation tous les 50 pas) avec son propre `calcul` : deux
  `calcul` vivants en même temps, donc deux fois les tampons. Sur l'apprenti 350M, `z_` fait 160 Mo : sans
  conséquence, mais à savoir si un modèle plus grand arrive.
- `MPSMatrixMultiplication` avec `resultRows` = 100 352 (le produit de `dE`) : une dimension bien plus grande que
  tout ce que le moteur lui donne aujourd'hui. Si MPS la refuse, le repli `mm` existe déjà, et c'est le seuil qui
  devient un plafond. À éprouver d'abord dans `test_atelier_tampon`, pas dans un entraînement de deux minutes.
- La perte est calculée sur le processeur juste après un produit du GPU : sans `finish()`, elle lirait des octets
  à moitié écrits. C'est l'erreur la plus facile à commettre ici ; elle se verrait comme une perte qui saute d'une
  exécution à l'autre, non reproductible.
- **Version** : `minor` à la fin de 3d (le premier calcul d'entraînement porté sur le GPU, et un réglage nouveau,
  `ATELIER_GPU_MIN`) ; 3a, 3b et 3c sont des `patch`.

---

**Première relecture — ce qu'elle a supprimé.** Trois choses. Le portage de la copie `sel ← xf_` (un `copy_n` par
ligne) par un noyau de rassemblement : 400 × 1 024 flottants, 1,6 Mo, rien du tout devant les 160 Mo du produit —
un noyau écrit pour rien. Un seuil réglable **par forme** de produit : un seul seuil sur `M · N · K` suffit, et
régler trois seuils sans mesure serait de la décoration. Et surtout la mesure alternée de la sous-étape 3b, qui
n'avait aucun sens : à ce point aucun produit n'est porté, donc `ATELIER_GPU=0` et le défaut font exactement la
même chose, et le témoin ne compare rien. Ce qu'il faut comparer, c'est le **binaire de l'étape 2**, mis de côté
avant de rien changer (`build/x9/atelier_eleve-8.7.0`) ; la mesure se fait une fois, à la fin de 3b, contre lui.

**Deuxième relecture — ce qu'elle a ajouté.** Quatre choses. Un contrôle de la grande dimension dans
`test_atelier_tampon` avant tout entraînement : le produit de `dE` demande à MPS un résultat de 100 352 lignes,
bien plus que tout ce que le moteur lui donne, et un refus doit se découvrir en une seconde de test, pas au bout de
deux minutes d'entraînement. Le test l'éprouve sur une forme de même nature mais petite (résultat 100 352 × 64,
25 Mo). `atelier_eleve comparer` dans les critères de 3c : il compare les logits de l'élève à ceux du moteur de
Gulliver, c'est-à-dire **exactement** la sortie du bloc qu'on porte — le meilleur juge disponible, et je l'avais
oublié. Le relevé de `max_buffer_bytes()` et `working_set_bytes()` avant de commencer, puisque l'étape fait vivre
deux `calcul` à la fois pendant la validation. Et la copie du binaire de l'étape 2, sans laquelle 3a et 3b
n'auraient pas de point de comparaison.

**Troisième relecture — ce qu'elle a changé.** Le découpage : 3c portait les trois produits d'un coup ; il se
coupe en **3c** (le produit de la passe avant, forme `(—, ᵀ)`, celle que l'étape 1 et le moteur ont déjà éprouvée)
et **3d** (les deux produits de la passe arrière, formes neuves, dont celle à 100 352 lignes). Si un chiffre
bouge, on saura lequel des trois produits en est la cause — ce qu'un commit unique rendrait impossible. Avec une
conséquence qu'il faut dire franchement : **3c seule peut être plus lente que le processeur**, parce qu'elle ajoute
une synchronisation sans en retirer aucune ; ce n'est pas une raison de l'abandonner, c'est une étape de
vérification, et le gain ne se juge qu'à la fin de 3d. Changée aussi la tolérance de 3c et 3d : elle reste à 10⁻⁴,
mais l'écart **réel** sera relevé et dit, parce que l'étape 0 bis a montré le GPU et Accelerate identiques au bit
près sur ces formes — si l'écart est nul, c'est une information, et une tolérance large ne doit pas servir à
cacher qu'on ne l'a pas regardé.

## Ce que l'étape 3 a donné (2026-12-07, Mac mini M5 Pro)

Le bloc du vocabulaire est entièrement porté, en quatre sous-étapes commitées séparément. Toutes les mesures sont
alternées sur **le même binaire** (`ATELIER_GPU=0` contre le défaut), dix pas d'entraînement sur l'apprenti
Granite 4.0 350M et les 4 788 leçons, lots de 16, lambda 1.

| Sous-étape | Processeur | GPU | Gain |
|---|---|---|---|
| **3a** — un seul jeu de tableaux de travail (8.7.1) | 547 tokens/s, 142 s | 576, 136 s | **+5,3 %** (contre le binaire de 8.7.0) |
| **3b** — `z_`, `sel_`, `dsel_` en tampons réemployés (8.7.2) | 570, 137,5 s | 578, 136 s | neutre |
| **3c** — la projection de l'aller sur le GPU (8.7.3) | 566, 138 s | 581, 134 s | +2,7 % |
| **3d** — plus les deux gradients du retour (8.8.0) | 574, 137 s | **640, 124,5 s** | **+11,4 %** |

**Bout en bout : 547 → 640 tokens/s, +17 %**, dont 5,3 % sans une ligne de Metal. C'est plus que le plafond annoncé
(7,9 % : un bloc de 17,1 % du temps porté à ×1,86), pour deux raisons qu'il vaut mieux dire que laisser croire à un
miracle : deux produits dans un même envoi amortissent mieux leur préparation qu'un produit seul, et les 5,3 % de
3a ne venaient pas du bloc mais du chemin processeur lui-même.

**Justesse, à chaque sous-étape** : perte, accord et norme des gradients des dix premiers pas **identiques chiffre
pour chiffre** — pas « à la tolérance de 10⁻⁴ » que le plan autorisait pour 3c et 3d. `atelier_eleve verifier`
inchangé (6,97·10⁻⁷, 1,1·10⁻⁵, 1,26·10⁻¹²), et `atelier_eleve comparer`, qui juge directement ce bloc contre le
moteur de Gulliver, donne 0,03403 des deux côtés avec le même token le plus probable aux 24 positions. Test complet
`test_macos_copie.sh` : 0 échec sur 138 étapes.

**Les deux prévisions du plan que la mesure a démenties.** Que la projection de l'aller, seule, pourrait être plus
lente : elle gagne 2,7 %, le produit étant assez gros pour payer son attente à lui seul. Et, à l'étape 2, qu'un
coût de 1,5 % était « réel et assumé » après deux tours : les deux suivants l'ont réduit à rien.

**Ce qui reste du bloc, et ne sera pas porté** : la copie `sel ← xf_` (1,6 Mo par leçon) et le calcul de la perte,
qui lit `z_` sur le processeur et impose l'attente du milieu. Les porter demanderait un noyau de rassemblement et
un softmax arrière en Metal pour un gain de l'ordre du bruit.

**Une limite à savoir avant l'étape 4** : le relevé `ATELIER_PROFIL` chronomètre `mm` et ne voit donc plus les
produits passés au GPU. Pour choisir finement les prochains produits à porter, il faudra l'étendre au chemin GPU,
ou se contenter de juger en tokens/s avec le témoin `ATELIER_GPU=0`, ce qui a suffi ici.

## Ce que le relevé d'après l'étape 3 établit (2026-12-07)

Dix pas, `ATELIER_PROFIL=1`, le bloc du vocabulaire étant désormais sur le GPU (et donc hors du relevé, qui
chronomètre `mm`). 96,025 s d'entraînement, 28 couches, T jusqu'à 1 024. Les sites appelés dans une région
parallèle (71 680 appels = 4 480 × 16 têtes) additionnent leurs fils : seul leur temps **mural** compte, 10,27 s.

| Bloc | Sites | Temps mural | Part | GFLOP/s du processeur |
|---|---|---|---|---|
| **Le MLP** | 525, 526, 535 (avant) ; 657, 658, 668, 669, 670, 671 (arrière) | **42,10 s** | **43,8 %** | 1 417 à 1 802 |
| Les projections de l'attention | 491-493, 517 ; 675, 676, 703-708 | 21,96 s | 22,9 % | 1 015 à 1 456 |
| L'attention tête par tête | 502, 514 ; 686, 687, 697, 698 | 10,27 s | 10,7 % | 143 à 657 |
| Le reste (vocabulaire sur le GPU, normes, SiLU, softmax, AdamW, lecture) | — | 21,70 s | 22,6 % | — |

**Trois conclusions, qui changent l'étape 4.**

1. **Le gisement est le MLP, et lui seul** : 43,8 % du temps, et c'est précisément là que le GPU gagne (×1,85 sur
   la porte et la montée, ×1,68 sur la descente, étape 0 bis). Gain potentiel : 43,8 × (1 − 1/1,75) ≈ **18,8 %** du
   temps d'entraînement, soit deux fois et demie ce que le vocabulaire pouvait donner.
2. **Les projections de l'attention restent sur le processeur**, comme l'étape 0 l'avait dit : 22,9 % du temps à
   1 015-1 456 GFLOP/s, alors que le GPU y fait ×0,86. Les porter ferait perdre du temps.
3. **L'attention tête par tête (10,7 %) est le seul endroit où le processeur est mauvais** : 143 GFLOP/s au site
   502, 323 à 657 aux autres. Ce sont de petites matrices (T × T × hd) dans une région parallèle, et le risque 6 du
   plan reste entier : un `MTLCommandBuffer` ne se partage pas entre fils, donc les porter demande de sortir de la
   région parallèle et de grouper les têtes. À garder pour plus tard, mais c'est le gisement le plus mal exploité.

**Et une nouvelle qui simplifie beaucoup l'étape 4.** Le plan disait qu'il fallait porter en même temps ce qui
sépare les produits (normes, SiLU, rotation, softmax), sinon on reviendrait au processeur entre chaque. Les mesures
de 3c et 3d le démentent : un seul produit porté a gagné 2,7 %, et deux produits groupés 11,4 % alors que leur
poids n'était que le triple — donc l'attente du GPU coûte peu, et le groupage l'amortit. Dans le MLP, les produits
se suivent déjà par paires ou par quatre : `{525, 526}`, `{535}` à l'aller, `{657, 658}`, `{668, 669, 670, 671}` au
retour, soit **quatre attentes par couche** et aucun noyau élémentaire à écrire. On commence donc par cela.

## Étape 4 — les couches, passe avant

Seulement si l'étape 0 le désigne. Porter les produits des couches sans porter ce qui les sépare ferait revenir au
processeur entre chaque, donc il faut aussi, sur le GPU : la norme RMS, SiLU × porte, la rotation des positions, le
softmax de l'attention. **Les noyaux existent déjà** pour le moteur (`rms_norm`, `silu_mul`, `rope`, `attention`) :
l'étape consiste à les appeler depuis l'atelier, pas à les écrire.

Critère : les activations de la passe avant GPU comparées à celles du processeur, écart relatif ≤ 10⁻⁵ sur une leçon.

### Plan d'exécution de l'étape 4, revu par la mesure (écrit le 2026-12-07, relu trois fois)

**Ce que l'étape porte, et ce qu'elle ne porte pas.** Le MLP, ses neuf produits, à l'aller comme au retour :
43,8 % du temps à ×1,75, soit **18,8 % au plafond**. Pas les projections de l'attention (22,9 %, mais le GPU y
perd 15 %), pas l'attention tête par tête (10,7 %, région parallèle à restructurer, risque 6), et **aucun noyau
élémentaire** : les mesures de 3c et 3d ont montré que l'attente du GPU coûte peu, et les produits du MLP se
suivent déjà par groupes.

**Les quatre groupes, tels que le code les présente déjà.**

| Groupe | Sites | Produit | Entre ce groupe et le suivant |
|---|---|---|---|
| aller 1 | 525, 526 | `g = xn2 · Wgᵀ`, `u = xn2 · Wuᵀ` | SiLU(g) · u, sur le processeur |
| aller 2 | 535 | `a = s · Wdᵀ` | `x += rs · a`, puis la couche suivante |
| retour 1 | 657, 658 | `dWd += daᵀ · s`, `ds = da · Wd` | les dérivées de SiLU, sur le processeur |
| retour 2 | 668, 669, 670, 671 | `dWg`, `dWu`, `dxn` (deux fois, la seconde accumulant) | `rmsnorm_back`, sur le processeur |

Quatre attentes par couche, vingt-huit couches : 112 attentes par leçon. À l'échelle d'une leçon (0,60 s), même à
0,1 ms l'attente, cela fait 1,9 % — à comparer aux 18,8 % visés. C'est le pari de l'étape, et la mesure le
tranchera ; si les attentes pèsent plus que prévu, l'étape 4c porte les noyaux élémentaires pour n'en garder
qu'une par couche.

**Un piège d'ordre dans le retour 2** : 670 écrit `dxn` avec `beta = 0`, 671 l'accumule avec `beta = 1`. Encodés
dans le même envoi, MPS les exécute dans l'ordre d'encodage et chacun voit ce que le précédent a écrit — c'est la
règle de `commands`, déjà employée par le moteur. Mais l'ordre doit être respecté à l'encodage, et un repli
partiel (670 sur le GPU, 671 sur le processeur) donnerait n'importe quoi. D'où la règle : dans un groupe, **tous
les produits passent ou aucun**, et l'attente vient avant le premier repli.

**Le seuil doit baisser, et perdre son rôle.** Les produits du MLP font 838 millions de termes pour une leçon
moyenne (`T ≈ 400`) — **sous le seuil actuel de 1 000 millions**, donc ils resteraient sur le processeur sans rien
dire. Mais il ne faut pas pour autant régler le seuil pour « séparer le MLP de l'attention » : `T` va de quelques
dizaines à 1 024, et aucune valeur fixe ne sépare deux familles dont les tailles se recouvrent selon la longueur
des leçons (voir la troisième relecture). La décision de porter vient de **l'endroit du code** — `produit_gpu` n'est
appelé que là où l'on a choisi de porter — et le seuil n'est plus qu'un garde-fou contre un produit si petit que
son encodage coûterait plus que son calcul. Son défaut descend à **100 millions**.

**Ce que touche le changement, fichier par fichier, dans cet ordre.**

1. **`gulliver/atelier/eleve.cpp`, sous-étape 4a — les tableaux du MLP en tampons**, sans porter aucun produit.
   Les opérandes des neuf produits sont aujourd'hui des `std::vector` : trois dans `garde` (`xn2`, `g`, `u`, gardés
   d'une couche à l'autre pour la passe arrière) et sept locaux à `avant` ou `arriere` (`s`, `a`, `da`, `ds`, `dg`,
   `du`, `dxn`). Les trois premiers deviennent des `atelier::tampon<R>` ; les sept autres deviennent des **membres**
   de `calcul`, en tampons, dimensionnés par `dimensionner()` — comme `sel_` et `dsel_` à l'étape 3b, et pour la
   même raison : un tableau local serait réalloué par leçon.
   *Critère* : les dix premiers pas **chiffre pour chiffre**, et la vitesse inchangée. Le risque est qu'un de ces
   sept tableaux soit lu avant d'être écrit : devenus membres, ils gardent les valeurs de la couche précédente au
   lieu de repartir à zéro. `dxn` est le suspect principal (670 l'écrit avec `beta = 0`, 671 l'accumule), et `da`
   le second (`da[i] = rs · dx[i]`, réécrit en entier). Les deux sont écrits avant d'être lus, mais c'est au test
   de le dire, pas à moi.
2. **`gulliver/atelier/eleve.cpp`, sous-étape 4b — les neuf produits, par groupes.** Chaque groupe suit le modèle
   de l'étape 3d : on encode tous ses produits, on attend une fois, et on ne retombe sur `mm` que si **aucun** n'a
   été encodé. Le seuil par défaut passe à 500 millions de termes.
   *Critère* : dix pas à 10⁻⁴ près du chemin processeur, l'écart réel relevé et dit ; `atelier_eleve verifier`
   inchangé ; `atelier_eleve comparer` au même écart contre le moteur ; et le temps par pas en alternance
   `ATELIER_GPU=0` / défaut, **quatre tours**, puisque le gain attendu (18,8 %) est assez grand pour qu'un écart de
   mesure ne le masque pas, mais que je me suis déjà trompé sur deux tours.
3. **Sous-étape 4c, seulement si la mesure la justifie** : les noyaux élémentaires (norme RMS, SiLU × porte, leurs
   passes arrière) appelés depuis l'atelier pour ramener les quatre attentes par couche à une. Les noyaux de
   l'aller existent pour le moteur ; ceux du retour n'existent pas et relèvent de l'étape 5. On ne l'ouvre pas
   avant d'avoir mesuré 4b.
4. **Version, notes de version, journal, reprise, plan**, et le tableau des différences si le gain est réel.

**Ce qui pourrait casser ailleurs.**

- Les sept tableaux devenus membres sont aussi employés par les projections de l'attention (`da`, `dO`, `dxn`,
  `dq`, `dk`, `dv`) : `dxn` est partagé entre le MLP et l'attention, et `da` est recalculé deux fois par couche
  (une fois pour le MLP, une fois pour l'attention). Les rendre membres ne change rien tant que chacun est écrit
  avant d'être lu, mais c'est exactement le genre de partage qui fait qu'une erreur ne se voit qu'à la troisième
  couche. Le critère « chiffre pour chiffre » de 4a est là pour cela, et 4a ne porte **rien** sur le GPU
  précisément pour que, s'il échoue, le GPU soit hors de cause.
- La mémoire : `xn2`, `g` et `u` en tampons font, par couche, `T · (D + 2F)` flottants, soit 20 Mo pour T = 1 024,
  et 560 Mo pour les 28 couches. S'y ajoutent les 5,6 Go des poids et 160 Mo pour `z_`. Sur 64 Go de mémoire
  unifiée, c'est sans conséquence ; sur une machine plus petite, l'allocateur se replie tampon par tampon et le dit
  une fois. À relever quand même : `max_buffer_bytes()` et `working_set_bytes()` du GPU, avant de commencer.
- `G.P` (l'attention tête par tête) reste un `std::vector` : `H · T · T` flottants, 64 Mo par couche et 1,8 Go pour
  les 28. Le convertir n'apporterait rien tant que l'attention n'est pas portée, et coûterait 1,8 Go de tampons.
- **Version** : `patch` pour 4a (préparation interne), `minor` pour 4b (le MLP porté, et le seuil par défaut qui
  change de valeur — un réglage dont le comportement par défaut change).

---

**Première relecture — ce qu'elle a supprimé.** Trois choses. La conversion de **tous** les tableaux de `garde` en
tampons : seuls `xn2`, `g` et `u` sont opérandes d'un produit porté ; `q`, `k`, `v`, `O`, `xm`, `r1`, `r2` ne
servent qu'à l'attention, qu'on ne porte pas, et `P` coûterait 1,8 Go de tampons pour rien. On ne convertit que ce
qui en a besoin. Le portage de `x += rs · a` : 400 × 1 024 flottants, un noyau écrit pour du bruit. Et l'idée
tentante de garder un envoi ouvert d'une couche à l'autre, pour n'avoir aucune attente : impossible, puisque le
code processeur entre deux groupes **lit** ce que le GPU vient d'écrire — SiLU lit `g` et `u`. L'attente n'est pas
un choix mais une contrainte, et c'est justement pour cela qu'il faut mesurer ce qu'elle coûte.

**Deuxième relecture — ce qu'elle a ajouté.** D'abord une mesure que le plan n'avait pas : **le coût d'une
attente**, qui est le pari central de l'étape. Elle s'obtient en comparant les neuf produits portés **groupés**
(quatre attentes par couche) aux mêmes portés **un par un** (neuf attentes par couche) : la différence est le prix
des cinq attentes supplémentaires, et c'est elle qui dit s'il faut ouvrir 4c. Ensuite le relevé du nombre de
tampons vivants : 28 couches × 3, plus sept tableaux de travail, plus quatre pour les poids et trois pour le
vocabulaire, soit une centaine — Metal n'a pas de limite basse, mais chaque tampon est un objet que le pilote suit
et qu'un envoi doit référencer. Enfin le fait que `T` varie d'une leçon à l'autre : `dimensionner` garde la
capacité du plus grand `T` rencontré, donc les premières leçons réallouent et les suivantes non. Rien à faire, mais
à savoir pour ne pas s'étonner d'un premier pas plus lent.

**Troisième relecture — ce qu'elle a changé, et c'est une faute de conception rattrapée.** J'avais écrit que le
seuil devait passer à 500 millions de termes « parce que cela sépare exactement le MLP (838 M) de l'attention
(419 M) ». C'est faux : ces deux nombres valent pour `T ≈ 400`, et `T` varie de quelques dizaines à 1 024. Une
leçon courte met le MLP **sous** 500 millions, une leçon longue met l'attention **au-dessus** : le seuil ne sépare
pas les familles, il les mélange au hasard de la longueur des leçons, et une partie du MLP serait silencieusement
laissée au processeur. La décision de porter un produit doit venir de **l'endroit du code**, pas de sa taille :
`produit_gpu` n'est appelé que là où l'on a choisi de porter, et le seuil n'est plus qu'un garde-fou contre
l'absurde — un produit minuscule dont l'encodage coûterait plus que le calcul. Sa valeur par défaut descend donc à
**100 millions**, et elle ne porte plus aucune décision de conception. Changé aussi le découpage de 4a, qui
convertissait dix tableaux d'un seul coup : il se coupe en **4a** (les trois de `garde`, déjà des membres, donc le
changement le plus sûr) et **4a bis** (les sept tableaux locaux devenus membres, qui est le vrai risque : un
tableau lu avant d'être écrit garderait les valeurs de la couche précédente). Deux commits, pour savoir lequel des
deux changements fait bouger un chiffre — la leçon du découpage de l'étape 3.

## Ce que l'étape 4 a donné (2026-12-07, Mac mini M5 Pro)

Le MLP est porté, ses neuf produits, à l'aller comme au retour. Mesures alternées sur le même binaire
(`ATELIER_GPU=0` contre le défaut), dix pas, **quatre tours**, charge de 2,1 à 4,1 :

| Tour | A, processeur | B, GPU |
|---|---|---|
| 1 | 133 s, 587 tokens/s | 108 s, 745 tokens/s |
| 2 | 133 s, 586 | 106 s, 761 |
| 3 | 133 s, 587 | 107 s, 750 |
| 4 | 135 s, 584 | 105 s, 766 |
| **Moyenne** | **133,5 s, 586 tokens/s** | **106,5 s, 755 tokens/s** |

**+28,9 %**, et aucun chevauchement : A tient entre 584 et 587, B entre 745 et 766. Le plafond annoncé était une
réduction de 18,8 % du temps (43,8 % du temps à ×1,75) ; la réduction obtenue est de **20,2 %** sur le temps total,
qui comprend pourtant 25 secondes de chargement et de validation que rien n'accélère. Le groupage y est pour
quelque chose : quatre envois par couche au lieu de neuf.

**Justesse** : perte, accord et norme des gradients des dix premiers pas **identiques chiffre pour chiffre** entre
les deux chemins, et `atelier_eleve verifier` inchangé. Pour la troisième étape de suite, la tolérance de 10⁻⁴ que
le plan autorisait n'a pas servi : sur ces formes, MPS et Accelerate donnent le même résultat.

**Le gain de 4a et 4a bis, enfin mesurable.** Le témoin `ATELIER_GPU=0` donne ici **586** tokens/s, là où le même
témoin donnait **574** à l'étape 3d : les cinquante-six reprises de tableaux évitées par leçon valent donc environ
**2 %** sur le chemin processeur lui-même. Ce sont deux séances différentes, donc une indication et non une
preuve — mais elle va dans le sens attendu.

**Le chantier, de bout en bout** : **547 → 755 tokens/s, +38 %** sur l'entraînement de l'apprenti, dont environ
sept points obtenus sans déplacer un seul calcul (le jeu de tableaux de travail).

**Un défaut trouvé en relisant le code, avant toute mesure.** Chaque groupe était écrit
`produit_gpu(…) && produit_gpu(…)` : si le premier produit passait au GPU et le second non, le repli refaisait
**tout** le groupe sur le processeur, donc le premier une seconde fois. Sans effet pour un produit qui écrit
(`beta = 0`), mais **faux** pour un produit qui accumule (`beta = 1`), comme les gradients des poids : ajoutés deux
fois. Le cas ne se produit pas ici — les produits d'un même groupe ont les mêmes dimensions et les mêmes tampons,
donc ils passent ou échouent ensemble —, et c'est précisément pourquoi aucun test ne l'aurait attrapé. La décision
est maintenant séparée de l'encodage : `gpu_possible()` répond pour chaque produit du groupe, et l'on n'encode
qu'une fois le groupe entier accepté.

**Ce que l'étape 4c aurait apporté, et pourquoi elle n'est pas ouverte.** Elle devait porter les noyaux
élémentaires entre les produits pour ramener les quatre attentes par couche à une. Avec un gain déjà au plafond de
ce que l'arithmétique promettait, les attentes ne coûtent manifestement pas grand-chose : il n'y a plus de raison
de l'ouvrir avant d'avoir regardé ailleurs. Le prochain gisement est l'attention tête par tête — 10,7 % du temps à
143 GFLOP/s, le seul endroit où le processeur est franchement mauvais —, mais elle vit dans une région parallèle
qu'il faut restructurer (risque 6).

## Étape 4 bis — savoir où va le temps maintenant (plan écrit le 2026-12-07, relu trois fois)

**Pourquoi cette étape existe.** Le relevé `ATELIER_PROFIL` chronomètre `mm`, et `mm` ne voit plus ni le bloc du
vocabulaire ni le MLP : ils sont partis au GPU. L'instrument qui a dicté les étapes 3 et 4 est donc devenu aveugle
sur les deux tiers de ce qu'il mesurait. Décider de l'étape suivante avec lui serait décider sans mesure — ce que
ce chantier s'est interdit à l'étape 0, et il a eu raison deux fois (le vocabulaire ne pesait pas la moitié mais un
sixième ; « les couches » étaient deux familles, dont une à laisser sur le processeur).

**Ce qu'on sait, et ce qu'on ne sait pas.** En reportant le relevé d'après l'étape 3 (96,0 s mesurées) sur l'état
d'après l'étape 4 (≈ 81 s d'entraînement, le programme durant 106,5 s dont ~25 s de chargement et de validation) :

| Bloc | Avant l'étape 4 | Après, estimé | Part estimée |
|---|---|---|---|
| le MLP | 42,10 s sur le processeur | ≈ 24 s sur le GPU | ≈ 31 % |
| les quatre projections de l'attention | 21,96 s | 21,96 s (inchangé) | ≈ 28 % |
| l'attention tête par tête | 10,27 s (mural) | 10,27 s (inchangé) | ≈ 13 % |
| **le reste** | 21,7 s | 21,7 s | **≈ 28 %** |

Les trois premières lignes sont connues. La quatrième est une boîte noire **aussi grosse que les projections de
l'attention**, et elle contient des choses très différentes : le bloc du vocabulaire (déjà sur le GPU), les normes
RMS, la porte SiLU, la rotation des positions, le softmax, le pas d'AdamW, la lecture des leçons, et tout ce que la
boucle du lot fait entre deux leçons. On ne portera rien de plus sans l'avoir ouverte.

**Deux coûts que la simple lecture du code désigne déjà**, et qui n'apparaissent dans aucun relevé parce qu'ils ne
sont pas des produits de matrices :

1. **La norme des gradients** (`for (float g : d.all) nn += (double)g * g`) : une boucle **séquentielle** sur les
   350 millions de paramètres, avec une chaîne de dépendance d'additions en `double` — un seul cœur, et chaque
   addition attend la précédente. À quatre cycles par élément, c'est de l'ordre de 0,3 s **par pas**.
2. **La remise à zéro des gradients** (`std::fill(d.all.begin(), d.all.end(), 0.0f)`) : 1,4 Go écrits à chaque pas.

Le pas d'AdamW, lui, est déjà partagé entre les cœurs (`par`, blocs de 4 096). Ces deux candidats-là ne demandent
ni Metal ni refonte : l'un est une réduction à paralléliser, l'autre une écriture peut-être évitable. S'ils pèsent
ce que l'arithmétique suggère, ils valent plus que l'attention tête par tête pour un centième du travail. **Mais on
ne touche à rien avant de l'avoir mesuré** : c'est exactement l'erreur que l'étape 0 a évitée.

### Ce qu'on construit : un relevé par phase

Un chronomètre par **phase nommée**, à côté du relevé par site d'appel, qui reste. Les phases doivent partitionner
le temps d'un pas, sans trou ni double compte :

| Phase | Ce qu'elle entoure |
|---|---|
| `lot` | `cibles()` : préparation des lignes d'embedding et des cibles d'une leçon |
| `avant` | `c.avant()` : la passe avant des 28 couches et le bloc du vocabulaire |
| `perte` | `c.perte()` : entropie croisée, cible douce, accord |
| `arriere` | `c.arriere()` : la passe arrière, couches et vocabulaire |
| `norme` | la boucle de la norme des gradients et le calcul du facteur de bornage |
| `adamw` | la boucle `par(...)` de l'optimiseur |
| `zero` | le `std::fill` des gradients en tête de pas |
| `attente` | ce que `attendre_gpu()` passe dans `finish()`, **compté en plus**, à l'intérieur des autres |

**Pourquoi un temps mural suffit ici** : les leçons d'un lot sont traitées **séquentiellement** (`for (i = a; i < z;
++i)`) ; le parallélisme est à l'intérieur (`pour(H, …)`, Accelerate, `par(...)` d'AdamW). Un chronomètre posé autour
de `c.avant`, `c.perte`, `c.arriere`, de la norme et d'AdamW mesure donc du temps réellement écoulé, et les phases
s'additionnent. C'est une différence importante avec le relevé par site, où les six sites de l'attention
additionnaient dix-huit fils et paraissaient trois fois plus gros qu'ils ne sont.

**Comment** : généraliser `chrono_mural`, qui existe déjà pour les deux régions parallèles de l'attention, en un
`chrono_phase` à table de noms fixes (un `enum` et un tableau de compteurs atomiques en nanosecondes). Affichage à
la fin, comme le relevé des produits : secondes, part, cumul, et la somme des phases rapportée au temps mural de
l'entraînement. Éteint, le coût est une lecture de booléen par phase, soit huit par leçon : rien.

**`attente` est la phase qui juge l'étape 4c.** Elle dira, en secondes, ce que coûtent les quatre attentes par
couche — donc si grouper davantage (MLP et projections de l'attention dans un même envoi) vaut encore quelque chose.
L'étape 4 a conclu que non à partir d'un gain global ; cette phase le mesurera directement.

### Ordre d'exécution, et ce qui se vérifie à chaque pas

1. **`chrono_phase` et l'affichage** (`atelier/eleve.cpp` seul). Vérifiable : `ATELIER_PROFIL=1 ATELIER_PAS=10`
   affiche le tableau des phases, et la somme des phases vaut **entre 95 % et 100 %** du temps mural d'entraînement
   (le reste étant le chargement, la validation et l'affichage). Si la somme dépasse 100 %, une phase en contient
   une autre : c'est un défaut de pose, pas une mesure.
2. **Le relevé lui-même**, GPU et témoin `ATELIER_GPU=0`, dix pas, une fois chacun. Les deux colonnes se lisent
   ensemble : une phase qui ne bouge pas entre les deux est du travail que le GPU n'a pas touché.
3. **Le relevé ne coûte rien** : dix pas sans `ATELIER_PROFIL`, avant et après le changement, tokens/s comparés. Un
   relevé qui ralentit l'entraînement mentirait sur ce qu'il mesure.
4. **Rien d'autre ne change** : dix pas identiques chiffre pour chiffre (1,7901 / 60,80 % / 7,836), puisqu'aucun
   calcul n'est touché. C'est le contrôle le plus sévère et le moins coûteux de ce chantier ; il a servi quatre fois.
5. **Décider ensuite, et l'écrire ici** : le tableau des phases désigne la cible. Si `norme` + `zero` + `adamw`
   dépassent 10 %, ils passent avant tout portage Metal, parce qu'ils sont dix fois moins de travail. Sinon,
   l'attention tête par tête (risque 6, refonte de la région parallèle) ou les noyaux élémentaires (étape 5).

### Ce qui pourrait casser ailleurs

- **Une phase posée dans une boucle serrée** fausserait sa propre mesure. Aucune phase ne descend sous la leçon ou
  sous le pas : huit poses par leçon, pas une par couche ni par token.
- **`oublier_profil_mm()`** remet les compteurs à zéro après la validation d'avant l'entraînement, qui ne fait que
  des passes avant. Les compteurs de phases doivent y passer aussi, sinon la part de `avant` sera gonflée par une
  validation qui n'appartient pas aux dix pas mesurés. C'est le piège que l'étape 0 avait déjà rencontré.
- **La sortie de `ATELIER_PROFIL` est lue par des yeux humains**, pas par un test : un tableau de plus ne casse rien,
  mais il doit rester lisible — une seule ligne par phase, dans l'ordre décroissant, et la somme en dernier.

### Les trois relectures de ce plan

**Première relecture — ce qu'elle a retiré.** Une phase `couches` distincte de `avant` et `arriere`, qui aurait
demandé de poser des chronomètres à l'intérieur de `calcul::avant` et `calcul::arriere`, donc 28 poses par leçon et
une mesure de sa propre instrumentation. Le découpage s'arrête à la frontière des fonctions publiques de `calcul` :
si `avant` pèse, on l'ouvrira ensuite, avec un instrument fait pour ça.

**Deuxième relecture — ce qu'elle a ajouté.** Deux choses. La phase `attente`, qui manquait : sans elle, le plan
aurait laissé l'étape 4c « fermée par un raisonnement » alors qu'elle peut être fermée par un chiffre. Et le
contrôle 3, le coût du relevé lui-même : l'étape 0 avait découvert deux défauts de son propre instrument (une table
indexée modulo 64 qui confondait six paires de sites, des fils additionnés pris pour du temps mural) ; un instrument
se vérifie comme le reste.

**Troisième relecture — ce qu'elle a changé.** Deux choses, et la seconde est la plus importante. (1) Le critère du
contrôle 1 disait « la somme des phases vaut à peu près le temps mural » : « à peu près » n'est pas un critère. Il
dit maintenant 95 à 100 %, avec ce que l'écart signifie, et qu'un dépassement de 100 % est un défaut de pose. (2)
Le plan, dans sa première forme, nommait la norme des gradients et annonçait de la paralléliser dans la même étape.
C'est l'erreur de l'étape 4, celle que la troisième relecture avait déjà rattrapée là : décider avant de mesurer. La
lecture du code **suggère** un coût ; elle ne le **mesure** pas, et l'arithmétique de coin de table s'est trompée
deux fois dans ce chantier, toujours dans le même sens — en annonçant plus gros que la réalité. L'instrument
d'abord, la décision ensuite, écrite ici avec son chiffre. Noté aussi ce qu'une correction de la norme coûtera :
sommer par blocs change le résultat au dernier chiffre, donc le facteur de bornage, donc les poids — la justesse
« chiffre pour chiffre » qui tient depuis quatre étapes serait perdue, et il faudra la remplacer par une tolérance
annoncée. Ce n'est pas une raison de s'en priver, c'en est une de le dire d'avance.

## Ce que le relevé par phase a établi (2026-12-07, Mac mini M5 Pro)

Dix pas, `ATELIER_PROFIL=1 ATELIER_PAS=10`, les deux chemins dans la même séance, charge 2,0 à 3,4. La somme des
phases vaut **100,0 %** du temps mural d'entraînement des deux côtés : le découpage ne laisse pas de trou, et il ne
double compte pas. Perte, accord et norme des gradients **identiques chiffre pour chiffre** (1,7901 / 60,80 % /
7,836), et le relevé ne coûte rien (789 tokens/s avec lui, 755 mesurés sans à l'étape 4).

| Phase | GPU | part | Processeur (`ATELIER_GPU=0`) | part |
|---|---|---|---|---|
| `arriere` | 43,598 s | 55,6 % | 67,811 s | 63,8 % |
| **`attente`** | **32,023 s** | **40,9 %** | — | — |
| `avant` | 30,688 s | 39,2 % | 34,304 s | 32,3 % |
| `norme` | 2,870 s | 3,7 % | 2,869 s | 2,7 % |
| `perte` | 0,748 s | 1,0 % | 0,935 s | 0,9 % |
| `adamw` | 0,384 s | 0,5 % | 0,382 s | 0,4 % |
| `zero` | 0,059 s | 0,1 % | 0,059 s | 0,1 % |
| `lot` | 0,000 s | 0,0 % | 0,000 s | 0,0 % |
| **total** | **78,347 s** | | **106,359 s** | |

### Ce que ces chiffres disent, et qui n'était pas prévu

**1. Le processeur attend le GPU 40,9 % du temps, et ne fait rien pendant ce temps.** C'est le vrai enseignement, et
il était invisible jusqu'ici. `attente` ne mesure pas une latence : elle mesure le **calcul du GPU**, puisque
`finish()` rend la main quand le GPU a fini. Le compte est cohérent de bout en bout — les produits portés coûtaient
58,5 s au processeur (42,1 s de MLP et 16,4 s de vocabulaire), ils coûtent 32,0 s au GPU, soit ×1,83, et le temps
total baisse de 106,4 à 78,3 s, c'est-à-dire des 26,5 s attendues (28 observées).

Autrement dit : le processeur calcule 46,3 s et le GPU 32,0 s, **l'un après l'autre, jamais en même temps**. Un
recouvrement parfait ramènerait le pas à 46,3 s au lieu de 78,3 — **×1,69**, bien plus que tout ce que ce chantier a
pris jusqu'ici. C'est désormais le premier gisement, et il n'exige **aucun** noyau Metal nouveau : seulement de ne
plus attendre.

Deux façons de le prendre, de la moins à la plus intrusive :

- **Les gradients de poids ne sont pas sur le chemin critique.** Dans la passe arrière d'une couche, `dX` est
  nécessaire à la couche précédente, mais `dW` ne sert qu'à la fin du lot. On peut donc envoyer les `dW` au GPU et
  **continuer** la passe arrière sur le processeur sans les attendre, en ne synchronisant qu'une fois la couche 0
  franchie. Pas de mémoire en plus, pas de leçon à dupliquer.
- **Les seize leçons d'un lot sont indépendantes** (leurs gradients s'additionnent). Un pipeline à deux étages
  ferait travailler le processeur sur la leçon i + 1 pendant que le GPU finit la leçon i. C'est le recouvrement
  complet, mais il demande deux jeux de tableaux de travail (ceux qu'on vient justement de mutualiser, `z_` à lui
  seul pesant 160 Mo) et une accumulation de gradients qui devient concurrente.

**2. AdamW ne pèse rien : 0,5 %.** L'étape 6 du plan est donc **annulée**, et l'annonce faite en fin d'épisode 81 du
blog — « le pas de l'optimiseur parcourt quatre tableaux d'un gigaoctet et demi à chaque pas, exactement le genre de
travail qu'un GPU aime » — est **fausse** : corrigée dans l'épisode, erreur de fait. La raison du chiffre est
intéressante : AdamW est déjà partagé entre les cœurs par blocs de 4 096, et 0,038 s par pas pour 9,8 Go de trafic
mémoire font **258 Go/s**, c'est-à-dire la bande passante de la machine. Il n'y a rien à y gagner, ni sur le
processeur ni sur le GPU.

**3. La remise à zéro des gradients ne pèse rien non plus : 0,1 %**, soit 6 ms pour 1,4 Go. Deuxième candidat
désigné par la lecture du code et démenti par la mesure, dans la même séance. La leçon de l'étape 0 se confirme une
troisième fois : l'arithmétique de coin de table s'est trompée **dans le même sens** chaque fois, en annonçant plus
gros que la réalité.

**4. La norme des gradients pèse bien ce qu'on craignait : 2,87 s, 3,7 %**, identique sur les deux chemins au
millième de seconde près — c'est donc du processeur pur, et c'est la seule phase hors produits qui vaille un
changement. 0,287 s par pas pour 350 millions d'éléments font 4,1 cycles par élément à 5 GHz : la signature d'une
chaîne de dépendance d'additions en `double`, sur **un seul cœur**. Une réduction par blocs la rendrait dix fois
plus rapide. Prix à payer, dit d'avance : l'ordre de sommation change, donc la norme change au dernier chiffre, donc
le facteur de bornage, donc les poids. La justesse « chiffre pour chiffre » qui tient depuis quatre étapes serait
perdue et devrait être remplacée par une tolérance annoncée — ou évitée en gardant un ordre de sommation **fixe**
(sommes partielles par blocs de taille fixe, additionnées dans l'ordre des blocs), déterministe mais différent de
l'ordre actuel.

**5. Ce que l'étape 4c aurait apporté est maintenant chiffré, et la réponse est l'inverse de ce qu'on avait
conclu.** L'étape 4 avait fermé 4c sur un raisonnement : « le gain est déjà au plafond, donc les attentes ne coûtent
pas grand-chose ». C'était confondre deux choses. Les attentes ne coûtent pas en *latence* — grouper davantage les
envois ne rapporterait presque rien, et cette partie de la conclusion tient. Mais elles coûtent 40,9 % du temps en
*travail non recouvert*, et cela, le raisonnement ne le voyait pas. Ce n'est pas 4c qu'il faut ouvrir, c'est le
recouvrement.

### L'ordre qui en découle

1. **La norme des gradients**, réduction par blocs à ordre fixe : 3,7 %, quelques lignes, sans Metal.
2. **Le recouvrement**, en commençant par les `dW` hors du chemin critique : le relevé doit d'abord être affiné pour
   dire combien des 32 s d'attente sont des `dW` (une phase par endroit d'attente, à l'intérieur d'`avant` et
   d'`arriere` — ce que la première relecture du plan avait retiré, et que la mesure justifie maintenant).
3. **L'attention tête par tête** (~13 % du temps, 143 GFLOP/s), si le recouvrement laisse quelque chose à prendre.
4. **Les noyaux élémentaires** (étape 5) : toujours pas un préalable, et plus secondaires encore qu'après l'étape 4.
5. **AdamW** (étape 6) : annulée, 0,5 %.

## Étape 4 ter — la norme des gradients, réduction par blocs (plan écrit le 2026-12-07, relu trois fois)

**Ce que c'est.** Avant le pas d'AdamW, l'entraîneur borne la norme des gradients à 1. Pour cela il somme les carrés
des 350 millions de gradients : `for (float g : d.all) nn += (double)g * g`. Une seule boucle, un seul cœur, et
chaque addition attend la précédente — le relevé par phase lui donne **2,87 s sur 78,3**, soit **3,7 %**, identique
au millième de seconde sur les deux chemins. 0,287 s par pas pour 350 millions d'éléments font 4,1 cycles par
élément : c'est la latence d'une chaîne d'additions en `double`, pas le coût de la lecture de la mémoire.

**Ce qu'on met à la place.** Une réduction par blocs de **taille fixe** : 4 Mi éléments par bloc (84 blocs ici),
chaque bloc sommé séquentiellement en `double` par un fil (`par`, comme AdamW), les sommes partielles rangées dans
un tableau indexé par le numéro de bloc, puis **additionnées dans l'ordre des blocs**. Deux propriétés qui comptent :

- le résultat ne dépend **pas** du nombre de fils ni de l'ordre dans lequel ils finissent — la taille de bloc est
  fixe et la somme finale suit les indices. Un entraînement relancé sur une autre machine donne le même nombre ;
- la somme par blocs est **plus** précise que la somme séquentielle, et non moins : l'erreur d'une somme de n termes
  croît avec n, et 84 sommes de 4 millions valent mieux qu'une somme de 350 millions.

**Pourquoi pas `cblas_dsdot` d'Accelerate**, qui ferait le même produit scalaire en double : son ordre de sommation
est interne et peut changer d'une version de macOS à l'autre. Pour un nombre qui entre dans le calcul des poids,
on préfère maîtriser l'ordre. (Et il ne gagnerait rien de plus : on sera déjà à la vitesse de la mémoire.)

**Gain attendu, annoncé d'avance.** 1,4 Go à lire par pas ; la machine lit à 258 Go/s (chiffre mesuré sur AdamW au
relevé par phase). Donc ~6 ms par pas au lieu de 287, soit 2,87 s → ~0,1 s, et **+3,5 %** sur l'entraînement. C'est
un plafond : si on l'atteint, c'est que la mémoire est le mur, et il n'y aura plus rien à prendre ici.

**Ce que ça fait à la justesse, prédit avant la mesure.** L'ordre de sommation change, donc `nn` change dans ses
derniers bits : écart relatif de l'ordre de 10⁻¹⁵. Mais ce qui sort de là est `clip`, un **`float`** :
`(float)min(1.0, 1.0/(sqrt(nn) + 1e-12))`. Un écart relatif de 10⁻¹⁵ sur un `double` arrondi en `float`, dont la
précision est 6·10⁻⁸, donne **le même `float`** sauf coïncidence à moins d'une chance sur dix millions. Prédiction :
la justesse **chiffre pour chiffre** tient, et la norme affichée (trois décimales) ne bouge pas. Si elle bougeait,
ce serait la première fois du chantier, et il faudrait alors annoncer une tolérance au lieu d'une égalité.

**Ordre d'exécution et contrôles.**

1. Écrire la réduction (`atelier/eleve.cpp`, la phase `norme` seule ; rien d'autre n'est touché). Compile sans
   avertissement.
2. Dix pas, les deux chemins : perte, accord et **norme des gradients** comparés chiffre pour chiffre à
   `build/x9/phases-{A,B}.log`. C'est le contrôle décisif, et il est gratuit.
3. `atelier_eleve verifier` : inchangé (6,97·10⁻⁷, 1,1·10⁻⁵, 1,26·10⁻¹²). Il n'a pas de raison de bouger — il ne
   passe pas par la boucle du lot — mais il coûte une demi-seconde.
4. Le relevé par phase, pour voir la phase `norme` tomber : c'est la mesure qui juge l'étape, et elle est plus
   précise qu'une comparaison de tokens/s sur 3,5 %.
5. Mesures alternées en tokens/s, quatre tours, **seulement si** la phase a bien chuté : un gain de 3,5 % est à la
   limite de ce que quatre tours savent établir (la dispersion observée à l'étape 4 était de 3 tokens/s sur 586, soit
   0,5 %, donc c'est tenable), mais le relevé par phase est le juge de premier rang.
6. Test complet, journal, reprise, notes de version.

**Ce qui pourrait casser ailleurs.** Rien ne lit `nn` en dehors de ce pas : il sert à `clip` et à l'affichage. Le
seul risque est une erreur d'indice sur le dernier bloc, partiel (350 112 256 éléments ne sont pas un multiple de
4 Mi) : le contrôle 2 l'attraperait immédiatement, la norme changeant alors de plusieurs chiffres et non du dernier.

### Les trois relectures de ce plan

**Première relecture — ce qu'elle a retiré.** Un repli « si la taille est petite, garder la boucle séquentielle ».
Inutile : la boucle par blocs avec un seul bloc *est* la boucle séquentielle, et un seuil de plus est un chemin de
plus à ne jamais éprouver.

**Deuxième relecture — ce qu'elle a ajouté.** La prédiction sur `clip`, et son raisonnement chiffré. Sans elle, le
plan annonçait « la justesse chiffre pour chiffre sera probablement perdue » — ce qui était l'intuition du relevé,
mais l'intuition se trompe : l'arrondi en `float` absorbe l'écart. Mieux vaut une prédiction qu'un pressentiment,
parce qu'une prédiction, la mesure peut la démentir.

**Troisième relecture — ce qu'elle a changé.** L'ordre des contrôles. Il mettait les mesures alternées en tokens/s
avant le relevé par phase ; c'est l'inverse qui est juste. Sur un gain de 3,5 %, les tokens/s sont au bord du bruit,
tandis que la phase `norme` se lit directement en secondes, et son chiffre dit *pourquoi* le gain est là. Noté aussi
que l'étape est un plafond : atteindre 258 Go/s fermera le sujet, et c'est une bonne nouvelle à écrire d'avance pour
ne pas être tenté d'y revenir.

## Ce que l'étape 4 ter a donné (2026-12-07, Mac mini M5 Pro)

**La phase `norme` tombe de 2,870 à 0,132 s** sur le chemin GPU et de 2,869 à 0,130 s sur le processeur : **×22**,
soit 13 ms par pas pour 1,4 Go lus, c'est-à-dire 108 Go/s. (AdamW atteint 258 Go/s, mais il écrit autant qu'il lit
sur trois tableaux contigus ; ici chaque bloc somme en `double` des `float` convertis un à un.) Le plafond annoncé
— « si on atteint la vitesse de la mémoire, le sujet est clos » — est donc approché sans être atteint ; ce qui reste
à prendre vaut 0,1 % du temps, et le sujet est clos quand même.

**La justesse tient, comme prédit.** Perte 1,7901, accord 60,80 %, norme 7,836 au dixième pas, **identiques chiffre
pour chiffre** dans les huit passages de la mesure, et `atelier_eleve verifier` inchangé. L'écart de 10⁻¹⁵ sur la
somme est bien absorbé par l'arrondi de `clip` en `float` : la prédiction du plan était juste, et c'est la première
fois de ce chantier qu'une prédiction sur la justesse a été posée avant la mesure plutôt que constatée après.

**Un détour par une mesure trompeuse, qui valait la peine.** Le premier relevé, fait en comparant la séance d'avant
à celle d'après, montrait la phase `norme` gagner ses 2,74 s **et le temps total ne pas bouger** sur le chemin GPU
(78,347 → 78,462 s) : l'attente du GPU avait augmenté de 2,4 s d'une séance à l'autre. Deux séances différentes ne
se comparent pas, c'est la règle du projet, et on venait de l'enfreindre faute de pouvoir basculer d'un chemin à
l'autre dans le même programme. D'où le témoin **`ATELIER_NORME_SEQ=1`**, qui rend à la norme sa boucle
séquentielle : le même binaire comparé à lui-même, comme `ATELIER_GPU=0` pour le GPU.

**Quatre tours alternés sur le même binaire**, charge 2,5 à 6,1 :

| Tour | A, boucle séquentielle | B, par blocs |
|---|---|---|
| 1 | 759 tokens/s | 783 tokens/s |
| 2 | 757 | 774 |
| 3 | 759 | 785 |
| 4 | 762 | 781 |
| **Moyenne** | **759,25** | **780,75** |

**+2,83 %**, sans chevauchement (A entre 757 et 762, B entre 774 et 785). Annoncé 3,5 % sur le temps
d'entraînement ; obtenu 2,8 % sur les tokens/s, qui comprennent les 25 secondes de chargement. Les deux chiffres
disent la même chose.

**Ce que cette étape apprend sur la méthode.** Un gain de 3 % n'est pas mesurable en comparant deux séances, même
avec un relevé par phase à la milliseconde : la phase disait vrai, le total disait faux, et c'est le total qui
compte pour l'utilisateur. Le témoin dans le même binaire n'est pas une commodité, c'est la condition pour mesurer
quelque chose d'aussi petit. Il reste dans le programme, comme `ATELIER_GPU=0`.

## Étape 7 — le recouvrement processeur / GPU (plan écrit le 2026-12-07, relu trois fois)

**Le gisement.** Le relevé par phase (8.9.1) a montré que le processeur passe **40,9 % du temps à attendre le GPU**
(32,0 s sur 78,3) et ne fait rien pendant ce temps : les deux calculent l'un après l'autre, jamais ensemble. Un
recouvrement parfait ramènerait le pas à 46,3 s, soit **×1,69** — plus que tout ce que ce chantier a pris, et sans
un noyau Metal de plus.

**Ce qui rend un recouvrement possible.** Dans la passe arrière d'une couche, deux sortes de produits cohabitent :

- ceux du **chemin critique** (`ds`, `dxn`, `dsel`) : la couche précédente les attend, il faut donc les attendre ;
- les **gradients de poids** (`dW_gate`, `dW_up`, `dW_down`, `dE`) : ils s'accumulent dans `d.all` et ne sont lus
  qu'à la **fin du lot**, par la norme et par AdamW. Rien ne les attend avant. On peut donc les laisser au GPU et
  continuer à calculer sur le processeur — c'est-à-dire l'attention de la couche, qui est restée sur le processeur.

**Ce que ça peut valoir, calculé d'avance.** Les neuf produits du MLP ont tous le même coût (2·T·D·F chacun), donc
les trois `dW` valent exactement **un tiers** du temps GPU du MLP ; de même, `dE` vaut un tiers du bloc du
vocabulaire. En reprenant les vitesses mesurées à l'étape 0 (MLP 3 297 GF/s, vocabulaire 4 604 GF/s sur le GPU) :
MLP ≈ 20,5 s et vocabulaire ≈ 8,6 s sur dix pas, soit 29,1 s — à comparer aux 32,0 s d'attente mesurées, ce qui
valide le calcul. Un tiers de chacun fait **9,7 s, soit 12,4 %** du temps total, recouvrables sans toucher au
pipeline des leçons.

**Pourquoi on mesure quand même avant d'écrire.** L'arithmétique de coin de table s'est trompée **trois fois** dans
ce chantier — le vocabulaire annoncé à la moitié du temps (il pesait un sixième), AdamW annoncé comme un gisement
(0,5 %), la remise à zéro des gradients (0,1 %) — et toujours dans le même sens : en annonçant plus gros que la
réalité. Donc : étape 4 quater d'abord, qui coûte quelques lignes et deux minutes de machine.

### Étape 4 quater — où vont les 32 secondes d'attente

`attendre_gpu()` prend un identifiant de phase, et les six sites d'attente deviennent six phases :

| Site | Ce qu'il attend | Dont hors chemin critique |
|---|---|---|
| MLP avant, `g` et `u` | 2 produits | aucun |
| MLP avant, `down` | 1 produit | aucun |
| vocabulaire avant | 1 produit | aucun |
| vocabulaire arrière | `dE` + `dsel` | **`dE`**, la moitié |
| MLP arrière 1 | `dW_down` + `ds` | **`dW_down`**, la moitié |
| MLP arrière 2 | `dW_gate`, `dW_up`, `dxn` (×2) | **deux produits sur quatre** |

Les produits d'un même site ayant le même coût, la part hors chemin critique se déduit de la mesure sans avoir à
encoder séparément. Vérifiable : la somme des six phases retombe sur les 32 s de la phase `attente` actuelle, à la
dizaine de millisecondes.

## Ce que l'étape 4 quater a établi (2026-12-07, Mac mini M5 Pro)

Dix pas, `ATELIER_PROFIL=1`, charge 2,1 à 5,4. Justesse identique chiffre pour chiffre (1,7901 / 60,80 % / 7,836) :
le relevé est passif. Les six attentes font **34,194 s, soit 43,8 % du pas**, et la somme des phases retombe à
100,0 % du temps mural.

| Attente | Secondes | Part du pas | Produits | Hors chemin critique |
|---|---|---|---|---|
| `att:mlp ar2` | 7,774 | 10,0 % | `dW_gate`, `dW_up`, `dxn` (×2) | **2 sur 4 → 3,887 s** |
| `att:mlp g,u` | 7,560 | 9,7 % | passe avant, `g` et `u` | aucun |
| `att:mlp ar1` | 5,826 | 7,5 % | `dW_down`, `ds` | **1 sur 2 → 2,913 s** |
| `att:mlp down` | 5,063 | 6,5 % | passe avant, `down` | aucun |
| `att:voc ar` | 4,913 | 6,3 % | `dE`, `dsel` | **1 sur 2 → 2,457 s** |
| `att:voc av` | 3,057 | 3,9 % | passe avant, vocabulaire | aucun |
| **total** | **34,194** | **43,8 %** | | **9,257 s, soit 11,9 %** |

**La prédiction du plan était juste** : 9,7 s et 12,4 % annoncés, 9,26 s et 11,9 % mesurés. C'est la première fois de
ce chantier qu'un calcul d'avance tombe juste, et la raison vaut d'être notée : il ne reposait pas sur une intuition
de poids relatif, mais sur une égalité **exacte** entre les coûts (les neuf produits du MLP font tous 2·T·D·F
opérations) appliquée à des vitesses déjà mesurées. Une arithmétique sur des chiffres mesurés n'est pas une
arithmétique de coin de table.

**Décision : l'étape 7 est ouverte.** Le seuil d'abandon que le plan s'était fixé — moins de 5 % du temps et l'on
passe à autre chose — est largement franchi avec 11,9 %. Et le travail processeur nécessaire pour recouvrir est
disponible : la passe arrière calcule 26,3 s sur le processeur (44,8 s dont 18,5 s d'attente), soit près de trois
fois ce qu'il y a à recouvrir.

**Ce que le relevé dit aussi, et qui n'était pas demandé.** Les trois attentes de la passe **avant** (`mlp g,u`,
`mlp down`, `voc av`) font 15,68 s à elles seules, soit 20,1 % du pas, et **aucune** n'est recouvrable par ce
moyen : tout ce qu'elles calculent est sur le chemin critique de la couche suivante. Pour celles-là, il n'y a que
le pipeline des leçons — traiter la leçon i + 1 pendant que le GPU finit la leçon i —, qui reste donc le gisement
d'après, avec ses deux jeux de tableaux et son accumulation concurrente.

### Étape 7 proprement dite, et son vrai obstacle

Le travail n'est pas de « ne pas attendre » : c'est de garantir que le GPU lit encore ce qu'on lui a donné. Les
tampons que les `dW` lisent (`da_`, `dg_`, `du_`, `s_`, `G.xn2`, `z_`) sont précisément ceux qu'on a mutualisés en
8.8.1 pour ne plus les réallouer : **le processeur les réécrit à la couche suivante**. Un `dW` encore en vol lirait
des octets déjà remplacés, et le gradient serait silencieusement faux — aucune assertion, aucun crash, juste un
modèle qui apprend un peu moins bien. C'est le risque principal de l'étape, et il n'est pas théorique.

Deux parades, à combiner :

1. **Deux jeux alternés** pour les seuls tampons que les `dW` lisent (`da_`, `dg_`, `du_`, `s_`, `xn2`) : la couche
   paire écrit dans l'un, l'impaire dans l'autre. Coût : ~15 Mo pour T = 400, à comparer aux 1,8 Go de `P`.
2. **Une attente décalée d'une couche** : avant d'écrire le jeu que la couche c − 2 a employé, on attend la liste
   des `dW`. Le processeur a donc une couche entière de travail (toute l'attention) pour recouvrir.

**Une seule liste suffit : `flush()` existe déjà** (vérifié dans le code avant d'écrire quoi que ce soit, et c'est
ce que la vérification préalable devait trouver). Le plan prévoyait deux listes de commandes, parce que `finish()`
attend tout ce qu'une liste contient. Mais `commands::flush()` (changement 47, écrit pour le moteur) **envoie les
commandes déjà écrites sans les attendre** et ouvre un nouveau tampon sur la même file. Et la file Metal est
sérielle : ce qui a été envoyé plus tôt s'exécute plus tôt, et le prochain `finish()` l'attend de toute façon.

D'où une mécanique bien plus simple que celle du plan d'origine, et sans rien de neuf à écrire côté Metal :

1. encoder le chemin critique, puis `finish()` — qui attend du même coup les `dW` de la couche précédente, ce qui
   **est** l'attente décalée, obtenue gratuitement ;
2. encoder les `dW`, puis `flush()` — ils partent au GPU et le processeur reprend aussitôt ;
3. le processeur calcule l'attention de la couche pendant que le GPU fait les `dW`.

**Réponse à la question ouverte** (lecture du code, 2026-12-07) : qui réécrit les tampons que les `dW` liraient en
différé, et quand par rapport au premier `finish()` de la couche suivante. Le résultat découpe l'étape en deux
moitiés très inégales en risque :

| Gradient de poids | Ce qu'il lit | Réécrit par la couche suivante… | Double tampon ? | Valeur |
|---|---|---|---|---|
| `dW_gate`, `dW_up` | `dg_`, `du_`, `G.xn2` | `dg_` et `du_` **après** le `finish()` de `mlp ar1` ; `G.xn2` jamais (il appartient à la garde de sa couche) | **non** | 3,887 s |
| `dE` (vocabulaire) | `z_`, `sel_` | à la **leçon** suivante, après 28 couches et autant de `finish()` | **non** | 2,457 s |
| `dW_down` | `da_`, `s_` | **au tout début** de la couche suivante, avant tout `finish()` | **oui** | 2,913 s |

Donc **6,34 s (8,1 % du pas) se recouvrent sans doubler un seul tampon**, et les 2,91 s restantes demandent de
dédoubler `da_` et `s_` — 4,9 Mo pour T = 400, à comparer aux 1,8 Go de `P`. Le pas le plus risqué du plan ne porte
plus que sur un tiers du gain, et il peut être fait en dernier ou pas du tout.

**Deux conséquences sur l'ordre d'encodage**, que le code actuel ne respecte pas :

- le bloc du vocabulaire encode `dE` **avant** `dsel`, et `dsel` est sur le chemin critique. Il faut inverser : les
  deux produits sont indépendants (cibles différentes, mêmes opérandes en lecture seule), donc l'inversion est sûre ;
- le groupe `mlp ar2` encode `dW_gate`, `dW_up`, puis les deux `dxn`. Il faut les `dxn` d'abord — et l'ordre entre
  eux reste imposé (le premier écrit `dxn` avec `beta = 0`, le second accumule).

**Une attente garantie avant la fin du lot.** Aujourd'hui chaque groupe attend le sien : rien n'est en vol à la
sortie de `arriere()`. Avec `flush()`, il faut une attente explicite à la fin de `arriere()`, sinon un repli sur le
processeur au groupe suivant laisserait des `dW` en vol, et la norme des gradients lirait un `d.all` incomplet.
C'est l'erreur exacte que le commentaire de `produit_gpu` signale déjà comme la plus facile à commettre.

Une limite à noter : sous `GULLIVER_GPU_PROFILE`, `flush()` ne fait rien (le relevé par noyau veut un seul tampon).
Le recouvrement est donc absent de ce relevé-là, comme il l'est déjà pour le moteur.

**Les écritures concurrentes dans `d.all`.** Pendant que le GPU accumule `dW_gate`, le processeur accumule les
gradients des poids de l'attention — dans le même tampon de 1,4 Go, mais à des décalages différents, chaque tenseur
occupant sa propre tranche. Des tranches disjointes et alignées ne se marchent pas dessus sur une mémoire unifiée.
C'est vrai, et c'est à dire explicitement, parce que c'est le genre d'affirmation qui doit être vérifiée et non
supposée : le contrôle « chiffre pour chiffre » l'attrapera, une accumulation perdue déplaçant la norme des
gradients bien au-delà du dernier chiffre.

**Ce qui reste hors de cette étape, exprès** : le pipeline des leçons (traiter la leçon i + 1 pendant que le GPU
finit la leçon i), qui recouvrirait les 32 s entières et non 10, mais demande deux jeux de **tous** les tableaux de
travail — `z_` pèse 160 Mo à lui seul — et une accumulation de gradients concurrente entre deux leçons. À regarder
seulement si l'étape 7 réussit et que l'attente restante le justifie.

### Ordre d'exécution, revu par la lecture du code

1. **4 quater** : les six phases d'attente. Passif ; vérifiable par la somme. **Fait**, et il a ouvert l'étape 7.
2. **Pas de sûreté** : réordonner l'encodage — chemin critique d'abord, `dW` ensuite — en gardant `finish()` au même
   endroit, et ajouter l'attente garantie à la fin de `arriere()`. Aucun gain attendu. Contrôle : dix pas identiques
   chiffre pour chiffre. C'est ce pas qui prouve que l'ordre d'encodage ne change pas le résultat, et il isole cette
   cause de toutes les autres avant qu'on touche aux attentes.
3. **`flush()` pour les trois `dW` qui n'ont besoin d'aucun double tampon** (`dW_gate`, `dW_up`, `dE`) : 6,34 s,
   8,1 % visés. Témoin `ATELIER_RECOUVRE=0` dans le même binaire, quatre tours alternés, et la justesse chiffre pour
   chiffre comme critère d'acceptation.
4. **Les deux jeux alternés** de `da_` et `s_`, puis `flush()` pour `dW_down` : 2,91 s, 3,7 % de plus. Séparé du pas
   3 exprès — c'est le seul endroit où une erreur donnerait un gradient silencieusement faux.
5. Si les deux pas passent : le relevé par phase doit montrer les attentes concernées tomber, et c'est le juge de
   premier rang, comme pour la norme des gradients.

### Les trois relectures de ce plan

**Première relecture — ce qu'elle a retiré.** Le pipeline des leçons, qui était l'étape 7 dans sa première forme.
Il recouvre quatre fois plus, mais il demande de dédoubler tous les tableaux de travail et de rendre l'accumulation
des gradients concurrente entre deux leçons : deux risques nouveaux dans la même étape, dont l'un (la concurrence)
est le plus difficile à éprouver qui soit. Les `dW` d'abord, qui prennent un tiers du gain pour un dixième du
risque.

**Deuxième relecture — ce qu'elle a ajouté.** Les deux étapes de sûreté 3 et 4, qui ne gagnent rien. Sans elles, le
plan changeait trois choses à la fois — l'ordre d'encodage, deux jeux de tampons, une attente décalée — et un écart
de justesse n'aurait désigné aucun coupable. Ajouté aussi la vérification préalable du côté Metal, avant d'écrire
quoi que ce soit : découvrir après coup que le mécanisme prévu n'existe pas coûterait tout le travail.

**Ce que la vérification préalable a changé (2026-12-07, avant la première ligne de code).** Le plan demandait deux
listes de commandes vivantes en même temps. La lecture du code a montré que `commands::flush()` fait exactement ce
qu'il faut — envoyer sans attendre — et que la file Metal étant sérielle, l'attente décalée vient gratuitement avec.
L'étape perd sa pièce la plus risquée avant d'avoir été écrite ; c'est précisément à cela que sert d'aller lire le
code qu'on va employer plutôt que de supposer ce qu'il fait.

**Troisième relecture — ce qu'elle a changé.** Le critère d'abandon, qui manquait. Le plan décrivait comment faire
l'étape 7 mais ne disait pas à quelle condition **ne pas** la faire ; il dit maintenant qu'en dessous de 5 % du
temps, elle ne vaut pas son risque. Changé aussi l'ordre d'encodage, qui était écrit « dans l'ordre
naturel » : c'est faux, il faut le chemin critique en premier, sinon le GPU exécute les `dW` d'abord et l'attente
est la même qu'aujourd'hui — le gain tiendrait alors à un détail d'ordonnancement non dit, ce qui est la définition
d'un bogue en attente.

## Ce que l'étape 7 a donné, pas 2 et pas 3 (2026-12-07, Mac mini M5 Pro)

**Pas 2, la sûreté.** Réordonner l'encodage — chemin critique d'abord, gradients de poids ensuite — et ajouter
l'attente garantie en fin de passe arrière : dix pas **identiques chiffre pour chiffre**, `verifier` inchangé, et
les phases inchangées (`att:fin` à zéro, rien n'étant encore en vol). L'ordre d'encodage ne change donc pas le
résultat, et cette cause est écartée avant qu'on touche aux attentes.

**Un détail que seule la lecture attentive donne.** La fin de `arriere()` accumule le gradient des embeddings
**sur le processeur**, ligne par ligne selon les tokens de la leçon — dans la **même** zone de `d.all` que le `dE`
calculé par le GPU. L'attente garantie devait donc venir avant cette boucle, et non après : une course sur les mêmes
octets n'aurait levé aucune alerte et aurait donné un gradient silencieusement faux.

**Pas 3 : `dE`, `dW_gate` et `dW_up` partent sans qu'on les attende.** Quatre tours alternés sur le même binaire,
témoin `ATELIER_RECOUVRE=0`, charge 2,4 à 5,0 :

| Tour | A, on attend | B, en vol |
|---|---|---|
| 1 | 752 tokens/s | 810 tokens/s |
| 2 | 750 | 812 |
| 3 | 760 | 789 |
| 4 | 732 | 812 |
| **Moyenne** | **748,5** | **805,75** |

**+7,65 %**, sans chevauchement (A entre 732 et 760, B entre 789 et 812), pour 8,1 % visés. Justesse **identique
chiffre pour chiffre** dans les huit passages.

**Le relevé par phase a failli faire rejeter un gain de 7,7 %.** Pris seul, il donnait 0,90 s de mieux sur 78,1,
soit 1,2 % — et le détail semblait expliquer pourquoi : `att:voc ar` tombait de 2,67 s et `att:mlp ar2` de 2,56 s
comme prévu, mais `att:mlp ar1` **montait de 2,84 s**, puisque c'est elle qui attend désormais ce qui est en vol.
L'explication était séduisante et fausse : ces deux relevés venaient de **deux séances différentes**, et la
variabilité d'une séance à l'autre atteint 3 % sur cette machine. La mesure alternée, elle, est sans ambiguïté.

C'est la deuxième fois dans la même journée — après l'étape 4 ter, où le total ne bougeait pas pendant que la phase
gagnait ses 2,74 s — qu'un relevé par phase mène à la conclusion inverse de la vérité. La règle à en tirer est
nette : **le relevé par phase dit où le temps passe, jamais si un changement gagne.** Ce second jugement
n'appartient qu'à la mesure alternée dans le même binaire, et c'est pour cela que chaque optimisation de ce chantier
garde son témoin.

## Ce que l'étape 7 a donné, pas 4 (2026-12-07, Mac mini M5 Pro)

`da` et `s` existent en deux exemplaires, employés à tour de rôle selon la parité de la couche, et `dW_down` part
désormais au GPU sans être attendu. La passe avant emploie le jeu 0 : elle attend son produit tout de suite, et elle
a terminé avant que la passe arrière commence.

**Justesse : identique chiffre pour chiffre aux pas 1, 5 et 10** (2,5451 / 51,75 % / 34,261 ; 2,0020 / 56,61 % /
11,202 ; 1,7901 / 60,80 % / 7,836), sur les deux chemins, et `verifier` inchangé. Trois pas éloignés plutôt qu'un
seul, parce que c'est ici qu'une erreur de dédoublement donnerait un gradient faux sans aucune alerte — et une
erreur sur la parité ne se verrait peut-être pas au premier pas.

**Quatre tours alternés**, charge 6,7 à 2,5 (le témoin `ATELIER_RECOUVRE=0` couvre maintenant les quatre gradients
de poids, donc cette mesure juge le recouvrement **entier**) :

| Tour | A, on attend tout | B, les quatre en vol |
|---|---|---|
| 1 | 738 tokens/s | 801 tokens/s |
| 2 | 743 | 830 |
| 3 | 742 | 806 |
| 4 | 725 | 819 |
| **Moyenne** | **737** | **814** |

**+10,45 %** pour le recouvrement entier, sans chevauchement (A entre 725 et 743, B entre 801 et 830). Le pas 3
seul valait +7,65 % dans une séance comparable : le pas 4 ajoute donc environ **2,8 points**, ce qui correspond aux
3,7 % visés. À dire tel quel : seul le **total** est mesuré en alternance ; la part propre du pas 4 est une
différence entre deux séances, donc une indication, pas une preuve. Le total, lui, est ce qui compte.

**Un faux signal au passage, pour mémoire.** Les deux premiers essais du pas 4, lancés l'un après l'autre sous une
charge de 5,6, donnaient 618 tokens/s avec recouvrement contre 719 sans — c'est-à-dire l'inverse. Deux passages
consécutifs sous charge variable ne mesurent rien ; les huit passages alternés ci-dessus disent le contraire, sans
ambiguïté. Troisième fois dans la même journée qu'une mesure non alternée ment.

**L'état du chantier X9** : **547 → 814 tokens/s sur l'entraînement de l'apprenti, ×1,49**, dont environ sept points
obtenus sans déplacer un seul calcul, et dix sans porter un seul produit de plus (la norme des gradients et le
recouvrement).

## Le chantier X9 de bout en bout, vérifié (2026-12-07, Mac mini M5 Pro)

Tous les gains de ce chantier ont été mesurés **par rapport à l'étape précédente**, chacun dans sa séance. Mis bout
à bout, ils annonçaient ×1,49 — mais une chaîne de rapports pris dans des séances différentes n'est pas une mesure.
Le binaire d'avant le chantier (Gulliver 8.6.1) avait été gardé exprès : quatre tours alternés, les deux binaires
dans la **même** séance, charge 1,9 à 5,9.

| Tour | A, Gulliver 8.6.1 | B, Gulliver 8.9.5 |
|---|---|---|
| 1 | 542 tokens/s | 823 tokens/s |
| 2 | 544 | 813 |
| 3 | 542 | 810 |
| 4 | 535 | 822 |
| **Moyenne** | **540,75** | **817** |

**+51,1 %, soit ×1,51**, sans chevauchement (A entre 535 et 544, B entre 810 et 823). L'annonce de ×1,49 était donc
juste, et même un peu prudente.

**Et le plus important** : perte, accord et norme des gradients au dixième pas sont **identiques chiffre pour
chiffre** entre le binaire d'avant le chantier et celui d'après — 1,7901 / 60,80 % / 7,836 des deux côtés. Sept
étapes, quatre blocs de calcul déplacés sur le GPU, une réduction réécrite, quatre calculs laissés en vol, et pas un
chiffre du modèle appris n'a bougé. C'est le contrôle qui a tenu tout le chantier, et il tient encore à la fin.

## Étape 9 — partager un produit entre les deux calculateurs (plan écrit le 2026-12-07, relu trois fois)

### Ce que dit le relevé frais (8.9.6, le binaire même de la mesure de bout en bout)

Le pas de dix leçons dure **61,85 s**, dont **24,78 s d'attente du GPU : 40,1 %**. Après l'étape 8, il ne reste
plus une seule attente hors chemin critique : les six sites sont tous des résultats que le processeur lit juste
après.

| Site | secondes | part du pas | ce que le GPU calcule |
|---|---|---|---|
| `att:mlp g,u` | 6,617 | 10,7 % | porte et montée du MLP, aller (T×F×D, deux produits) |
| `att:mlp ar1` | 5,335 | 8,6 % | `ds` = `da` × Wd, retour (T×F×D) |
| `att:mlp ar2` | 4,110 | 6,6 % | les deux `dxn` du MLP, retour (T×D×F) |
| `att:mlp down` | 3,277 | 5,3 % | descente du MLP, aller (T×D×F) |
| `att:voc av` | 3,161 | 5,1 % | projection sur le vocabulaire, aller (Rn×V×D) |
| `att:voc ar` | 2,274 | 3,7 % | `dsel` = `dz` × E, retour (Rn×D×V) |
| **total** | **24,783** | **40,1 %** | |

Aller : 13,06 s (21,1 %). Retour : 11,73 s (19,0 %). Pendant ces 24,78 s, **le processeur ne fait rien**.

### L'idée, et pourquoi elle ne dépend pas de qui est le plus rapide

Un produit de matrices se découpe par **lignes de sa sortie** : les lignes 0 à Mg au GPU, Mg à M au processeur,
**en même temps**. Les deux écrivent des zones disjointes, lisent la même matrice de poids en lecture seule, et
aucun tableau nouveau n'est nécessaire. Le mécanisme existe en entier depuis l'étape 7 : encoder la part du GPU,
`envoyer_gpu()` (qui rend la main sans attendre), faire la part du processeur avec `mm`, puis `attendre_gpu()`.

Si le processeur met `tc` et le GPU `tg` pour le produit entier, le partage optimal prend `tc·tg/(tc+tg)`, soit
**toujours moins que le meilleur des deux seul** : deux fois moins à égalité, un tiers de moins quand l'un est
deux fois plus rapide que l'autre. C'est l'étape 8 poussée d'un cran : là, un calcul entier allait au calculateur
libre ; ici, chaque calcul se partage entre les deux.

### Le banc des formes ne décidera pas de la part, et il faut dire pourquoi

`atelier_eleve gemm`, dix essais, deux passages concordants (D=1024, F=2048, V=100352, T=400) :

| forme | processeur | GPU | rapport |
|---|---|---|---|
| vocabulaire (400 × 100352 × 1024) | 2 480-2 497 GF/s | 4 598-4 606 GF/s | **×1,85** |
| MLP porte et montée (400 × 2048 × 1024) | 1 832-1 839 | 1 719-1 881 | **×0,94 à ×1,02** |
| MLP descente (400 × 1024 × 2048) | 1 627-1 772 | 1 628-1 855 | **×1,00 à ×1,05** |
| attention (400 × 1024 × 1024) | 1 310-1 371 | 990-1 135 | **×0,75 à ×0,83** |

Trois constats, tous gênants pour qui voudrait s'en servir :

1. **Ils contredisent l'étape 0**, qui donnait ×1,85 et ×1,68 au MLP et ×0,86 à l'attention. Le MLP est en
   réalité à **égalité** ; l'attention perd un cinquième.
2. **À cinq essais, le banc est trop bruyant pour servir** : un passage a donné ×1,72 puis ×0,71 pour **deux cas
   de dimensions identiques** (400 × 1024 × 1024). C'est ce banc-là, à cinq essais, qui a fondé l'étape 0.
3. **Même à dix essais, il flatte le processeur** : il refait dix fois le même produit sur les mêmes opérandes et
   garde le meilleur temps, donc les 8 Mo de la matrice de poids sont chauds dans le cache. À l'entraînement,
   chaque couche a ses poids à elle (25 Mo pour le MLP d'une couche, 28 couches) et ils arrivent froids. C'est
   l'explication la plus simple du fait que porter le MLP au GPU ait rapporté 28,9 % à l'étape 4 là où ce banc
   annonce l'égalité.

**Donc** : la part laissée au processeur sera un **réglage mesuré dans l'entraînement réel** (`ATELIER_PART_CPU`),
balayé, et non déduit d'un rapport. L'étape 8 s'est trompée d'un facteur trois pour avoir estimé depuis un relevé
pris ailleurs ; on ne recommence pas.

### Pourquoi le retour vient en dernier

Aux trois sites du retour, le GPU porte **déjà** les gradients de poids de la couche précédente, laissés en vol
par les étapes 7 et 8. Sa part du produit partagé s'ajoute derrière cette file : le processeur finira sa part,
puis attendra quand même. Le gain y sera plus faible qu'à l'aller, peut-être nul. D'où l'ordre : l'aller d'abord,
le retour en dernier, pour pouvoir le retirer sans toucher au reste s'il ne rapporte rien. C'est une **prévision**,
à vérifier sur le relevé par phase, pas une conviction.

### Ce que l'étape touche, fichier par fichier

Un seul fichier : `gulliver/atelier/eleve.cpp`.

**a. Le réglage et son témoin** (près des autres, vers la ligne 76) :

```cpp
// La part des lignes d'un produit partagé laissée au processeur (chantier X9, étape 9) ; 0 = tout au GPU,
// ce qui est aussi le témoin de mesure.  Le plafond écarte un réglage absurde.
const double part_cpu = []() { const char* e = std::getenv("ATELIER_PART_CPU");
    const double v = e && *e ? std::atof(e) : DEFAUT;   // DEFAUT fixé après le balayage
    return v > 0.0 && v < 0.9 ? v : 0.0; }();
```

**b. Un découpeur, une seule fonction** (dans `calcul`, à côté de `gpu_possible`) :

```cpp
// Combien de lignes de la sortie laisser au processeur, pour que les deux calculent en même temps.
// Les sorties partagées ici ont des lignes de 2048, 1024 ou 100352 flottants, soit 8 192, 4 096 et
// 401 408 octets : toute frontière de ligne est donc alignée sur la ligne de cache de 128 octets, ce qui
// est nécessaire — processeur et GPU n'écrivent jamais dans la même ligne de cache.  Pour une sortie à
// lignes étroites, il faudrait arrondir la frontière.
long lignes_cpu(long M, long N, long K) const
{
    if (part_cpu <= 0.0 || M < 8) return 0;
    const long mc = static_cast<long>(std::llround(static_cast<double>(M) * part_cpu));
    if (mc < 1 || M - mc < 1) return 0;
    if (static_cast<double>(M - mc) * N * K < gpu_min_termes) return 0;   // part du GPU trop petite
    return mc;
}
```

**c. Les six sites, en trois pas de travail** (poids décroissant à l'aller, le retour en dernier) :

- **pas 1 — l'aller du MLP** (`att:mlp g,u` lignes 733-741, `att:mlp down` lignes 757-761) : 9,89 s, 16,0 %.
- **pas 2 — l'aller du vocabulaire** (`att:voc av` lignes 775-779) : 3,16 s, 5,1 %.
- **pas 3 — le retour** (`att:mlp ar1` 916-926, `att:mlp ar2` 947-957, `att:voc ar` 862-868) : 11,73 s, 19,0 %.

Forme d'un site, la structure « tous ou aucun » conservée :

```cpp
const long mc = lignes_cpu(T, F, D), mg = T - mc;
const bool mlp_av = gpu_possible(mg, F, D, G.xn2, w.all, G.g) && gpu_possible(mg, F, D, G.xn2, w.all, G.u);
if (mlp_av)
{
    produit_gpu(false, true, mg, F, D, R(1), G.xn2, 0, D, w.all, c.wg, D, R(0), G.g, 0, F);
    produit_gpu(false, true, mg, F, D, R(1), G.xn2, 0, D, w.all, c.wu, D, R(0), G.u, 0, F);
    if (mc > 0)
    {
        envoyer_gpu();   // le GPU part ; le processeur enchaîne sur ses lignes, dans le même temps
        mm(false, true, mc, F, D, R(1), G.xn2.data() + mg * D, D, w.p(c.wg), D, R(0), G.g.data() + mg * F, F);
        mm(false, true, mc, F, D, R(1), G.xn2.data() + mg * D, D, w.p(c.wu), D, R(0), G.u.data() + mg * F, F);
    }
    attendre_gpu(PH_ATT_MLP_GU);
}
else { /* inchangé : le produit entier au processeur */ }
```

Le site `att:mlp down` a aujourd'hui la forme courte `if (produit_gpu(...)) attendre_gpu(...); else mm(...);` :
il prend la même forme longue, sinon la part processeur n'a pas où se mettre.

**d. Les deux sites retors du retour**, à relire sur place :

- `att:mlp ar2` encode **deux** produits qui écrivent `dxn_`, le premier `beta = 0`, le second `beta = 1`.
  Partagé par lignes, chaque moitié garde cet ordre **dans son calculateur** ; les deux moitiés n'écrivant pas
  les mêmes lignes, l'ordre entre moitiés n'a pas à être tenu.
- `att:voc ar` enchaîne `dsel` (chemin critique, attendu) puis `dE` (en vol). La suite devient : encoder la part
  GPU de `dsel`, `envoyer_gpu()`, faire la part processeur de `dsel`, `attendre_gpu(PH_ATT_VOC_AR)`, puis `dE`
  et `envoyer_gpu()` comme aujourd'hui. Il y a donc **un envoi de plus** par leçon à ce site ; c'est le prix du
  partage, et il est à peser dans la mesure, pas à supposer négligeable.

**e. L'usage** (vers la ligne 1754) : une ligne pour `ATELIER_PART_CPU`.

### Ce qui se vérifie, et comment

1. **Compilation** : `cmake --build build/macos-gulliver` sans un avertissement.
2. **Justesse, le critère fort** : perte, accord et norme des gradients des **pas 1, 5 et 10** identiques
   **chiffre pour chiffre** avec et sans partage — pas le seul pas 10 : une erreur sur les dernières lignes d'un
   produit pourrait ne pas se voir au premier. L'identité est attendue, et le banc la prédit : il affiche un
   **écart relatif 0,0e+00** entre le produit du processeur et celui du GPU sur ces formes, c'est-à-dire des
   résultats identiques au bit. **Si les chiffres bougeaient**, ce ne serait pas forcément une faute — deux
   implémentations somment dans un ordre différent — mais ce serait à traiter comme une erreur jusqu'à preuve du
   contraire, et le juge deviendrait `verifier` plus la perte comparée de loin.
3. **`verifier`** : 6,97·10⁻⁷, 1,1·10⁻⁵ et 1,26·10⁻¹² inchangés.
4. **Vitesse, en deux temps** : d'abord un **balayage** dans une seule séance, deux tours par valeur,
   `ATELIER_PART_CPU` ∈ {0 ; 0,15 ; 0,25 ; 0,35 ; 0,45} ; puis la valeur gagnante en **quatre tours alternés**
   contre 0, même binaire, même séance, charge relevée au début et à la fin. Gardée seulement si elle gagne sans
   chevauchement. Script : `build/x9/mesure9.sh`.
5. **La valeur retenue devient le défaut dans le code** (`DEFAUT` ci-dessus), et la justesse est revérifiée une
   fois le défaut en place : c'est un chemin différent de celui qu'on vient de mesurer par variable
   d'environnement, et l'oublier laisserait le gain hors du programme livré.
6. **Relevé par phase après coup** : les attentes des sites partagés doivent avoir fondu. C'est son seul rôle —
   dire où le temps est passé, jamais si le changement gagne.
7. **Test complet** : `GULLIVER_TEST_PORT=18481 bash gulliver/tools/test_macos_copie.sh`, 0 échec.
8. **Un pas de travail = un commit**, avec sa mesure ; la version monte d'un correctif par pas gardé.

### Ce qui pourrait casser ailleurs

1. **Le retour a déjà du travail en vol** (voir plus haut) : gain faible ou nul attendu, d'où son rang.
2. **La bande passante partagée.** Le MLP d'une couche lit 8 Mo de poids et écrit 3,2 Mo en environ une
   milliseconde : ~13 Go/s sur les 258 Go/s de la machine, et ~26 Go/s si les deux le font en même temps. Loin de
   la limite. Le vocabulaire, lui, lit les **411 Mo** de la matrice d'embedding par leçon, en 18 ms : 23 Go/s,
   46 Go/s à deux. Encore sous la limite, mais c'est le site le plus exposé, et une raison de plus de le mesurer
   à part (pas 2).
3. **Un envoi de plus par site et par leçon** (le `flush` ajouté) : 28 couches × 2 sites à l'aller × 16 leçons
   par pas, soit un millier de commits de liste de commandes en plus par pas. À quelques dizaines de
   microsecondes l'unité, l'ordre de grandeur est la dizaine de millisecondes par pas sur 6 000 : négligeable en
   théorie, mais c'est la mesure qui tranche.
4. **Un produit trop petit pour le GPU après découpe** : `lignes_cpu` renvoie 0 et le site retombe exactement sur
   le code d'aujourd'hui. Pas de troisième chemin.
5. **`ATELIER_RECOUVRE=0`** : dans ce mode `envoyer_gpu()` attend, et le partage devient séquentiel — le GPU fait
   ses lignes, puis le processeur les siennes. **Correct, plus lent** : c'est le comportement voulu d'un témoin, à
   dire en commentaire pour que personne ne « corrige » ce qui n'est pas cassé.
6. **`ATELIER_GPU=0`** : `gpu_possible` est faux, les sites prennent la branche processeur entière. Rien à faire.
7. **Les threads.** Les sites partagés sont tous **hors** région parallèle : `mm` y a donc tous les cœurs par
   Accelerate, comme aujourd'hui, et l'encodage Metal ne prend qu'un instant sur le fil appelant. Aucun
   recouvrement de pools de fils à craindre.

### Ce que l'étape ne fait pas

- Elle ne touche **pas** l'attention tête par tête (16,7 % du temps mural, 141 GF/s à l'aller, le pire endroit du
  programme) : autre sujet, autre difficulté — la boucle parallèle et le softmax entre les deux produits.
- Elle ne touche **pas** au pipeline des leçons. Si le partage réussit, l'attente qu'il laisse dira ce que le
  pipeline vaudrait encore, et ce chiffre-là sera à jour.
- Elle ne corrige **pas** le banc des formes, mais elle consigne ce qu'il vaut (notes pour l'auteur) : à cinq
  essais trop bruyant, à dix flatteur pour le processeur par la chaleur du cache. C'est le genre d'outil dont on
  se sert sans y penser, et il a orienté tout un chantier.

### Les trois relectures

- **Première relecture — les faits.** Trois erreurs trouvées et corrigées. (a) La description du site
  `att:voc ar` était fausse : elle plaçait la part processeur « là où `envoyer_gpu()` est déjà appelé », alors que
  la séquence réelle demande un **envoi de plus**, écrit maintenant en entier. (b) Le site `att:mlp down` a
  aujourd'hui la forme courte `if (produit_gpu(…)) … else …`, qui n'a pas de place pour la part processeur : il
  faut le dire, sinon la transformation ne s'applique pas telle quelle. (c) La crainte sur la bande passante du
  vocabulaire était posée sans chiffre ; elle en a maintenant deux (23 puis 46 Go/s sur 258), et elle passe de
  « pourrait buter » à « le site le plus exposé, mais sous la limite ».
- **Deuxième relecture — ce qui manquait.** Quatre ajouts. (a) **Écrire la valeur retenue comme défaut dans le
  code**, et revérifier la justesse ensuite : sans ce point, le gain restait dans une variable d'environnement et
  le programme livré n'en voyait rien — l'oubli le plus coûteux possible. (b) Le **coût des envois ajoutés**,
  chiffré en ordre de grandeur (un millier de commits de plus par pas), parce qu'un plan qui ne compte que les
  gains n'est pas un plan. (c) La raison pour laquelle **aucun pool de fils n'entre en conflit** (les sites sont
  hors région parallèle), qui était une inquiétude non écrite. (d) L'exigence de vérifier la justesse **aux pas 1,
  5 et 10**, reprise de l'étape 8 où elle a servi.
- **Troisième relecture — l'ordre.** Deux déplacements et une coupe. La raison pour laquelle **le retour vient en
  dernier** était enterrée dans « ce qui pourrait casser », alors qu'elle commande l'ordre des trois pas : elle a
  sa section, avant la liste. Le long développement sur le banc des formes, qui ressemblait à une digression, est
  devenu une section à trois constats numérotés et se termine par la décision qu'il entraîne (la part sera
  mesurée, pas déduite) : c'est un résultat de l'étape, pas un préambule. Et la justification mathématique du
  partage est remontée juste après l'idée, parce que c'est elle qui rend l'étape évidente — le gain ne dépend pas
  de qui est le plus rapide.

## Étape 10 — grouper au lieu de partager (plan écrit le 2026-12-07, relu trois fois)

### D'où vient cette étape

L'étape 9 a échoué, et son échec a livré un chiffre : dans l'entraînement, le GPU calcule **deux** produits de
matrices en un seul envoi à **2 324 GF/s** là où le banc ne lui en trouve que 1 662 sur un produit isolé. Grouper
fait gagner, partager fait perdre. Or la chaîne du MLP est aujourd'hui **coupée en deux** par une opération
élémentaire restée sur le processeur :

| | à l'aller | au retour |
|---|---|---|
| 1 | GPU : `g = xn2·Wgᵀ`, `u = xn2·Wuᵀ` — un envoi, puis **attente** | GPU : `ds = da·Wd` — un envoi, puis **attente** |
| 2 | **processeur** : `s = silu(g)·u` | **processeur** : `du`, `dg` (dérivées de SiLU) |
| 3 | GPU : `a = s·Wdᵀ` — un envoi, puis **attente** | GPU : les deux `dxn` — un envoi, puis **attente** |

Porter les deux lignes du milieu sur le GPU ferait de chaque colonne **un seul envoi** au lieu de deux, et rendrait
au processeur le temps qu'il passe à parcourir 819 200 flottants par couche et par leçon.

### Pas 0 : mesurer avant de porter — et c'est tout ce que cette étape fait d'abord

Le relevé actuel chronomètre les produits de matrices et les phases grossières (`avant`, `arriere`, les six
attentes), mais **pas** le travail élémentaire. On en connaît donc seulement la soustraction : `avant` 29,13 s
moins 13,06 s d'attente moins ~12,3 s de produits = **3,8 s** inexpliquées à l'aller, et un calcul semblable en
donne plus au retour. Trois ou quatre secondes sur 61,85, soit 5 à 6 % : assez pour valoir l'étape, trop peu
précis pour la fonder. **Aucune ligne de Metal ne s'écrit avant d'avoir ces chiffres.**

Nouvelles phases à poser (`eleve.cpp`, énumération `phase_id` et `noms_phases`) :

| phase | où | combien de fois par pas |
|---|---|---|
| `rmsnorm` | les trois appels à `rmsnorm` par couche, plus le final | 28 × 3 × 160 + 160 |
| `rope` | les deux appels à `rope` par couche | 28 × 2 × 160 |
| `silu` | la porte `s = silu(g)·u`, à l'aller | 28 × 160 |
| `silu'` | les dérivées `du`, `dg`, au retour | 28 × 160 |
| `ajouts` | les `x += rs·a` et `da = rs·dx` | 28 × 3 × 160 |
| `embeddings` | la boucle finale du gradient des embeddings, sur le processeur | 160 |

Deux précautions :

1. **Ne rien poser dans une région parallèle.** Les six phases ci-dessus sont toutes hors de `pour(H, …)`. La
   seule opération élémentaire qui y vit est le **softmax**, et elle est déjà couverte autrement : le bloc tête par
   tête est chronométré en temps mural (`chrono_mural`, 4,907 s à l'aller et 5,430 s au retour). On ne la double
   pas : un compteur thread-additionné à côté de compteurs muraux dans le même tableau serait un piège, et c'est
   exactement le genre d'instrument qui a déjà menti trois fois dans ce chantier.
2. **Les phases doivent continuer de sommer à 100 %.** `avant` et `arriere` les contiennent ; les nouvelles sont
   donc des **sous-phases** et doivent être affichées comme telles, à la manière des attentes (« comptée en
   plus »). Sinon le tableau annoncerait 160 % et plus personne ne s'y fierait. Un troisième groupe dans
   `afficher_phases`, après les attentes, avec sa propre mention.

**Ce qui se vérifie au pas 0** : la compilation sans avertissement ; les totaux `avant` et `arriere` inchangés
(les sous-phases ne doivent rien ajouter au temps mesuré) ; la vitesse d'un pas inchangée hors profilage
(`ATELIER_PROFIL` non posé ⇒ les chronos ne font rien, comme pour les phases existantes) ; la justesse
inchangée, ce qui va de soi puisque rien du calcul ne bouge, mais se vérifie quand même.

### Ce que le pas 0 a mesuré, et comment il change le plan

Relevé au 2026-12-07, Gulliver 8.9.7 instrumenté (le profilage ne coûte rien : 1 017 tokens/s avec) —
**travail élémentaire : 5,123 s, 8,4 % du pas** :

| phase | secondes | part | ce que c'est |
|---|---|---|---|
| `el:silu recalc` | **1,724** | **2,8 %** | la passe arrière **refait** `s = silu(g)·u` que l'aller a déjà calculé |
| `el:silu'` | 0,728 | 1,2 % | les dérivées `du`, `dg` |
| `el:silu` | 0,726 | 1,2 % | la porte, à l'aller |
| `el:rmsnorm` | 0,724 | 1,2 % | les quatre normalisations par couche |
| `el:ajouts` | 0,623 | 1,0 % | `x += rs·a` et `da = rs·dx` |
| `el:rope` | 0,585 | 1,0 % | les quatre rotations par couche |
| `el:embeddings` | 0,013 | 0,0 % | le gradient des embeddings, sur le processeur |

**Le plan change, et voici pourquoi.** Le poste le plus lourd n'est pas celui qu'on visait : c'est un **recalcul**,
et il coûte **2,4 fois plus cher que le calcul identique à l'aller** (1,724 s contre 0,726 s). L'explication est la
mémoire : à l'aller, `g` et `u` sortent du GPU et sont chauds dans le cache ; au retour ils arrivent froids de la
garde (28 couches × 2 × 3,3 Mo = 184 Mo), et la boucle lit 6,6 Mo pour en écrire 3,3 par couche et par leçon.

Donc le pas 1 n'est plus « porter la porte SiLU sur le GPU » mais **garder `s` dans la garde au lieu de le
refaire** : aucun noyau Metal à écrire, aucun risque sur la justesse (c'est la même formule sur les mêmes entrées,
donc le même bit), 92 Mo de mémoire en plus — moins du tiers de ce que `P` occupe déjà — et, en prime, l'astuce de
parité des tampons `s_[0]`/`s_[1]` de l'étape 7 devient inutile, puisque chaque couche a désormais son `s` à elle
et que plus personne ne réécrit celui qu'un gradient en vol est en train de lire. Le code s'en trouve plus simple,
ce qui est rare dans une optimisation.

Les noyaux Metal restent possibles pour les 3,4 s qui subsistent (silu, silu', rmsnorm, ajouts, rope, soit 5,6 %),
mais ils passent **après** : ils demandent du code neuf dans un fichier partagé avec le moteur et ils menacent le
critère de justesse au bit, là où le pas 1 ne menace rien.

### Pas 1 (ancienne version, remplacée) : la porte SiLU sur le GPU, à l'aller

Le moteur a déjà le noyau : `commands::silu_mul(gate, up, n)` fait `gate[i] = silu(gate[i]) · up[i]`. Il **écrit
dans la porte**, ce que l'entraînement ne peut pas se permettre : `G.g` est gardé pour la passe arrière, qui en a
besoin intact. Il faut donc une variante à **trois opérandes**, `out[i] = silu(gate[i]) · up[i]`, sur le modèle de
`silu_mul_half` qui fait déjà exactement cela mais écrit en demi-précision.

- `engine/metal_kernels.metal` : un noyau `silu_mul_out`, copie de `silu_mul_half` avec une sortie `float`.
- `engine/metal_device.h` et `.cpp` (ou `.swift` selon le côté) : `void silu_mul_out(metal_view gate, metal_view up, unsigned n, metal_view out);`
- `atelier/eleve.cpp` : à l'aller, encoder `g`, `u`, puis `silu_mul_out`, puis la descente, **et une seule
  attente**. `s_[0]` doit être un tampon sur le GPU — il l'est déjà depuis l'étape 7.
- Le chemin processeur reste, mot pour mot, pour `ATELIER_GPU=0` et pour les modèles trop petits.

**Vérification** : la justesse ne peut **pas** rester identique au bit sans contrôle, parce que `exp` du GPU et
`std::exp` du processeur ne sont pas tenus de donner le même dernier bit. C'est la première fois de ce chantier
que le critère fort pourrait tomber légitimement. Donc : d'abord un test ciblé qui compare la sortie du noyau à
celle de la boucle processeur sur les mêmes données (écart relatif maximal, affiché), **avant** de l'employer dans
l'entraînement ; puis la perte sur dix pas, comparée de loin et non au chiffre ; puis `verifier`, qui calcule en
`double` sur le processeur et ne dépend pas du noyau. Si l'écart du noyau est nul au bit, le critère fort revient ;
sinon il est remplacé, explicitement et par écrit, par un seuil chiffré.

### Pas 2 : les dérivées de SiLU sur le GPU, au retour

Même forme, un noyau de plus : `du[i] = ds[i]·g[i]·σ(g[i])` et `dg[i] = ds[i]·u[i]·σ(g[i])·(1 + g[i]·(1−σ(g[i])))`.
Deux sorties, trois entrées. Il fusionne les envois `ar1` et `ar2`, soit une attente de moins par couche. À ne
faire qu'après le pas 1 mesuré : si le pas 1 ne rapporte rien, le pas 2 ne rapportera rien non plus, et le mieux
sera de refermer l'étape comme la 9.

### Ce qui pourrait casser ailleurs

1. **Le noyau est partagé avec le moteur.** `silu_mul` sert à la génération ; ajouter une variante à côté ne la
   touche pas, mais le fichier `.metal` est compilé pour tout le monde et une faute de frappe y casse le moteur,
   pas seulement l'atelier. Donc : noyau **nouveau**, jamais de modification de `silu_mul`, et le test complet
   (qui exerce le moteur sur GPU) passe avant le commit.
2. **`s_[0]` et `s_[1]`.** L'aller emploie `s_[0]`, la passe arrière les deux jeux par parité de couche
   (étape 7). Le noyau de l'aller écrit dans `s_[0]` ; rien ne change à cette répartition, mais c'est précisément
   le genre de détail qui a produit la seule vraie course du chantier, et il se relit sur place.
3. **L'ordre dans un envoi.** MPS et les noyaux d'un même envoi s'exécutent dans l'ordre d'encodage, chacun voyant
   ce que le précédent a écrit — c'est déjà ce dont dépend `att:mlp ar2`. La chaîne `g, u → silu → descente` repose
   sur la même garantie ; si elle était fausse, le résultat changerait d'une exécution à l'autre, ce qui se verrait
   au premier contrôle de justesse.
4. **Le gain pourrait être nul.** Le pas 0 dira si le travail élémentaire pèse 1 % ou 6 %. À 1 %, l'étape s'arrête
   au pas 0 et le relevé reste comme acquis — c'est un résultat, pas un échec.

### Les trois relectures

- **Première relecture — les faits.** Deux corrections. (a) Le plan voulait d'abord « porter les opérations
  élémentaires », en citant un gain de 7 % tiré d'un calcul de coin de table (819 200 flottants, 5 ns par
  exponentielle, douze cœurs). C'est exactement la faute de l'étape 8, qui s'est trompée d'un facteur trois en
  estimant depuis un chiffre non mesuré : le pas 0 devient donc une **mesure, et la seule chose que l'étape fait
  d'abord**. (b) Le plan supposait `silu_mul` réutilisable tel quel ; la lecture de `metal_device.h` montre qu'il
  **écrit dans la porte**, que la passe arrière doit garder intacte — il faut une variante à trois opérandes, et
  `silu_mul_half` en donne le modèle.
- **Deuxième relecture — ce qui manquait.** Trois ajouts. (a) **Le critère de justesse peut tomber
  légitimement** : `exp` du GPU n'a pas à donner le dernier bit de `std::exp`. C'est la première fois du chantier,
  et sans l'avoir écrit d'avance on prendrait un écart normal pour un bug, ou l'inverse — d'où un test du noyau
  **avant** son emploi, et un seuil chiffré de remplacement. (b) Le danger que le fichier `.metal` est **partagé
  avec le moteur** : un noyau nouveau, jamais de retouche à l'existant. (c) La contrainte que les nouvelles phases
  somment toujours à 100 %, sans quoi le tableau afficherait 160 % et l'instrument perdrait toute valeur.
- **Troisième relecture — l'ordre et la coupe.** Le pas 0 est passé **devant** tout le reste et porte désormais
  sa propre section de vérification : dans la première version il était un préalable mentionné en passant, alors
  qu'il est le seul travail dont cette étape soit sûre. La règle « ne rien chronométrer dans une région
  parallèle », enfouie dans les risques, est remontée dans le pas 0 comme précaution numérotée, avec le rappel que
  le softmax est déjà mesuré en temps mural. Et la justification du pas 2 a été raccourcie à une phrase et
  conditionnée au pas 1 : écrire deux noyaux avant d'avoir mesuré le premier, c'est refaire l'étape 9.

## Ce que l'étape 10 a donné, pas 0 et pas 1 (2026-12-07)

**Pas 0, le relevé** (Gulliver 8.9.8 ; le profilage ne coûte rien : 1 017 tokens/s avec) — **travail élémentaire :
5,123 s sur un pas de 60,8 s, soit 8,4 %** :

| phase | secondes | part |
|---|---|---|
| `el:silu recalc` (le recalcul de `s` au retour) | **1,724** | **2,8 %** |
| `el:silu'` (dérivées de SiLU) | 0,728 | 1,2 % |
| `el:silu` (la porte, à l'aller) | 0,726 | 1,2 % |
| `el:rmsnorm` (quatre par couche) | 0,724 | 1,2 % |
| `el:ajouts` | 0,623 | 1,0 % |
| `el:rope` (quatre par couche) | 0,585 | 1,0 % |
| `el:embeddings` | 0,013 | 0,0 % |

**Pas 1, ce que le relevé a fait changer.** Le poste le plus lourd n'était pas celui qu'on visait : c'est un
**recalcul**, et il coûte **2,4 fois le calcul identique à l'aller** (1,724 s contre 0,726 s). La cause est la
mémoire : à l'aller, `g` et `u` sortent du GPU et sont chauds dans le cache ; au retour ils arrivent froids de la
garde (184 Mo pour les 28 couches), et la boucle lit 6,6 Mo par couche et par leçon pour en écrire 3,3.

Le pas 1 est donc devenu **garder `s` dans la garde** au lieu de le refaire, et non « porter la porte SiLU sur le
GPU » comme le plan le prévoyait : aucun noyau Metal à écrire, aucun risque sur la justesse (même formule, mêmes
entrées, donc le même bit), 92 Mo de mémoire en plus — moins du tiers de ce que `P` occupe déjà. Et l'astuce de
parité des tampons `s_[0]`/`s_[1]` de l'étape 7 **disparaît** : chaque couche ayant son `s`, plus personne ne
réécrit ce qu'un gradient de poids en vol est en train de lire. Une optimisation qui simplifie le code, ce qui est
rare.

**Justesse** : perte, accord et norme des gradients des pas 1, 5 et 10 **identiques chiffre pour chiffre**
(2,5451 / 51,75 % / 34,261 ; 2,0020 / 56,61 % / 11,202 ; 1,7901 / 60,80 % / 7,836), `verifier` inchangé
(6,97·10⁻⁷, 1,1·10⁻⁵, 1,26·10⁻¹²), test complet 0 échec.

**Vitesse : indiquée, pas établie.** Quatre tours alternés, témoin `ATELIER_S_GARDE=0` : A 982, 968, 969, 958
(969,25) ; B 1000, **703**, 1013, 992. Le 703 est une perturbation nette — la machine n'était pas calme (Unity à
262 % du processeur, charge de 4,0 à 6,2 pendant la séance). Sur les trois tours valides, B donne ~1 002, soit
**+3,3 %**, ce qui concorde avec les 2,8 % du relevé. **À refaire sur machine calme avant d'être affiché comme un
résultat** : écarter un tour sur quatre parce qu'il déplaît n'est pas une mesure, et ce chantier s'est déjà trompé
quatre fois en jugeant d'après moins que cela.

**Ce qui reste du travail élémentaire** : 3,4 s (5,6 %) en normalisations, rotations, porte, dérivées et additions.
Les porter sur le GPU demande des noyaux neufs dans un fichier **partagé avec le moteur** et menace le critère de
justesse au bit (l'exponentielle du GPU n'a pas à donner le dernier bit de `std::exp`). À faire après, et seulement
si le reste du chantier ne rapporte plus rien.

## Étape 11 — le pipeline des leçons (plan écrit le 2026-12-07, relu trois fois)

Plan écrit pendant que l'agent hebdomadaire occupe la machine (lundi 7 décembre, 8 h à ~minuit) : ni mesure ni
compilation ne sont possibles sans fausser son classement de la semaine. Tout ce qui suit vient donc de la lecture
du code et des relevés déjà pris.

### Ce que le terrain établit, mesuré

| Fait | Chiffre | Où |
|---|---|---|
| Le processeur **attend le GPU**, bloqué à ne rien faire | **24,243 s sur 61,219 s, 39,6 % du pas** | relevé 8.9.8 |
| …dont à l'aller (`att:mlp g,u` 6,319 + `att:voc av` 3,150 + `att:mlp down` 3,137) | **12,606 s** | idem |
| …dont au retour (`att:mlp ar1` 5,337 + `ar2` 4,025 + `att:voc ar` 2,267) | 11,629 s | idem |
| L'attention tête par tête, temps mural | 4,938 s à l'aller, 5,447 s au retour, **17,1 %** | idem |
| Le travail élémentaire resté au processeur | 3,4 s, 5,6 % | idem, après la 8.9.8 |
| Les 16 leçons d'un lot sont traitées **l'une après l'autre** | `eleve.cpp` l. 1757 à 1777 | lecture |
| Un seul jeu de tableaux de travail, un seul objet `calcul` | `forward_batch b;` l. 1622 | lecture |

**Le fait qui commande l'étape** : les 16 leçons d'un lot sont *mathématiquement indépendantes*. Chacune lit les
mêmes poids, que rien ne modifie avant la fin du lot, et n'écrit que dans ses propres tableaux et dans
l'accumulateur `d.all`. Rien n'oblige à les faire l'une après l'autre — c'est seulement ainsi que le code est
écrit. Les 24,2 s d'attente sont donc du temps de processeur disponible, et le travail de la leçon suivante est là,
prêt, sans aucune dépendance.

### La difficulté qui décide de toute la conception : la justesse au bit

`d.all` s'accumule leçon après leçon : `dW += l1`, puis `+= l2`, … Deux leçons en vol **réassocient cette somme**,
et une somme flottante réassociée ne donne pas le même dernier bit. Le critère qui a protégé les dix étapes
précédentes tomberait — non par un bug, mais par construction. Trois conceptions, et leur prix :

| | Conception | Justesse au bit | Mémoire | Ce qu'elle recouvre |
|---|---|---|---|---|
| (a) | Deux accumulateurs `d`, sommés à la fin du lot | **perdue** (somme de 16 termes réassociée en deux moitiés) | +1,4 Go | tout |
| (b) | Un accumulateur, accumulations sérialisées dans l'ordre des leçons | gardée | +184 Mo | presque rien : les accumulations *sont* le travail GPU |
| (c) | **Ne recouvrir que la passe avant** de la leçon suivante | **gardée, intacte** | +184 Mo | les 12,6 s d'attente de l'aller et les 4,9 s d'attention de l'aller |

**(c) est retenue**, et la raison est nette : la passe avant **n'écrit rien dans `d.all`**. Elle ne remplit que la
garde de sa propre leçon. La passe avant de la leçon *i+1* peut donc tourner pendant la passe arrière de la leçon
*i* sans toucher à un seul accumulateur partagé, et l'ordre d'accumulation reste exactement celui d'aujourd'hui.
On garde le critère fort et on vise les deux tiers du gisement : c'est le bon marché.

(a) n'est pas écartée pour toujours : elle devient le pas 3, avec un seuil chiffré écrit d'avance, *si et seulement
si* (c) a gagné.

### Pas 0 — mesurer l'occupation du GPU, avant d'écrire une ligne

**L'hypothèse de cette étape peut être fausse**, et c'est le premier point à régler. Si le GPU est déjà occupé
100 % du temps, recouvrir ne gagne rien : la passe avant de *i+1* enverrait ses produits dans une file déjà pleine
et ne ferait que **retarder** ceux de la passe arrière de *i*, qui sont sur le chemin critique. On aurait déplacé
l'attente, pas supprimée. L'étape 9 s'est trompée exactement comme cela, en estimant au lieu de mesurer.

Metal donne la réponse directement : un `MTLCommandBuffer` achevé expose `GPUStartTime` et `GPUEndTime`. Leur
différence est le temps où le GPU a **réellement calculé** cet envoi.

**Ce que la lecture du code a changé, avant d'écrire une ligne** : le pont existe **déjà**. `gpu_milliseconds()`
(`metal_device.h` l. 353, `gulliver_mtl_gpu_milliseconds` en Swift l. 431) rend l'intervalle du début du premier
envoi au bout du dernier d'une passe, en millisecondes. **Aucune ligne de Swift n'est à écrire** : le pas 0 se
réduit à trois insertions dans `eleve.cpp`. Et `attendre_gpu()` fait `cmd_.reset()` après `finish()` (l. 607),
donc un objet de commandes ne sert qu'à **une** passe : pas de double comptage à craindre.

1. Deux compteurs atomiques à côté de `mural_tetes`, remis à zéro par `oublier_profil_mm()` comme les autres.
2. Dans `attendre_gpu()`, après `finish()` : `gpu_ns += gpu_milliseconds() · 10⁶`, sous `profil_mm` seulement —
   un appel par attente (≈ 17 900 par pas) ne doit pas entrer dans les mesures de vitesse.
3. L'affichage à la fin du relevé, à côté du temps mural des têtes.

**Réserve à écrire d'avance** : l'intervalle du premier début à la dernière fin **compte les trous** d'une même
passe, ceux où le GPU attend que le processeur encode la suite. Le chiffre obtenu est donc un **majorant** de
l'occupation — et c'est le bon sens pour décider : si même ce majorant laisse de la place, elle est réelle.
Précaution de chantier : `attendre_gpu()` n'est appelé que depuis les parties séquentielles de `avant` et
`arriere`, jamais d'une région parallèle, donc rien n'est chronométré là où ce serait faux.

**Ce que la mesure décide** :

| Occupation mesurée | Décision |
|---|---|
| ≳ 90 % | le GPU est saturé : l'étape **se referme au pas 0**, comme la 9, et le vrai sujet devient de *rendre* du travail au processeur inoccupé — ce qui est l'inverse de tout le chantier, et un résultat en soi |
| 50 à 90 % | il y a de la place : le pas 1 vaut la peine, et le gain attendu se borne par le temps libre du GPU |
| ≲ 50 % | large place ; le pipeline devrait rapporter près des 12,6 s |

Cet instrument reste de toute façon, gagnant ou perdant : il répond aussi au problème ouvert 1.7 (le relevé ne voit
plus les produits portés sur le GPU), et aucune étape future ne pourra plus deviner l'occupation du GPU.

### Pas 1 — la passe avant de la leçon suivante, pendant la passe arrière de la leçon courante

**Ce que ça touche**, dans l'ordre :

1. `eleve.cpp`, la structure `calcul` : ses tableaux de travail (`x_`, `g_`, `z_`, `sel_`, `a_`, `da_`, `rows_`,
   `T_`) deviennent **deux jeux**, indexés par la parité de la leçon. Les poids `w` restent **partagés en
   lecture** : ils ne sont pas dupliqués, et c'est à vérifier ligne à ligne dans le constructeur avant d'écrire
   quoi que ce soit — si `calcul` possédait une copie des poids, l'étape coûterait 1,4 Go et non 184 Mo.
2. La boucle du lot (l. 1750 à 1777) : elle garde l'ordre `cibles → avant → perte → arriere` pour la leçon *i*,
   mais lance la **passe avant de *i+1*** sur un fil à part, au moment où la passe arrière de *i* commence.
3. Un seul fil supplémentaire, et une seule synchronisation : la passe arrière de *i+1* attend que sa passe avant
   soit finie. Pas de file de tâches, pas de pool : le pipeline a une profondeur de deux, et rien de plus.
4. Témoin : `ATELIER_PIPELINE=0` revient au comportement séquentiel **dans le même binaire**, sans quoi aucune
   mesure ne vaut (règle du chantier : un relevé dit où va le temps, jamais si un changement gagne).

**Ce qui pourrait casser ailleurs** :

1. **Deux fils appellent `produit_gpu`.** Les envois Metal des deux leçons s'entrelaceraient dans la file
   sérielle. C'est le risque principal, et il est double : correction (deux fils qui encodent dans le *même*
   command buffer est une faute, et `metal_device.h` l. 98 le dit : « Un seul thread utilise un objet à la fois »)
   et vitesse (les envois de l'aller de *i+1* retardent ceux du retour de *i*). **Vérifié avant d'écrire ce plan** :
   `metal_device::begin()` (l. 363) rend un objet `commands` **neuf**, en `unique_ptr`, donc deux leçons peuvent
   chacune tenir la sienne ; il n'y a pas de pas 1 bis. Mais `cmd_` est aujourd'hui un **membre unique** de la
   structure de calcul (l. 535, employé l. 579) : il passe au jeu, comme les tableaux. La file `MTLCommandQueue`,
   elle, reste partagée — c'est permis, et sa sérialité ne fait que borner le gain, sans fausser un résultat.
2. **La mémoire.** +184 Mo pour la seconde garde, plus les tampons GPU du second jeu. L'entraîneur en prend déjà
   plusieurs gigaoctets ; à relever avant et après (`footprint`), et à comparer aux 64 Go de la machine, sachant
   que le service de l'humain tourne à côté avec ses modèles chargés.
3. **`verifier` et `comparer`** n'emploient qu'une leçon : ils ne verront rien du pipeline, donc ils ne le
   valident pas. Leur rôle reste de prouver que le calcul d'une leçon n'a pas changé.
4. **Le gain peut être nul même avec de la place sur le GPU** : la passe avant du processeur et la passe arrière du
   processeur se disputeraient les mêmes cœurs. Les deux emploient `dispatch_apply` sur tous les cœurs ; deux
   régions parallèles concurrentes ne vont pas deux fois plus vite. C'est la raison pour laquelle le gain attendu
   n'est pas 12,6 s mais la part de ces 12,6 s où le processeur est *bloqué*, et elle seule.

### Pas 2 — l'attention tête par tête, s'il reste quelque chose à prendre

Les 10,4 s de l'attention (17,1 %) tournent à quelques centaines de GF/s quand le GPU groupé en fait 2 324. Mais y
porter l'attention demande un **softmax causal en Metal**, qui n'existe nulle part, et dont l'`exp` ne rendra pas
le dernier bit de `std::exp` : le critère fort tomberait, comme le pas 2 de l'étape 10 l'avait déjà prévu. À ne
regarder qu'après le pas 1, et seulement si le pas 0 a montré de la place sur le GPU : sinon c'est doublement
inutile.

### Critères vérifiables

1. `atelier_eleve verifier` rend les mêmes écarts qu'aujourd'hui : dur 6,97e-07, doux 1,1e-05, mélange 0 et
   1,26e-12.
2. Les dix premiers pas donnent la perte, l'accord et la norme des gradients **identiques chiffre pour chiffre**
   à la version d'avant (`loss 2.5451, agreement 51.75 %, gradient norm 34.261` au pas 1).
3. Mesure alternée A/B, quatre tours, **machine calme** (`sysctl -n vm.loadavg` relevé, agent hebdomadaire arrêté),
   témoin `ATELIER_PIPELINE=0`.
4. Test complet de Gulliver : 0 échec.
5. Le pas 0 affiche une occupation du GPU, et ce chiffre entre dans le relevé pour de bon.

### Les trois relectures

- **Première relecture — les faits.** Deux corrections. (a) La première version attaquait l'attention tête par
  tête, parce que c'est le poste le plus visible du relevé (17,1 % à 139 GF/s). C'était viser la mauvaise cible :
  le relevé dit aussi que le processeur **attend 39,6 % du temps**, et un calculateur qui attend ne gagne rien à
  ce qu'on lui enlève du travail. Le sujet de l'étape est donc le temps mort, pas le débit. (b) La première
  version écrivait « deux accumulateurs de gradients » sans voir que cela réassocie la somme des 16 leçons et perd
  le critère de justesse au bit : la conception (c), qui ne recouvre que la passe avant, le garde **intact** parce
  que la passe avant n'accumule rien. Ce n'est pas un détail, c'est ce qui choisit la conception.
- **Deuxième relecture — ce qui manquait.** Trois ajouts. (a) **Le pas 0 n'existait pas** : le plan supposait de la
  place sur le GPU. Si le GPU est saturé, toute l'étape est vaine et l'entrelacement des envois rendrait même les
  choses pires. `GPUStartTime`/`GPUEndTime` donnent la réponse en une mesure, et l'instrument sert à tout le
  chantier. (b) **Deux fils qui appellent `produit_gpu`** : rien dans le plan ne disait comment deux leçons
  partagent la file Metal, alors que c'est le point où le code peut être faux et pas seulement lent ; d'où la
  vérification préalable de `metal_device.h` et le pas 1 bis éventuel. (c) **La concurrence des cœurs** : les deux
  passes emploient tous les cœurs, donc le gain se borne au temps *bloqué*, pas au temps de la passe avant. Sans
  cette borne écrite, on aurait annoncé 12,6 s et trouvé beaucoup moins, comme l'étape 8 l'a fait d'un facteur
  trois.
- **Troisième relecture — l'ordre et la coupe.** Le tableau des trois conceptions est remonté **avant** les pas,
  parce qu'il contient la décision ; dans les deux premières versions il était enterré au milieu du pas 1, où on
  l'aurait lu après avoir déjà commencé à coder. La description de l'attention tête par tête, qui occupait une
  page avec ses GF/s par site, est réduite au pas 2 en quatre lignes et conditionnée deux fois (après le pas 1,
  et seulement si le GPU a de la place) : la détailler maintenant, c'est refaire l'erreur de l'étape 9, qui a
  écrit le code de deux variantes avant d'avoir mesuré la première. Enfin la ligne « ce que la mesure décide » est
  devenue un tableau à trois branches, dont une **referme l'étape** : un plan qui n'a pas de branche d'abandon
  n'est pas un plan, c'est une intention.


## La validation du pipeline sur une époque entière (2026-12-07)

Les dix premiers pas ne prouvaient pas les 570. Deux entraînements complets ont été tentés et **coupés tous deux
vers 42 minutes** (aux pas 567 puis 561 sur 570) : ni plantage (aucun rapport de diagnostic), ni le surveillant
(`/build/macos-gulliver/bin/` est dans sa liste de protégés et son journal ne note aucun arrêt), mais une limite de
durée de l'environnement d'exécution de la session. Elle n'a pas été contournée.

La preuve a donc changé de forme : **une époque entière, 285 pas, 4 560 leçons**, avec et sans pipeline, en deux
exécutions tenant chacune dans la limite.

| | Sans pipeline | Avec |
|---|---|---|
| Durée | 15 h 44 → 16 h 15, **31 min** | 16 h 15 → 16 h 36, **21 min** |
| Tokens/s au pas 285 | 973 | 1 446 |
| Les 285 lignes (perte, accord, norme) | — | **identiques chiffre pour chiffre** |
| Les 6 validations intermédiaires | — | **identiques** |

Ce que cela couvre que les dix pas ne couvraient pas : les deux parités de jeu de tableaux sur 285 alternances,
4 560 passes avant et arrière, et six évaluations sur les leçons de contrôle. Il ne manque que les trois derniers
pas de la seconde époque, et l'écriture du GGUF — que l'humain peut obtenir en une commande dans son Terminal,
sans limite de durée, l'empreinte attendue étant celle de l'élève 4
(`dbdd1b14ded47d711cc650667a11628bb271e129de21eb2ba4f383148b521784`).

À noter : 973 tokens/s sur une époque entière contre 1 040 sur dix pas, pour la **même** version. Les leçons n'ont
pas toutes la même longueur, et dix pas n'en voient que 160 sur 4 560. Un chiffre de dix pas sert à comparer deux
versions dans la même séance, jamais à annoncer une vitesse absolue — ce qui vaut aussi pour tous les chiffres de
ce chantier.

## Le chantier X9 de bout en bout, après onze étapes : **×2,82** (2026-12-07)

Les deux binaires mesurés en alternance dans la même séance, A = 8.6.1 (avant le chantier), B = 8.10.0 :

| | A, 8.6.1 | B, 8.10.0 |
|---|---|---|
| Tours | 547 · 551 · 544 · 551 | 1 504 · 1 561 · 1 551 · 1 564 |
| **Moyenne** | **548,25** | **1 545** |

**×2,82**, sans chevauchement des plages (A au plus 551, B au moins 1 504). Perte, accord et norme des gradients
**identiques chiffre pour chiffre** entre les deux binaires : onze étapes, dont le transport de blocs entiers de
calcul sur le GPU et un changement de concurrence, sans déplacer un bit. Un pas d'entraînement complet passe ainsi
d'environ 1 h 45 à une quarantaine de minutes.

À noter : B donne 1 545 ici contre 1 447,75 dans la mesure du pas 1. Les deux sont justes dans leur séance — les
tours de A durent 143 s ici contre 84 s là, ce qui change l'échauffement de la puce entre deux tours de B. C'est
pourquoi un chiffre ne vaut que comparé à son témoin **de la même séance**, et pourquoi les deux sont rapportés
tels quels plutôt qu'harmonisés.

## Ce que l'étape 11 a donné, pas 1 : **+39,1 %**, le plus gros gain du chantier (2026-12-07)

Quatre tours alternés, machine calme au départ (charge 2,9), témoin `ATELIER_PIPELINE=0` dans le même binaire :

| | A, séquentiel | B, pipeline |
|---|---|---|
| Tour 1 | 1 042 | 1 467 |
| Tour 2 | 1 041 | 1 463 |
| Tour 3 | 1 039 | **1 490** |
| Tour 4 | 1 041 | 1 371 (charge montée à 7,2) |
| **Moyenne** | **1 040,75** | **1 447,75** |

**+39,1 %.** Le témoin est remarquablement stable (1 039 à 1 042, soit 0,3 % d'écart), ce qui rend la comparaison
nette ; et le **pire** tour du pipeline, mesuré sous une charge de 7,2, dépasse encore de 32 % le meilleur du
témoin. Justesse **identique chiffre pour chiffre** aux quatre tours (`loss 1.7901, agreement 60.80 %, gradient
norm 7.836`), `verifier` inchangé (6,97e-07, 1,1e-05, 0, 1,26e-12).

**Pourquoi cela marche si bien** : le pas 0 avait mesuré 23,949 s d'attente du processeur sur un pas de 59,288 s.
Le pipeline en récupère l'essentiel — 84 s de pas deviennent 67 s —, et l'explication tient en une phrase : pendant
que la passe arrière d'une leçon attend le GPU, les cœurs sont **libres**, et la passe avant de la leçon suivante
n'a besoin de rien de ce que la courante produit.

**Ce que le résultat doit à la conception (c)** : n'avancer que la passe avant a gardé la justesse au bit sans
aucune précaution particulière, parce que la passe avant n'écrit rien dans l'accumulateur de gradients. Les seize
contributions s'y ajoutent toujours dans l'ordre des leçons. Aucun verrou, aucune somme réassociée, aucun seuil de
tolérance à négocier : le critère fort du chantier est passé intact à travers un changement de concurrence, ce qui
est rare et ne doit rien au hasard — c'est le tableau des trois conceptions, écrit avant la première ligne de
code, qui l'a obtenu.

**Un détail qui mérite d'être noté** : la première version écrite déréférençait le second jeu de tableaux quand le
pipeline était éteint (la parité des leçons désignait un objet non alloué). Le témoin aurait planté au deuxième
tour de mesure, et sans témoin il n'y a pas de résultat. Relire son propre code avant de compiler l'a trouvé.

## Ce que l'étape 11 a donné, pas 0 (2026-12-07)

**Le GPU n'est occupé qu'à 54,6 % du temps, et c'est un majorant.** Relevé sur dix pas, machine calme (charge 1,75
au départ, 2,82 à la fin, agent hebdomadaire terminé à 13 h 14) :

| Ce que le relevé dit | Secondes | Part du pas |
|---|---|---|
| **Le GPU a calculé** (majorant : les trous d'une même passe y sont comptés) | **32,361** | **54,6 %** |
| Le processeur a **attendu** le GPU | 23,949 | 40,4 % |
| …donc le processeur a **travaillé** | 35,339 | 59,6 % |
| L'attention tête par tête, temps mural | 10,354 | 17,5 % |
| Le travail élémentaire restant | 3,403 | 5,7 % |
| Le pas, temps mural | 59,288 | 100 % |

18 400 passes attendues, de **1,759 ms** en moyenne.

**La décision est donc le pas 1**, dans la branche « 50 à 90 % » du tableau écrit d'avance : il y a de la place sur
le GPU, et elle est large. Le calcul qui borne l'espoir : si le travail du processeur (35,3 s) et celui du GPU
(32,4 s) se recouvraient parfaitement, le pas prendrait **35,3 s au lieu de 59,3** — ×1,68. Les dépendances à
l'intérieur d'une leçon l'interdisent, et c'est précisément ce que le pipeline des leçons contourne : les 16
leçons d'un lot n'ont aucune dépendance entre elles.

**Ce que ce chiffre dit aussi, et qu'il faut écrire** : porter *davantage* de calcul sur le GPU n'est plus le
sujet. Le GPU est libre 45 % du temps et le processeur bloqué 40 % : le chantier a changé de nature à cette étape,
et l'attention tête par tête (17,5 %) n'est plus la cible qu'elle paraissait être au relevé de la 8.9.8.

**Vérifications** : `verifier` rend les mêmes écarts (dur 6,97e-07, doux 1,1e-05, mélange 0 et 1,26e-12) ; les dix
premiers pas donnent `loss 1.7901, agreement 60.80 %, gradient norm 7.836`, identiques chiffre pour chiffre. Le
relevé ne coûte rien de mesurable : 1 042 tokens/s **avec** l'instrument.

**Ce que la lecture du code a épargné** : le plan prévoyait d'écrire le compteur en Swift. Le pont existait déjà
(`gpu_milliseconds()`), et `cmd_.reset()` garantissait l'absence de double comptage : le pas 0 a tenu en trois
insertions dans `eleve.cpp`, dont aucune hors du relevé (`profil_mm`). Une étape de ce chantier sur deux aurait été
plus courte en lisant le code avant d'écrire le plan.

## Ce que l'étape 9 a donné : un résultat négatif, et trois mesures qui l'expliquent (2026-12-07)

**Le partage d'un produit entre les deux calculateurs ne paie pas.** Deux variantes essayées, les deux mesurées en
alternance dans le même binaire et la même séance :

| variante | A, tout au GPU | B, partagé | verdict |
|---|---|---|---|
| **par lignes** (`ATELIER_PART_CPU`), balayage 0,15 / 0,25 / 0,35 / 0,45 | 1000, 997 (998,5) | 975,5 / 984,5 / 964 / 969,5 | **perd 1,4 à 3,5 %**, sans chevauchement |
| **par produit** (la porte au GPU, la montée au processeur) | 1002, 999, 990, 987 (994,5) | 976, 992, 988, 989 (986,25) | **ne gagne pas** ; les séries se chevauchent |

Justesse **identique chiffre pour chiffre** dans tous les cas (perte 1,7901, accord 60,80 %, norme 7,836 au pas 10 ;
pas 1 et 5 vérifiés aussi), `verifier` inchangé : la prédiction du banc (écart relatif **0,0e+00** entre le produit
du processeur et celui du GPU) s'est vérifiée, les deux implémentations donnent le même bit.

Le code du partage est **retiré**. Ce qui reste du travail : deux mesures nouvelles dans le banc des formes, et
quatre chiffres qui valent plus que le gain manqué.

### Les trois explications fausses, écartées par la mesure

1. **« C'est la latence des envois. »** Le pas de dix leçons fait environ 18 000 attentes du GPU pour 24,78 s, soit
   1,36 ms chacune : s'il s'agissait d'un péage fixe, le partage ne pouvait rien y faire et il fallait envoyer
   moins souvent. Mesure ajoutée au banc : une liste de commandes **vide**, commitée et attendue, coûte
   **0,015 ms**. Les 18 000 attentes du pas en représentent 0,27 s, soit 0,4 % — pas 8,6 s comme l'hypothèse le
   voulait. **Écartée, et d'un facteur trente.**
2. **« C'est la bande passante. »** Le MLP d'une couche lit 8 Mo de poids et écrit 3,2 Mo en une milliseconde :
   13 Go/s, 26 Go/s si les deux calculateurs le font ensemble, sur les 258 Go/s de la machine. **Écartée par le
   calcul**, et confirmée par le point suivant.
3. **« Deux calculs de plein régime ne s'additionnent pas sur cette puce. »** C'était l'hypothèse la plus
   séduisante, parce qu'elle expliquait aussi pourquoi les étapes 7 et 8 **avaient** gagné : elles recouvraient le
   GPU avec l'attention du processeur, qui ne va qu'à 136 GF/s et laisse donc du budget. Mesure ajoutée au banc,
   sur la forme de la porte et de la montée (400 × 2048 × 1024), chacun chronométrant sa propre boucle :

   | | en solitaire | les deux en même temps |
   |---|---|---|
   | processeur | 1 824 GF/s | 1 723 GF/s (−5,5 %) |
   | GPU | 1 662 GF/s | 1 490 GF/s (−10,4 %) |
   | **somme** | — | **3 213 GF/s**, soit **×1,76** le meilleur des deux seul |

   **Écartée** : la concurrence s'additionne très bien, le budget partagé ne prélève que 5 à 10 %.

### La vraie explication : un envoi groupé vaut mieux que deux envois partagés

Les vitesses **dans l'entraînement**, relevées par site d'appel (`ATELIER_PROFIL=1`, et le témoin `ATELIER_GPU=0`
pour le processeur) :

| qui | ce qu'il fait au site de la porte et de la montée | temps par visite | débit |
|---|---|---|---|
| GPU | les **deux** produits, dans un seul envoi | 1,48 ms | **2 324 GF/s** |
| processeur | les deux produits, l'un après l'autre | 2,00 ms | 1 471 et 1 796 GF/s |

Le GPU fait 2 324 GF/s sur ces deux produits enchaînés, là où le banc ne lui en trouve que 1 662 sur un produit
isolé : **deux produits dans un même envoi vont plus vite que le même travail en deux fois**, parce que le GPU les
enchaîne sans retomber à zéro entre eux. Lui en retirer un, c'est donc ralentir celui qui reste. Le compte
devient :

- avant : 3,44 GFLOP à 2 324 GF/s = **1,48 ms** ;
- après partage : le GPU garde 1,72 GFLOP mais à ~1 490 GF/s (seul dans son envoi, et concurrent) = 1,15 ms ; le
  processeur fait l'autre à ~1 723 GF/s = 1,00 ms ; le site prend donc **1,15 ms**.

Soit 2,4 % espérés au mieux, c'est-à-dire **dans le bruit de la machine** (3 % d'écart entre deux séances). La
mesure dit non, et l'arithmétique, une fois les bons chiffres dedans, dit la même chose.

### Ce que l'étape 9 apprend, et qui vaut mieux que son gain manqué

1. **Grouper fait gagner, partager fait perdre.** Le levier n'est pas de donner au processeur une part du travail
   du GPU, mais de mettre **plus de travail dans un même envoi**, pour que le GPU l'enchaîne à son débit groupé.
   Cela désigne l'étape suivante : porter les opérations élémentaires (la porte SiLU à l'aller, sa dérivée au
   retour) pour que `porte, montée → SiLU → descente` ne fasse **qu'un envoi** au lieu de deux séparés par un
   aller-retour sur le processeur. C'était l'« étape 5 », jugée non prioritaire ; elle le redevient, non pour le
   coût de ces opérations mais pour les envois qu'elles coupent.
2. **Le banc des formes ne dit pas où mettre un calcul.** À cinq essais il est franchement faux : un passage a
   donné ×1,72 puis ×0,71 pour **deux cas de dimensions identiques** (400 × 1024 × 1024) — et c'est ce banc-là,
   à cinq essais, qui a fondé les conclusions de l'étape 0 (×1,85 au MLP, ×0,86 à l'attention). À dix essais il
   est stable mais toujours biaisé des deux côtés : il **flatte le processeur** (dix fois le même produit sur les
   mêmes opérandes, poids chauds dans le cache, ce qui n'existe pas à l'entraînement où chaque couche a ses 25 Mo)
   et il **dessert le GPU** (un produit isolé par envoi, jamais le groupe). Aujourd'hui il donne ×0,91 au MLP et
   ×0,70 à l'attention, là où l'entraînement réel a gagné 28,9 % puis 22,9 % en portant justement ces calculs.
3. **Un relevé pris dans l'entraînement vaut tous les bancs.** Les deux chiffres qui ont tranché — 2 324 GF/s pour
   le GPU sur le site groupé, 2,00 ms pour le processeur sur le même site — viennent du relevé par site d'appel,
   pas du banc.

## Étape 8 — les gradients de poids de l'attention au GPU, en vol (plan écrit le 2026-12-07, relu trois fois)

**L'idée, et pourquoi elle n'était pas visible avant l'étape 7.** Les quatre projections de l'attention restent sur
le processeur depuis l'étape 0, et pour une bonne raison : sur des matrices carrées de 1 024, le GPU **perd 15 %**.
Cette comparaison supposait pourtant quelque chose qui n'est plus vrai — que le temps passé par le GPU est du temps
pris au processeur. Depuis l'étape 7, ce n'est plus le cas pour un calcul que personne n'attend : il se fait pendant
que le processeur travaille, et **un calcul 15 % plus lent qui ne coûte rien est meilleur qu'un calcul rapide qui
occupe le seul cœur disponible**.

Or la passe arrière de l'attention contient exactement ce genre de calcul : les quatre gradients de poids
(`dW_q`, `dW_k`, `dW_v`, `dW_o`), que rien ne lit avant la fin du lot. Ils sont aujourd'hui calculés par Accelerate,
sur le chemin du processeur.

**Ce que ça peut valoir.** Les projections de l'attention pèsent 22,9 % du temps pour douze produits (quatre à
l'aller, quatre gradients d'activations et quatre gradients de poids au retour), tous de taille voisine. Les quatre
gradients de poids valent donc environ **7,6 % du pas**, à retirer du processeur. Le GPU les fera en 15 % de plus,
soit 8,8 % de son côté — et il travaille aujourd'hui 41 % du temps du pas, contre 59 % au processeur. Après : GPU
environ 50 %, processeur environ 51 %. On approche donc **l'équilibre**, qui est la limite de ce procédé : au-delà,
le GPU devient le goulot et tout nouveau travail qu'on lui donne se paie plein tarif. Gain attendu : **5 à 7 %**,
et c'est le dernier gain facile de ce chantier.

**Ce qui doit changer dans le code.**

1. `dq`, `dk`, `dv` et `dO` sont des `std::vector<R>` **locaux à `arriere`**, donc hors de la mémoire du GPU. Ils
   deviennent des `atelier::tampon<R>` membres de `calcul`, comme l'étape 4a bis l'a fait pour les tableaux du MLP.
2. `G.xn`, le second opérande des quatre produits, est un `std::vector<R>` **de la garde**. Il devient un tampon lui
   aussi — et il n'a pas besoin d'être dédoublé, appartenant à la garde de sa couche, que personne d'autre ne touche.
3. Les quatre produits passent par `produit_gpu`, puis `envoyer_gpu()` : en vol, comme ceux du MLP.
4. **Le dédoublement.** `dq`, `dk`, `dv` et `dO` sont réécrits à la couche suivante. La question est : avant ou
   après la première attente de cette couche ? La passe arrière d'une couche commence par le MLP (`mlp ar1`, qui
   contient une attente), et l'attention vient **après**. Donc les `dq`… de la couche c sont réécrits après
   l'attente de `mlp ar1` de la couche c − 1, qui aura attendu les gradients en vol. **Aucun dédoublement
   nécessaire** — c'est le même raisonnement qui a dispensé `dg_` et `du_` au pas 3 de l'étape 7, et il faut le
   vérifier dans le code plutôt que le supposer, car il tient à un ordre qui pourrait changer.

**Le seuil.** `ATELIER_GPU_MIN` vaut 100 millions de termes. Un produit de l'attention sur une leçon de 400 tokens
fait 400 × 1 024 × 1 024 ≈ 419 millions : il passe. Mais une leçon de 100 tokens fait 105 millions, et une de 50 en
fait 52 — sous le seuil, donc sur le processeur. C'est le comportement voulu : pour une leçon courte, l'envoi ne se
rentabilise pas. À noter cependant, parce que cela veut dire que le gain mesuré dépend de la **distribution des
longueurs** du corpus, et qu'il sera plus faible sur un corpus de leçons courtes.

**Ce qui pourrait casser ailleurs.**

- **Le repli « tous ou aucun ».** Les quatre produits accumulent (`beta = 1`). Si l'un passe au GPU et qu'un autre
  échoue, le repli ne doit pas refaire le premier : c'est exactement le défaut trouvé à l'étape 4b, et la parade
  existe déjà — `gpu_possible()` pour les quatre d'abord, l'encodage ensuite.
- **La course dans `d.all`.** Pendant que le GPU accumule `dW_q`, le processeur accumule le gradient de la norme
  (`rmsnorm_back` écrit dans `d.p(cd.an)`) — tranche différente, aucun octet commun. L'attente garantie de fin de
  passe arrière protège le reste, et elle existe depuis l'étape 7.
- **La justesse.** Le passage d'Accelerate à MPS sur ces formes donne le **même résultat au bit près** (étape 0,
  cinq formes, écart relatif exactement 0). L'égalité chiffre pour chiffre doit donc tenir ; si elle ne tenait pas,
  ce serait le signe d'une erreur de dimension ou d'un tampon mal dédoublé, pas d'un arrondi.
- **La mémoire.** `dq`, `dk`, `dv`, `dO` en tampons : 4 × T × D flottants, soit 6,5 Mo pour T = 400. `G.xn` en
  tampon : T × D par couche, soit 46 Mo pour 28 couches — déjà alloué aujourd'hui, simplement déplacé dans la
  mémoire du GPU, qui est la même mémoire.

**Ordre d'exécution et contrôles.**

1. `dq`, `dk`, `dv`, `dO` et `G.xn` en tampons, **sans rien porter sur le GPU**. Pas de sûreté : dix pas identiques
   chiffre pour chiffre, et aucun changement de vitesse attendu (c'est le même calcul sur la même mémoire).
2. Les quatre gradients de poids par `produit_gpu` + `attendre_gpu` — donc **sans** recouvrement. Mesure attendue :
   légèrement plus lent (le GPU perd 15 % sur ces formes et l'on l'attend). C'est le contrôle qui prouve que le
   gain de l'étape vient bien du recouvrement et non du GPU.
3. `envoyer_gpu()` à la place : la vraie étape. Témoin `ATELIER_RECOUVRE=0`, quatre tours alternés.
4. Relevé par phase pour voir où le temps est allé, **sans en tirer de verdict** (règle du jour).
5. Test complet, documents, blog si l'étape le mérite.

### Les trois relectures de ce plan

**Première relecture — ce qu'elle a retiré.** Un pas qui portait aussi les **quatre projections avant** de
l'attention sur le GPU, puisque « les tampons y seront de toute façon ». Non : elles sont sur le chemin critique,
le GPU y perd 15 %, et on les attendrait. Ce serait reproduire l'erreur que l'étape 0 avait évitée, avec en plus
l'excuse de la commodité.

**Deuxième relecture — ce qu'elle a ajouté.** Le pas 2, qui mesure les quatre produits **attendus** avant de les
mettre en vol. Sans lui, un gain global ne dirait pas d'où il vient, et un gain nul ne dirait pas si c'est le
recouvrement qui ne marche pas ou le GPU qui est trop lent. Ajouté aussi la remarque sur le seuil et la longueur
des leçons : le gain de cette étape n'est pas une propriété du programme seul, mais du couple programme-corpus.

**Troisième relecture — ce qu'elle a changé.** Deux choses. (1) Le plan affirmait qu'aucun dédoublement n'était
nécessaire ; il dit maintenant que c'est à **vérifier dans le code**, parce que l'argument tient à l'ordre
« MLP puis attention » dans la passe arrière, qui n'est écrit nulle part comme une garantie et qu'un remaniement
futur pourrait inverser — avec, à la clé, un gradient silencieusement faux. (2) Le gain annoncé était « 7,6 % » ;
c'est la part retirée au processeur, pas le gain. Il dit maintenant 5 à 7 %, avec la raison : on approche
l'équilibre entre les deux calculateurs, et c'est là que ce procédé s'arrête de rapporter. Autant l'écrire d'avance
que de le découvrir comme une déception.

## Ce que l'étape 8 a donné (2026-12-07, Mac mini M5 Pro)

Les quatre gradients de poids de l'attention (`dW_o`, puis `dW_q`, `dW_k`, `dW_v`) sont calculés par le GPU et
laissés en vol ; le processeur enchaîne aussitôt sur `dO` et sur les trois `dxn`, qui sont le chemin critique. Les
quatre projections de l'**aller** restent sur le processeur : on les attend, et le GPU y est plus lent.

**Quatre tours alternés**, témoin `ATELIER_ATTN_DW=0`, charge 1,7 à 5,0 :

| Tour | A, sur le processeur | B, au GPU en vol |
|---|---|---|
| 1 | 812 tokens/s | 943 tokens/s |
| 2 | 758 | 995 |
| 3 | 821 | 992 |
| 4 | 803 | 997 |
| **Moyenne** | **798,5** | **981,75** |

**+22,9 %**, sans chevauchement (A entre 758 et 821, B entre 943 et 997). Justesse **identique chiffre pour
chiffre**, et `verifier` inchangé.

**Trois fois plus que le plan n'annonçait, et il faut le dire.** Le plan prévoyait 5 à 7 %, en raisonnant ainsi :
les quatre gradients valent environ 9 % du pas, le GPU les fera en 15 % de plus, et comme on approche l'équilibre
entre les deux calculateurs, une partie seulement sera gratuite. Le résultat est de 22,9 %. L'estimation était donc
fausse d'un facteur trois — et, pour la première fois de ce chantier, **dans le sens optimiste pour la réalité**,
alors que les quatre estimations précédentes avaient toutes surestimé le gain. Ce qui a été sous-estimé est la part
des quatre gradients de poids dans le travail du processeur : l'estimation les déduisait d'un relevé fait **avant**
que le MLP passe au GPU, et divisait ce relevé par douze produits supposés de coût égal. Une estimation qui repose
sur un relevé périmé n'est pas meilleure qu'une intuition.

**Ce que cette étape apprend, et qui vaut plus que ses 23 %.** L'étape 0 avait établi que le GPU **perd 15 %** sur
les matrices carrées de 1 024, et en avait conclu — à juste titre alors — de laisser les projections de l'attention
au processeur. Cette conclusion contenait une hypothèse muette : que le temps pris par le GPU est du temps pris au
processeur. Depuis l'étape 7, c'est faux pour tout calcul que personne n'attend. **Un calcul 15 % plus lent qui se
fait pendant que le processeur travaille vaut mieux qu'un calcul rapide qui occupe le seul cœur disponible.** La
comparaison « qui est le plus rapide sur cette forme » ne suffit donc plus à décider où mettre un calcul ; il faut
d'abord savoir si quelqu'un l'attend.

**L'état du chantier, vérifié de bout en bout** (même séance, quatre tours alternés, le binaire d'avant le chantier
gardé exprès) : A 550, 549, 541, 539 tokens/s (moyenne 544,75) ; B 1008, 997, 998, 1004 (moyenne **1 001,75**).
**×1,84, +83,9 %**, sans chevauchement, et les dix premiers pas **identiques chiffre pour chiffre** entre les deux
binaires — après huit étapes, cinq blocs de calcul portés sur le GPU, une réduction réécrite et huit calculs laissés
en vol.

## Étape 5 — les couches, passe arrière

Le vrai travail : les passes arrière n'existent pas en Metal dans Gulliver. Il faut les écrire — norme RMS, SiLU,
rotation, softmax de l'attention — et c'est ce que l'archive de dlib avait fait (phases 7 et 8, vérifiées contre des
différences finies à 7,8·10⁻⁶) : on lit son code à l'étiquette `archive/dlib-2026-12-03`, on ne le copie pas tel quel.

Ordre : un noyau, son contrôle, le suivant. Jamais deux noyaux non vérifiés en même temps.

Critère : pour chaque noyau, le gradient GPU contre le gradient processeur sur le même état, écart relatif ≤ 10⁻⁵ ;
et `atelier_eleve verifier` continue de passer (il reste en `double`, donc sur le processeur : c'est le juge de
dernier recours, qui ne doit jamais dépendre du GPU).

## Étape 6 — AdamW sur le GPU (**annulée le 2026-12-07** : le relevé par phase lui donne 0,5 % du temps, et 258 Go/s, c'est-à-dire la bande passante de la machine ; il n'y a rien à y gagner)

Le pas de l'optimiseur est une boucle sur tous les poids : lecture du gradient, deux moments, écriture du poids.
Aucun produit de matrices, mais beaucoup de mémoire parcourue — exactement ce qu'un GPU fait bien. À faire en
dernier, et seulement si la mesure montre qu'il pèse : la norme globale des gradients (bornée à 1) demande une
réduction sur tous les poids, donc une synchronisation de plus.

Critère : les poids après un pas, GPU contre processeur, écart relatif ≤ 10⁻⁶ (il n'y a pas de réassociation ici,
sauf dans la réduction de la norme).

## Ce qui reste sur le processeur, exprès

- `verifier` et tout le chemin `double` : Metal n'a pas de `double`, et ce contrôle doit rester indépendant du GPU.
- La lecture des leçons, la préparation des lots, l'écriture du GGUF de sortie.
- Tout produit sous le seuil de taille.

## Risques repérés

1. **Amdahl.** Si le vocabulaire ne pèse qu'un quart, l'étape 3 seule plafonne à ×1,35. Le plan le dit d'avance pour
   que le chiffre annoncé ne soit pas une déception.
2. **Une synchronisation par produit.** Le piège principal : du code processeur entre deux produits force un
   `finish()`. C'est pour cela qu'on porte des **blocs**, pas des appels.
3. **La mémoire.** `z_` fait `Rn × V` floats, soit plus de cent mégaoctets par leçon. Un tampon Metal de cette
   taille est permis (`max_buffer_bytes`), mais il faut le réutiliser d'une leçon à l'autre, pas le réallouer.
4. **Le résultat change au dernier chiffre.** Le GPU n'additionne pas dans le même ordre. Les tolérances sont donc
   écrites noir sur blanc à chaque étape, et l'accord final d'un entraînement complet est comparé, pas exigé
   identique.
5. **Ne pas recompiler pendant un entraînement.** Réécrire `atelier_eleve` pendant qu'il tourne le fait tomber.
   Un entraînement long et une compilation ne cohabitent pas ; au besoin, un dossier de build à part.
6. **Les produits par tête sont dans une région parallèle.** Quatre sites (l. 313, 325, 480-481, 491-492) vivent
   dans un `pour(H, …)` qui répartit les têtes sur les cœurs. Un `MTLCommandBuffer` n'est pas partageable entre
   fils : les porter n'est donc pas un remplacement mais une **restructuration** — sortir de la région parallèle et
   grouper les têtes en un seul produit par lot. Les matrices d'une tête à l'autre sont séparées par un pas
   constant (`hd` floats en colonnes), donc le produit groupé de MPS est peut-être utilisable tel quel ; à
   vérifier, car MPS n'admet pas n'importe quel `matrixBytes`. En attendant, ces quatre sites restent sur le
   processeur, où ils tournent déjà en parallèle.

## Critères vérifiables du chantier

- `atelier_eleve verifier` passe, inchangé, sur le processeur.
- Chaque noyau porté a son contrôle contre le chemin processeur, avec sa tolérance écrite.
- Un entraînement complet sur le GPU refait un élève dont l'accord de validation est à moins d'un demi-point de
  celui du chemin processeur.
- Le temps par pas est mesuré **en alternance** processeur / GPU, dans la même séance, machine au repos, charge
  relevée, et le gain est annoncé tel qu'il est — y compris s'il est décevant.

---

## Les trois relectures

**Première relecture — ce qu'elle a supprimé.** Le plan disait d'abord : « remplacer les 30 appels de `mm` par le
`gemm` Metal ». Supprimé. Entre deux produits, l'entraîneur fait des normes, des SiLU, des rotations et des softmax
sur le processeur ; chaque produit porté seul imposerait d'attendre le GPU, puis de repartir. On ne porte donc pas
des appels mais des **blocs** qui se suivent. Supprimée aussi l'idée de copier les poids vers le GPU : la mémoire
est unifiée, et `allocate` rend une adresse que le processeur lit directement — d'où l'étape 2, qui n'est plus un
portage mais un allocateur.

**Deuxième relecture — ce qu'elle a ajouté.** L'étape 0. En estimant les FLOPs, le bloc du vocabulaire tombe à
environ un quart du travail, pas à la majorité comme je le croyais après le rejeu des leçons. Si c'est vrai, l'étape
3 seule plafonne à ×1,35 et le chantier se joue dans les couches. Comme l'estimation ne vaut pas une mesure, le plan
commence maintenant par instrumenter le chemin processeur et classer les 30 sites — et il **bifurque** selon le
résultat au lieu de suivre un ordre décidé d'avance. Ajoutés aussi : le seuil de taille sous lequel le processeur
reste le plus rapide, et la mention explicite de ce qui reste sur le processeur exprès.

**Troisième relecture — ce qu'elle a changé.** Le critère de réussite. Il disait « les produits de matrices passent
sur le GPU » : c'est une description du travail, pas un résultat. Il dit maintenant « le temps par pas, en mesures
alternées », ce qui peut condamner une étape pourtant finie — et c'est le but. Changé aussi l'ordre interne de
l'étape 1, qui garde `false, true` par défaut pour qu'aucun appelant du moteur ne bouge, et le détail du risque 5,
appris à mes dépens aujourd'hui : on ne recompile pas un programme qui tourne.
