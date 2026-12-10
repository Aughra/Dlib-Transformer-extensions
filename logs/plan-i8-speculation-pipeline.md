# Plan — I8, la spéculation en pipeline

> Chantier nommé par la feuille de route comme la seule piste restante à gisement mesuré (≈ 10 %).
> Écrit le 2026-12-10, avant toute ligne de code, selon la règle de CLAUDE.md du 2026-12-06.
> Relu trois fois ; ce que chaque relecture a changé est dit à la fin.

## L'idée, et ce qui la rend possible

L'apprenti choisit toujours **son token le plus probable** (`max_element`, `apprentice_draft()`,
`gulliver/engine/engine.cpp:794`). Il est donc **déterministe** : à contexte donné, sa suite de prédictions
est une fonction, pas un tirage. Une chaîne qu'il a calculée une fois reste donc valable tant que le gros
modèle produit exactement les tokens de cette chaîne.

Aujourd'hui, les deux calculs se suivent dans `step()` :

1. `apprentice_draft()` fait `most` passes de 1 token sur le **processeur** (2,80 ms chacune, mesure 95) ;
2. `m.runtime->forward(b, m.logits)` fait **une** passe du gros modèle sur le **GPU** (20,5 ms) ;
3. le tirage et `verify_draft()` disent ce qui est gardé.

Le processeur est inoccupé pendant (2), le GPU pendant (1). L'idée d'I8 : faire l'étape (1) du tour suivant
pendant l'étape (2) du tour courant.

## Le verrou, et pourquoi il se mesure avant de coder

Un brouillon de k tokens est soumis avec `next_token` : le gros modèle rend k+1 lignes de logits, vérifie
les k propositions et **tire lui-même** le token de la dernière ligne. Ce dernier token n'est comparé à
aucune prédiction de l'apprenti. Pour que la chaîne préparée d'avance serve au tour suivant, il faut donc
que les k propositions soient acceptées **et** que ce dernier token tiré égale la prédiction suivante de
l'apprenti.

Or `sampler::sample()` n'accepte une proposition que si le tirage l'aurait produite
(`gulliver/engine/sampler.cpp:179`). Donc :

> P(k acceptés **et** le token suivant égal à la prédiction de l'apprenti) = P(k+1 acceptés sur k+1 proposés).

C'est-à-dire exactement `hist[k+1]` de `apprenti_runtime` avec des brouillons de k+1 tokens. **La borne
d'I8 se lit donc dans une mesure, sans écrire une ligne** : c'est l'étape 0.

## Étape 0 — mesurer la borne réelle (aucun code)

`apprenti_runtime granite-4.2-8b granite-4.0-350m q12.txt k 150 8` pour **k = 5 et k = 6**, mêmes questions
et même modèle que la mesure 95 (k = 4 y donnait `hist[4]` = 35,0 %), charge relevée.

- `hist[5]` donne la part des tours où une chaîne préparée d'avance sert **telle quelle**.
- Borne d'I8 = `hist[5]` × 29 % (la part de l'apprenti dans un tour, mesure 95).
- **Critère de poursuite, posé d'avance** : si la borne tombe sous **4 %**, le chantier est écarté comme I1
  et I4 l'ont été, et la mesure est consignée. Entre 4 et 10 %, on continue, mais le plan dit alors
  franchement que le coût de gestion mangera une part visible du gain.
- `hist[6]` sert à voir si la bimodalité se prolonge : si `hist[6]` ≈ `hist[5]`, un tour juste reste juste
  longtemps, et une chaîne longue sert plusieurs tours de suite ; si `hist[6]` s'effondre, préparer plus
  d'un tour d'avance ne sert à rien.

## Étape 1 — la chaîne d'avance, sans aucune concurrence

Le mécanisme d'abord, le parallélisme ensuite : cette étape ne gagne **rien** en vitesse (le travail reste
sur le chemin critique) mais elle valide la justesse et mesure le taux de réutilisation dans le moteur lui-même.

