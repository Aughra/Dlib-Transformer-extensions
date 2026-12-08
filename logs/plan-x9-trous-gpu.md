# Plan de codage — localiser les trous du GPU (chantier X9, suite du relevé du 2026-12-08)

Le relevé encadre maintenant l'occupation du GPU : **62,0 à 91,7 %** du pas (Gulliver 9.0.1). L'écart entre les
deux bornes, **~29 % du pas**, est le temps où le GPU a fini un tampon de commandes et attend le suivant de la même
passe. Ce plan sert à savoir **où** ce temps se trouve, pour trancher entre les deux gisements que la feuille de
route énumère sans les hiérarchiser.

Plan relu trois fois ; ce que chaque passe a changé est dit à la fin. Non envoyé en relecture.

## L'hypothèse, écrite d'avance pour pouvoir être réfutée

Les trous se concentrent après les envois de **`dW_gate`/`dW_up`** (`eleve.cpp:1096`) et de **`dW_o`**
(`eleve.cpp:1114`), c'est-à-dire aux deux endroits où le code dit lui-même, en commentaire, que « pendant ce temps,
le processeur fait toute l'attention de la couche ». Si c'est vrai, **les deux gisements n'en font qu'un** : le GPU
chôme 29 % du pas *parce que* le processeur passe 31,9 % du sien dans l'attention tête par tête, qui ne lui donne
rien à faire. Grouper les envois ne servirait alors à rien — il n'y a rien à grouper, le processeur n'a pas encore
produit la suite — et la seule issue serait de donner l'attention au GPU.

Si au contraire les trous sont répartis, ou concentrés ailleurs (par exemple sur `dE voc`, hors des couches), alors
le groupement des envois est un gisement à part, sans noyau Metal à écrire, et il passe en premier.

## Les cinq sites d'envoi sans attente

| Site | Ligne | Ce qui part au GPU | Ce que le processeur fait ensuite |
|---|---|---|---|
| `dE voc` | 993 | gradient des embeddings | les 28 couches de la passe arrière |
| `dW down` | 1056 | `dW_down` | la dérivée de la porte, les gradients d'activations |
| `dW g,u` | 1096 | `dW_gate`, `dW_up` | **toute l'attention de la couche** (commentaire du code) |
| `dW o` | 1114 | `dW_o` | `dO`, puis **l'attention tête par tête** |
| `dW qkv` | 1158 | `dW_q`, `dW_k`, `dW_v` | les trois `dxn`, chemin critique |

## Ce qu'il faut écrire

1. **`gulliver/engine/metal_device.swift`** — `gulliver_mtl_gpu_gaps(c, out, max) -> Int` : pour chaque paire de
   tampons consécutifs de `sent`, le trou `suivant.gpuStartTime − précédent.gpuEndTime`, en millisecondes, dans
   l'ordre d'envoi ; rend le nombre écrit, borné par `max`. Pour *n* tampons, *n−1* trous : le dernier n'a pas de
   trou après lui, et une erreur d'un cran attribuerait chaque trou au mauvais site.
2. **`gulliver/engine/metal_device.cpp` et `.h`** — `long commands::gpu_gaps(double* out, long max) const`. On
   **ne touche pas** à la signature de `flush()` : le moteur l'emploie aussi, et le C++ connaît déjà l'ordre de ses
   propres envois.
3. **`gulliver/atelier/eleve.cpp`** :
   - un petit tableau `sites_` des sites d'envoi de la passe courante, rempli par `envoyer_gpu(site)` (le site est
     un `enum` de cinq valeurs plus « fin de passe ») ;
   - dans `attendre_gpu`, sous le relevé seulement : lire les trous, et ajouter le trou *i* au site du tampon *i*
     (celui après lequel le GPU a attendu) ;
   - un tableau d'affichage « les trous du GPU, par site d'envoi », du plus coûteux au moins, avec la part du pas ;
   - un **contrôle d'intégrité** : somme des trous + minorant doit retomber sur le majorant à 2 % près. Sans lui,
     une erreur d'attribution ou de cran passerait pour un résultat.

## Critères vérifiables

- `cmake --build` sans erreur ni avertissement ; `test_metal` tous contrôles passés ; `atelier_eleve verifier`
  inchangé (6,97·10⁻⁷ / 1,1·10⁻⁵ / 1,26·10⁻¹²).
- Le contrôle d'intégrité tient : |trous + minorant − majorant| ≤ 2 % du majorant.
- Le tableau sort, ses parts somment à 100 % des trous, et **deux passages** donnent le même classement.
- Mesuré dans les **deux** modes : avec le pipeline (le mode réel) et avec `ATELIER_PIPELINE=0`. Le second fil du
  pipeline change qui attend qui, et l'hypothèse porte sur le mode réel.

## Ce qui pourrait casser ailleurs

- `flush()` et `gpu_milliseconds()` servent aussi au moteur (`cpu_runtime_metal.cpp:1525`) : on ajoute une
  fonction, on n'en change aucune.
- Les compteurs ne doivent tourner que sous `ATELIER_PROFIL=1`, comme ceux de la 9.0.1 : un appel de plus par
  attente faussé les mesures de vitesse, et c'est la raison pour laquelle les compteurs existants sont gardés sous
  cette condition.