Ce qu'il faut savoir du code existant, qui fait déjà la moitié du travail : `apprentice_draft()` tient
`r.apprentice_tokens` (ce que l'apprenti a **lu**), le compare à `r.kv_tokens`, **tronque** son cache à leur
préfixe commun et relit ce qui manque. Donc un apprenti qui a lu des tokens d'avance et s'est trompé est
déjà ramené en arrière sans une ligne nouvelle.

Ce qui manque est seulement la **mémoire des prédictions** : la boucle `while (guess ...)` jette la chaîne à
la fin.

Fichiers et changements, dans cet ordre :

1. `gulliver/engine/engine.cpp`, `struct request_state` (vers la ligne 461) : deux champs,
   `std::vector<int> apprentice_ahead` (les prédictions gloutonnes successives de l'apprenti après
   `[kv_tokens, next_token]`) et `std::vector<int> apprentice_ahead_from` (la suite réelle sur laquelle elles
   ont été calculées : `next_token` suivi des tokens que l'apprenti a supposés). Un seul vecteur suffirait, mais
   deux rendent la comparaison lisible et le coût est nul (quelques dizaines d'entiers).
2. `apprentice_draft()` : avant de calculer, **essayer la chaîne**. Si `apprentice_ahead_from` est un préfixe
   de `[kv_tokens depuis sa position, next_token]`, alors le reste de `apprentice_ahead` est le brouillon ;
   le tronquer à `most` et sortir sans une seule passe. Sinon, vider les deux champs et faire ce qu'on fait
   aujourd'hui, en **mémorisant** la chaîne produite.
3. `apprentice_draft()`, deuxième moitié : une longueur d'avance `apprentice_ahead_most` (constante, 8 pour
   commencer, réglée à l'étape 3) : la boucle produit jusqu'à `apprentice_ahead_most` prédictions, dont les
   `most` premières forment le brouillon du tour. Les suivantes ne coûtent que des passes de 1 token.
4. Deux compteurs dans `loaded_model`, à côté de `apprentice_drafted` : `apprentice_ahead_used` (brouillons
   servis sans un calcul) et `apprentice_ahead_wasted` (passes faites d'avance et jetées). Ils vont dans les
   statistiques que lit `apprenti_runtime`, pour que le taux de réutilisation soit lu et non supposé.

**Vérifications de l'étape 1** :

- `apprenti_runtime` sur les huit mêmes questions doit écrire un texte **identique octet pour octet** à celui
  d'avant le changement (tirage glouton : `sampler::sample()` rend le plus grand logit, donc le texte ne
  dépend pas du brouillon). Comparaison par `diff` de deux sorties redirigées, et non à l'œil.
- Le taux `apprentice_ahead_used` doit retrouver, à quelques points près, le `hist[5]` de l'étape 0. S'il en
  est loin, **une hypothèse est fausse** et l'étape 2 attend.
- `build/macos-gulliver/tests/test_engine` et le test complet (`test_macos_copie.sh`) au vert.
- Vitesse : ne doit **pas** baisser de plus de 2 % (les passes d'avance restent sur le chemin critique à cette
  étape, et c'est l'étape 2 qui les en sort). Si elle baisse davantage, réduire `apprentice_ahead_most`.

## Étape 2 — sortir les passes d'avance du chemin critique

Là est le risque, et il est contenu dans une dizaine de lignes.

1. `step()`, juste avant `m.runtime->forward(b, m.logits)` : lancer les passes d'avance sur un fil, puis
   appeler `forward()`, puis attendre le fil **avant** le tirage. Un seul fil pour toutes les réponses (les
   passes de l'apprenti se font réponse par réponse de toute façon) ; `std::async` ou une tâche du pool.
2. Le découpage de l'étape 1 doit rendre cela possible : la fonction qui **prolonge** la chaîne
   (`apprentice_extend()`, à dégager de `apprentice_draft()`) ne doit toucher que `m.apprentice`,
   `m.apprentice_logits`, `r.apprentice_tokens`, `r.apprentice_ahead` — rien de ce que lit le tirage.

**Pièges nommés d'avance** :

- **Le pool est partagé.** L'apprenti reçoit `*pool_`, le pool du moteur (`engine.cpp:1631`). Si
  `m.runtime->forward()` du gros modèle s'en sert pendant ce temps, les deux se disputeront les cœurs et le
  gain fondra. La mesure 95 a mesuré deux **processus** séparés, chacun avec son pool : elle ne dit rien de ce
  cas-ci. **À mesurer, pas à supposer** : si la contention est réelle, donner au fil d'avance un nombre de
  fils réduit, ou son propre petit pool.
- **L'apprenti a aussi le GPU** (`art->set_gpu(*gpu_)`, `engine.cpp:1637`). Les passes de 1 token restent sur
  le processeur (seuil `gpu_prompt_tokens` ≥ 9), mais un **rattrapage** de contexte (plusieurs centaines de
  tokens) part sur le GPU, et celui-là entrerait en collision avec le gros modèle. Règle : le fil d'avance ne
  fait **que** des passes de 1 token ; un rattrapage reste sur le chemin critique, comme aujourd'hui.
- **Une exception dans le fil** ne doit pas traverser la frontière : l'apprenti qui échoue est mis de côté
  (`m.apprentice.reset()`), et ce geste doit se faire dans le fil appelant, après le `join`, jamais dans le fil.
- **Les séquences de l'apprenti** (`release_apprentice_sequences()`) sont rendues par le fil principal : aucun
  ménage ne doit tourner pendant qu'un fil d'avance lit une séquence. Le `join` avant le tirage le garantit, à
  condition qu'il soit inconditionnel (y compris sur un chemin d'erreur) — un garde RAII, pas un appel à la main.

**Vérifications de l'étape 2** :

- Texte **identique octet pour octet** à l'étape 1, même méthode.
- Vitesse **en alternance** (A, B, A, B) dans la même séance, charge relevée, sur `apprenti_runtime`
  (40 questions de l'épreuve) ; gardée seulement si elle gagne.
- Perplexité du gros modèle **identique** (`tools/justesse_moteurs.sh`) : il vérifie chaque token, donc elle
  ne peut pas changer — et c'est précisément pourquoi un écart signalerait un défaut de concurrence.
- Test complet, `test_rag`, et une discussion réelle dans le service avec deux réponses en parallèle (le cas
  que `apprenti_runtime` ne couvre pas : plusieurs réponses, donc plusieurs séquences d'apprenti).

## Étape 3 — régler la longueur d'avance

`apprentice_ahead_most` balayé (4, 6, 8, 12) en mesures alternées. Une chaîne trop longue dépense des passes
pour rien quand le pari est perdu ; trop courte, elle ne couvre pas le tour suivant. `hist[6]` de l'étape 0
dit à l'avance si plus d'un tour d'avance a un sens.

## Ce qui peut casser ailleurs

| Endroit | Risque | Garde-fou |
|---|---|---|
| `verify_draft()` | Les compteurs `apprentice_kept`/`missed` règlent `apprentice_length()`. Un brouillon servi par la chaîne doit les alimenter **comme avant**, sinon la longueur adaptative dérive. | Le chemin de la chaîne passe par le même `r.apprentice_draft = true`. |
| Raisonnement forcé (`r.forced`) | `verify_draft()` tronque la séquence et abandonne le brouillon quand le moteur écrit la fin d'un raisonnement. La chaîne d'avance devient alors fausse. | Vider `apprentice_ahead` dès que `r.forced` n'est pas vide. |
| Images (`r.images`) | `apprentice_draft()` refuse déjà de brouillonner. | Le chemin de la chaîne doit refuser aussi : même garde, placée avant. |
| Préemption (`preempt()`) | Une réponse préemptée perd ses clés et valeurs ; son `kv_tokens` est relu. | La comparaison de préfixe le voit et vide la chaîne. |
| Plusieurs réponses | `draft_share` réduit `most` quand plusieurs réponses écrivent ; la chaîne, elle, est par réponse. | `most` continue de borner le brouillon ; la chaîne est seulement tronquée. |
| Tirage à température > 0 | Le texte **n'est pas** reproductible à brouillon différent : l'acceptation est un tirage par rejet qui consomme le générateur. | Déjà vrai aujourd'hui (`draft_share` fait varier les brouillons). La vérification « identique octet pour octet » se fait en **glouton**, et c'est dit. |

## Ce que je n'écrirai pas

- Pas de **second cache d'apprenti** : la troncature existante suffit, et un second cache doublerait la
  mémoire de l'apprenti pour un pari perdu sur deux.
- Pas de **brouillon des deux branches** (préparer aussi la suite d'un refus) : il faudrait deux chaînes et
  deux fois le calcul, pour un gain borné par la même probabilité.
- Pas de **réglage exposé dans la page** à ce stade : `apprentice_ahead_most` est une constante du moteur
  comme `apprentice_most` ; si une mesure montre qu'elle dépend du modèle, elle deviendra un réglage avec sa
  fiche, selon la règle de CLAUDE.md.

## Les trois relectures

**Passe 1.** *Retiré* l'idée d'un « second cache d'apprenti » et celle d'un fil permanent : la lecture du code
a montré que `apprentice_draft()` tronque et relit déjà, donc le mécanisme de rattrapage existe et le chantier
est bien plus petit que la feuille de route ne le disait. *Ajouté* le calcul qui transforme la question en une
mesure déjà outillée (`hist[k+1]`), et donc l'étape 0 : la borne de 10 % de la feuille de route supposait que
tout tour entièrement accepté donne un brouillon gratuit, ce qui est **faux** — le dernier token d'un
brouillon n'est jamais vérifié.

**Passe 2.** *Ajouté* un critère de poursuite chiffré **avant** la mesure (4 %), pour ne pas juger après coup ;
le piège du **pool partagé** et celui de **l'apprenti sur le GPU**, tous deux lus dans le code
(`engine.cpp:1631` et `1637`) et absents de ma première version — le premier peut à lui seul annuler le gain,
et la mesure 95 ne le couvre pas, puisqu'elle portait sur deux processus. *Changé* l'ordre : le mécanisme
(étape 1) **avant** la concurrence (étape 2), de sorte que la justesse soit acquise avant que le parallélisme
puisse la brouiller, et qu'un échec de l'étape 2 laisse un état utilisable.

**Passe 3.** *Ajouté* le tableau « ce qui peut casser ailleurs », qui a fait apparaître trois cas que je
n'avais pas vus : les compteurs qui règlent `apprentice_length()` (une chaîne servie sans calcul doit les
alimenter, sinon la longueur adaptative dérive), le **raisonnement forcé** qui invalide la chaîne, et la
préemption. *Ajouté* la réserve sur le tirage à température > 0, qui borne ce que « texte identique » peut
vouloir dire. *Changé* la vérification de l'étape 1 : comparer le texte par `diff` de deux fichiers, pas à
l'œil, et exiger que le taux de réutilisation mesuré **dans le moteur** retrouve le `hist[5]` de l'étape 0 —
c'est le seul contrôle qui attrape une hypothèse fausse avant que la concurrence s'en mêle. *Ajouté* enfin la
section « ce que je n'écrirai pas », pour que le refus de la variante à deux branches soit un choix écrit et
non un oubli.

---

## Révision après l'étape 0 (2026-12-10)

**Les mesures** (Granite 4.2 8B, huit questions, 150 tokens, 1 140 tokens écrits, charge 1,8–1,9 ; le gros
modèle seul tient 48,4–49,4 tokens/s dans les cinq lancements, donc la séance est homogène) :

| Apprenti | k | tours | 0 accepté | toutes acceptées | duo |
|---|---|---|---|---|---|
| **élève instruit** (`build/atelier/granite-4.0-350m-eleve.gguf`) | 4 | 370 | 24,1 % | **34,9 %** | ×1,64 |
| **élève instruit** | 5 | 340 | 25,3 % | **29,1 %** | ×1,66 |
| 350M d'origine d'IBM | 5 | 489 | 52,8 % | **13,9 %** | ×1,14 |
| 350M d'origine d'IBM | 6 | 474 | 53,8 % | 11,8 % | ×1,11 |

Le contrôle est bon : k = 4 sur l'élève retrouve la mesure 95 d'hier (34,9 % contre 35,0 %, ×1,64 contre
×1,62), donc l'instrument est fidèle d'une séance à l'autre.

**Première correction, à mon erreur** : la première série a été lancée sur le 350M **d'origine** d'IBM, et non
sur l'élève instruit par l'atelier, qui est l'apprenti dont parlent toutes les mesures depuis le 2026-12-05.
Les deux donnent des bornes très différentes, et la séance a servi à les séparer.

**Deuxième correction, au plan lui-même** : le gain n'est **pas** tout ou rien. Trois cas, et non deux :

| Ce que le tour accepte | Ce que la chaîne d'avance épargne |
|---|---|
| les k propositions **et** la prédiction suivante (`hist[k+1]`) | les k passes : brouillon gratuit |
| les k propositions, mais le gros modèle tire un autre token (`hist[k] − hist[k+1]`) | **une** passe sur k : la lecture du dernier token du brouillon, que l'apprenti n'avait pas faite |
| moins que k | rien : la chaîne est fausse à partir du refus, et le code tronque déjà |

Donc, pour un moteur qui propose k = 4 : passes épargnées = `hist[5]` + (`hist[4]` − `hist[5]`) / 4
= 0,291 + 0,058/4 = **30,6 %** du travail de l'apprenti.

**Borne d'I8, revue** : 30,6 % × 29 % (la part de l'apprenti dans un tour, mesure 95) = **8,9 %** du temps
d'écriture, avec l'apprenti instruit. La feuille de route annonçait 10 % ; le chiffre est voisin, mais pour une
raison différente de celle qu'elle donnait — elle supposait que tout tour entièrement accepté donne un
brouillon gratuit, ce qui est faux, et ne comptait pas le gain partiel.

**Avec l'apprenti d'origine, la borne n'est que de 4,0 %** (`hist[5]` = 13,9 %). Et c'est **lui** que le
service de ce Mac charge : `build/gulliver-home/models/granite-4.0-350m.gguf` a l'empreinte `9595da…`, tandis
que l'élève instruit (`598025…`, ×1,54 au lieu de ×1,20) n'a jamais été installé, alors que le manuel
(section « Un apprenti instruit à l'atelier ») décrit comment le faire. **À signaler à l'humain : c'est son
service et ses modèles.** Le chantier I8 est dimensionné sur l'élève, qui est l'apprenti que le moteur
mérite.

**Critère de poursuite** : il était posé à 4 % avant la mesure. 8,9 % le franchit. **Le chantier continue**,
avec la réserve écrite d'avance : le coût de gestion se retranchera de ces 8,9 %.

**Ce que la révision change dans les étapes** :

1. **Étape 1 inchangée**, mais son compteur doit distinguer les **deux** cas de gain (chaîne entière, une
   passe), et non un seul : c'est le seul moyen de retrouver 29,1 % et 5,8 % séparément dans le moteur.
2. **Étape 3 (longueur d'avance) allégée** : `hist[6]` sur l'origine (11,8 % contre 13,9 % à k = 5) montre que
   la probabilité décroît lentement, mais chaque token d'avance supplémentaire coûte une passe pleine pour un
   gain qui décroît. On commencera donc à `apprentice_ahead_most` = k + 1, c'est-à-dire **juste un token
   d'avance** — le minimum qui rende la chaîne réutilisable —, et on ne l'augmentera que si la mesure le
   demande. Le plan prévoyait 8 : c'était un chiffre sans raison.
3. **Toutes les mesures du chantier se feront sur l'élève instruit**, et la comparaison sera dite telle
   quelle : I8 vaut 8,9 % au plus pour qui a instruit son apprenti, 4 % pour qui s'en tient au modèle publié.

---

## Conclusion (2026-12-10) — le chantier est écarté, après avoir été écrit et mesuré

Les trois étapes ont été menées. Résultats, dans l'ordre où ils sont tombés :

| Étape | Résultat |
|---|---|
| 0, la borne | 8,9 % et non 10 % : le dernier token d'un brouillon n'est vérifié par personne, donc la chaîne doit être juste un token plus loin (29,1 % de chaînes réutilisables, non 34,9 %). Critère de poursuite (4 %) franchi. |
| 1, le mécanisme | **Marche.** Chaîne retrouvée dans **22,5 %** des tours, contre 22,2 % prédits hors du moteur ; brouillons et texte identiques à ceux d'avant. Coût attendu sur le chemin critique : −20 %. |
| 1, réglage | **Erreur attrapée par un témoin prévu d'avance** : un seul token d'avance ne sert jamais (`ahead_used` = 0). L'avance utile est 2m+1. |
| 2, le fil | **Ne récupère que 1,4 s sur 4,7.** Les passes d'avance coûtent 7,1 ms hors du chemin critique contre 3,4 dedans. |
| 2, diagnostic | Trois causes testées et **écartées** : équipe rapide (7,07), thread pool dédié (7,11), classe de service du fil (7,07). Le gros modèle, lui, ne perd rien (6,44 contre 6,28 s). |
| bilan net | **−15,6 %** (21,70 et 21,94 s contre 25,63 et 24,83 s, même binaire, témoin `GULLIVER_AHEAD`, deux tours alternés). |

**Pourquoi c'est structurel, et non un défaut d'implémentation** : on dépense m+1 = 6 passes d'avance pour
avoir `hist[m+1]` = 22 % de chances d'en économiser m = 5. L'espérance est de 1,1 passe gagnée contre 6
misées : **le pari n'est tenable que si la mise est gratuite.** Elle ne l'est qu'à 76 %, et les 24 % qui
restent (1,35 s) valent trois fois le gain (0,41 s). Aucun réglage de la longueur d'avance n'y change rien :
réduire l'avance réduit le coût **et** le gain dans la même proportion, et l'étape 3 n'a donc pas lieu d'être.

**Ce qui a été gardé** : rien dans le code. Les enseignements sont dans la mesure 96 et dans la feuille de
route, dont le revers de la règle de X9 : **un calculateur libre n'est pas un calculateur gratuit.**

**Ce que le plan a bien fait, et mal fait.** Bien : avoir mis le mécanisme (étape 1) avant la concurrence
(étape 2), ce qui a permis d'attraper l'erreur de réglage et de valider l'hypothèse centrale dans le moteur
avant que le parallélisme puisse brouiller la lecture ; avoir posé un critère chiffré avant la mesure. Mal :
avoir conclu dans la révision de l'étape 0 qu'un seul token d'avance suffirait — un raisonnement trop rapide,
démenti par la mesure suivante, et qui montre qu'un plan relu trois fois peut encore se tromper là où il
calcule de tête.