- Le tableau Swift est rempli à chaque attente ; une passe du moteur peut avoir beaucoup de tampons, d'où la borne
  `max` et le fait que `gpu_gaps` ne jette rien si elle est atteinte.

## Ce que les trois relectures ont changé

**Première passe — retirer.** J'avais prévu de passer l'identifiant du site **au pont Metal**, en ajoutant un
paramètre à `flush()`. Retiré : cela touchait l'API que le moteur emploie, pour rien — les trous reviennent dans
l'ordre d'envoi, et c'est le C++ qui tient cet ordre. J'avais aussi prévu d'afficher chaque trou individuellement
(14 720 passes × 2 trous) : retiré, seul le cumul par site décide quoi que ce soit.

**Deuxième passe — ajouter.** Quatre manques : (a) le **contrôle d'intégrité** (trous + minorant = majorant), sans
quoi la mesure ne pourrait pas se réfuter elle-même ; (b) la remarque des *n−1* trous pour *n* tampons, qui est
l'erreur d'un cran la plus facile à commettre ici ; (c) la mesure dans les **deux** modes, le pipeline changeant
qui attend qui ; (d) **l'hypothèse écrite d'avance**, pour que le résultat puisse la contredire au lieu de la
confirmer — c'est exactement ce qui a manqué une heure plus tôt, quand une conclusion a été tirée d'une seule
borne.

**Troisième passe — ordonner et durcir.** J'avais mis le contrôle d'intégrité en dernier, après l'affichage :
remonté avant, parce qu'un tableau faux mais plausible est pire que pas de tableau. Et j'ai ajouté l'exigence de
**deux passages avec le même classement** : un seul passage sur huit pas a donné 62,7 puis 62,0 % pour le même
chiffre, soit 1 % de variabilité — assez pour renverser un classement serré, pas assez pour qu'on s'en aperçoive.

---

## Le résultat (2026-12-08) : l'hypothèse est confirmée, et les deux gisements n'en font qu'un

Trois passages de huit pas, machine calme (charge 2,0 à 2,6), même classement partout :

| Site d'envoi | Mode réel, passage 1 | Mode réel, passage 2 | Sans pipeline |
|---|---|---|---|
| **`dW o`** | **9,290 s — 29,6 % du pas** | **9,301 s — 29,7 %** | **6,736 s — 13,9 %** |
| `dW qkv` | 2,775 s — 8,8 % | 2,504 s — 8,0 % | 2,856 s — 5,9 % |
| `dW g,u` | 0,282 s — 0,9 % | 0,279 s — 0,9 % | 0,213 s — 0,4 % |
| `dW down` | négatif | −0,293 s | −0,515 s |
| `dE voc` | négatif | −2,255 s | −2,457 s |
| Trous en tout | 9,778 s — 31,1 % | 9,536 s — 30,5 % | 6,833 s — 14,1 % |
| Attention tête par tête | 31,9 % | 31,9 % | 17,4 % |

**`dW o` concentre la quasi-totalité des trous.** C'est l'envoi après lequel le code dit lui-même que « le
processeur enchaîne aussitôt sur `dO` », puis fait l'attention tête par tête de la couche. Le temps où le GPU
chôme (30,5 % du pas) et le temps où le processeur fait l'attention (31,9 %) sont **le même temps**, vu des deux
côtés. Les deux sites négatifs (`dE voc`, `dW down`) sont des chevauchements : là, le GPU enchaîne sans attendre.

**Conséquence pour le chantier** : « grouper les envois » est **sans objet**. À l'instant où le GPU chôme, le
processeur n'a rien d'autre à lui envoyer — il est occupé à produire la suite. Il n'y a donc pas deux gisements
mais un seul, et une seule issue : **donner l'attention tête par tête au GPU**, qui a précisément la place de la
prendre. Le gisement de `dW qkv` (8,0 % du pas, où le processeur fait les trois `dxn` du chemin critique) est de
même nature et vient après.

**Deux corrections que la mesure a imposées au code de l'instrument** :

1. **Les trous se comptent algébriquement.** Le premier passage écartait les trous négatifs, et le contrôle
   d'intégrité a refusé le tableau : 12,088 s relevées contre 9,403 s attendues. Un trou négatif veut dire que les
   horodatages de deux tampons se chevauchent — le GPU n'a pas attendu — et l'écart « majorant moins minorant »
   est une identité qui les compte en moins. Sans le contrôle écrit dans ce plan, le tableau faux aurait été lu
   comme un résultat : il donnait déjà `dW o` à 76 %, donc la bonne conclusion pour la mauvaise raison.
2. **Les parts se rapportent au pas, non au total des trous.** Rapportées au total, elles s'additionnaient à
   126 %, les chevauchements étant comptés en moins.

**Critères du plan, tenus** : construction 0 erreur ; `test_metal` tous contrôles passés ; `atelier_eleve verifier`
inchangé (6,97·10⁻⁷ / 1,1·10⁻⁵ / 1,26·10⁻¹²) ; contrôle d'intégrité silencieux aux trois passages ; même classement
aux trois ; mesuré dans les deux modes.
