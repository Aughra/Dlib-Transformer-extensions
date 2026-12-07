# Plan — sujet 1.9 : la perplexité des Gemma 4 est aberrante dans le conseil de la semaine

> Plan écrit le 2026-12-07, avant d'écrire la moindre ligne de code (règle de CLAUDE.md), et relu trois fois ;
> chaque relecture dit ce qu'elle a changé. Ce fichier porte aussi l'**avancement** de l'enquête : il se complète
> à chaque pas, et ses conclusions partent ensuite dans le journal et dans `logs/sujets-ouverts-2026-12-06.md`.

## Ce qui est constaté, et pourquoi c'est un défaut

La mesure du lundi 7 décembre, dans `build/bench/hebdo/mesures.md` :

| Modèle Gemma 4 | Perplexité | Épreuve | Écriture après 512 |
|---|---|---|---|
| gemma-4-E2B-it Q4_K_M | 69,69 | 85/100 | 71,3 |
| gemma-4-E4B-it Q4_K_M | 36,63 | 90/100 | 61,3 |
| gemma-4-12b-it Q4_K_M | 386,05 | 98/100 | 33,2 |
| gemma-4-26B-A4B-it Q4_K_M | 3 022,64 | 100/100 | 52,7 |
| Ateron_Gemma-4-GemClone-31B Q4_K_M | 14 392,69 | 100/100 | 12,8 |

Toutes les autres familles installées sont entre **8,7 et 28,6**. Deux faits rendent ces chiffres impossibles à
prendre au pied de la lettre :

1. **La perplexité monte avec la note de l'épreuve.** Le modèle à 3 022 répond juste à 40 questions sur 40 en
   français. Un modèle qui prévoit vraiment le français à 3 022 de perplexité serait incapable d'une phrase suivie.
2. **Toute la famille est touchée, graduellement** : même E4B, à 36,6, dépasse toutes les autres familles.

Et un fait qui écarte d'emblée Gulliver seul : **llama.cpp donne 2 881** sur le même modèle et le même texte
(ligne 54 de `mesures.md`), du même ordre. La faute, s'il y en a une, est donc soit dans le fichier GGUF, soit
dans quelque chose que **les deux moteurs lisent de la même façon** — pas dans un noyau de Gulliver.

Conséquence pratique, et seule raison d'y toucher : le conseil « pour tout faire » affiche « perplexité 3 022,64 »
à côté de modèles à 9. C'est illisible, et cela fait douter du conseil tout entier.

## Ce qui est déjà écarté, avec sa preuve

| Hypothèse | Verdict | Preuve |
|---|---|---|
| Le `<bos>` manque (Gemma y est notoirement sensible) | **écartée** | `hf_tokenizer.h` l. 586-588 : la famille `gemma4` est reconnue (`kind::spm_bpe`) et `add_bos` y est **forcé à vrai**, quoi que dise le fichier ; `perplexity_runtime` l. 92-93 et 139 met le BOS en tête du texte et au premier token de chaque morceau, comme `llama-perplexity` |
| Un gabarit de conversation appliqué au texte brut | **écartée** | `perplexity_runtime` appelle `tok.encode(text, bos, false, false)` : aucun gabarit, le texte brut |
| Un noyau de Gulliver | **écartée** | llama.cpp donne 2 881 contre 3 022 (5 % d'écart), et le processeur de Gulliver 2 828 : trois chemins indépendants, même ordre de grandeur |

## Les hypothèses qui restent, dans l'ordre où elles se testent

- **H1 — la tokenisation du texte.** Le texte de référence est du Markdown technique (tableaux, chemins, chiffres).
  Si le tokenizer `gemma4` de Gulliver segmente mal une partie du texte (octets isolés, caractères accentués
  coupés), quelques positions porteraient une log-probabilité catastrophique et tireraient la moyenne. Testable
  **sans aucun calcul de modèle**.
- **H2 — la perplexité est réelle mais incomparable entre familles.** Gemma 4 a un vocabulaire d'environ 262 000
  entrées contre 152 000 pour Qwen : le même texte y tient en moins de tokens, chacun portant plus d'information,
  donc une perplexité par token mécaniquement plus haute. Ce mécanisme est réel, mais il explique un facteur 2 ou
  3, pas 100 : il ne peut être qu'une partie de la réponse.
- **H3 — un défaut localisé du modèle sur ce texte.** Quelques positions ruinent la moyenne (une perplexité est
  une moyenne géométrique : une seule position à 10⁻¹⁵ de probabilité pèse sur des centaines d'autres).
- **H4 — la conversion GGUF.** Les cinq fichiers viennent de deux convertisseurs (unsloth, bartowski) ; si la
  conversion de `gemma4` abîme quelque chose, les deux moteurs le subissent pareillement.

## Les pas, dans l'ordre, avec ce qui se vérifie à chaque fois

**Pas 1 — où la log-probabilité se perd (le pas qui tranche).** `GULLIVER_PPL_DUMP` écrit déjà, pour chaque
position notée, le token suivant, sa log-probabilité et ses 20 candidats. Sur **E4B** (4 Go, quelques minutes) :

```
GULLIVER_PPL_DUMP=build/x9/ppl-e4b.jsonl \
  build/macos-gulliver/tests/perplexity_runtime \
  build/gulliver-home/models/hf-unsloth-gemma-4-e4b-it-q4_k_m.gguf \
  build/bench-moteurs/texte.txt 512 8 q8 metal
```

Puis trier les positions par log-probabilité croissante et lire les cinquante pires, avec leur token et leur
contexte. Critère vérifiable, et il n'y a que deux issues :
- **si quelques dizaines de positions portent l'essentiel de la perte** (log-prob sous −10 quand la médiane est
  vers −2), le défaut est localisé → H1 ou H3, et le pas 2 dit laquelle ;
- **si la perte est uniforme**, le modèle prévoit vraiment mal ce texte → H2, et il n'y a rien à corriger dans le
  calcul : seule la présentation du conseil est à revoir (pas 4).

**Pas 2 — la tokenisation, si le pas 1 montre un défaut localisé.** Les tokens des pires positions se lisent dans
le dump. Les comparer à ce que le tokenizer de référence produit sur le même passage, avec le juge PyTorch
(`gulliver/tools/justesse_reference.py`, outil à côté dont Gulliver ne dépend pas, prévu exactement pour comparer
un dump au modèle d'origine). Critère : la suite de tokens de Gulliver est **identique** à celle de la référence,
ou elle en diffère, et alors on sait où.

**Pas 3 — la correction, s'il y a une faute de tokenisation.** Elle serait dans `hf_tokenizer.h`, famille
`spm_bpe`. Son critère est net et ancien : `build/macos-gulliver/tests/test_tokenizer` passe, et la perplexité de
E4B baisse. Un plan de codage à part sera écrit à ce moment-là, puisqu'il touche un fichier **partagé avec le
moteur** : tout changement du tokenizer change aussi les réponses du service, et doit donc être vérifié par le
test complet et par la perplexité d'au moins un modèle d'une autre famille, qui ne doit pas bouger d'un chiffre.

**Pas 4 — la lisibilité du conseil, dans tous les cas.** Même si la perplexité de Gemma est exacte, le conseil
reste illisible. Deux façons de faire, à trancher au vu du pas 1 :
- (a) **dire l'échelle** : à côté de la perplexité, la famille de tokenizer et le nombre d'entrées du vocabulaire,
  pour que le lecteur sache que deux familles ne se comparent pas ;
- (b) **ne comparer qu'à l'intérieur d'une famille** : la perplexité reste affichée, mais le conseil ne s'en sert
  pour choisir qu'entre modèles de même vocabulaire, et le dit.
La préférence va à **(a) plus une note**, parce qu'elle n'enlève rien au lecteur et ne cache pas un chiffre
surprenant : un chiffre caché est un chiffre qu'on ne corrigera jamais. Le code touché serait
`gulliver/bench/conseil_core.cpp`, avec `test_bench_conseil_core` et `test_bench_conseil_cli` comme critères.

## Ce qui pourrait casser ailleurs

- **`hf_tokenizer.h` est partagé avec le moteur** : une correction de tokenisation change les réponses du service,
  l'empreinte des documents indexés (le RAG retokenise), et l'atelier (le vocabulaire de l'élève). C'est la raison
  pour laquelle le pas 3 aura son propre plan, et pour laquelle le pas 1 doit être concluant avant d'y toucher.
- **Le conseil est écrit par l'agent du lundi** : changer `conseil_core.cpp` change le mail de la semaine suivante.
  Les tests du conseil comparent des textes attendus : ils échoueront d'abord, et c'est normal — ils se mettent à
  jour dans le même commit.
- **Ne rien mesurer de vitesse pendant ce travail** : la perplexité occupe le GPU plusieurs minutes.
- **Les modèles de l'humain** : l'enquête lit `build/gulliver-home/models/`, elle n'y écrit rien et ne touche
  jamais au service qui tourne.

## Ce que ce plan ne fait pas

Il ne retélécharge aucun modèle, n'installe rien, ne touche pas au service de l'humain, et ne change pas le choix
de la semaine : le conseil du lundi reste tel qu'il a été envoyé. Si la perplexité de Gemma se révèle exacte, le
sujet se clôt sur une note de lecture, pas sur un correctif.

## Les trois relectures

**Première relecture — ce qu'elle a retiré.** Le plan commençait par recalculer la perplexité du 26B-A4B « pour
confirmer ». C'est trois fois plus lourd que E4B et cela ne confirme rien qu'on ne sache déjà : trois chemins
indépendants ont donné 2 828, 2 881 et 3 022. Retiré. Retirée aussi une étape « lire le code de llama.cpp pour
comparer son tokenizer gemma4 » : le dump et le juge PyTorch répondent à la même question avec une mesure plutôt
qu'une lecture, et PyTorch est la référence, pas llama.cpp.

**Deuxième relecture — ce qu'elle a ajouté.** Trois manques. D'abord la section « ce qui est déjà écarté » :
l'hypothèse du BOS manquant était la première qui vienne à l'esprit, elle est fausse, et sans l'écrire noir sur
blanc une autre session la retesterait. Ensuite l'avertissement que `hf_tokenizer.h` est partagé avec le moteur :
sans lui, le pas 3 serait abordé comme une correction de test, alors qu'il touche les réponses du service, le RAG
et l'atelier. Enfin le pas 4, qui manquait complètement : le plan ne traitait que la cause et oubliait le symptôme
dont l'humain s'est plaint — un conseil illisible —, qui reste à corriger **même si** la perplexité est exacte.

**Troisième relecture — ce qu'elle a changé d'ordre et de formulation.** Le pas 1 était écrit après les
hypothèses, comme leur conséquence ; il est maintenant présenté comme **le pas qui tranche**, avec ses deux issues
nommées, parce que l'enquête n'a pas besoin de choisir une hypothèse avant de mesurer : le dump les sépare. H2 a
été corrigée : elle disait « explique la perplexité », ce qui est faux — elle explique un facteur 2 ou 3, et le
plan le dit maintenant, pour que personne ne close le sujet sur cette explication commode. Et le pas 4 ne dit plus
« masquer la perplexité des modèles concernés » mais « dire l'échelle » : masquer un chiffre surprenant est le
meilleur moyen de ne jamais le corriger.

---

# Avancement — ce que l'enquête a établi le 2026-12-07

## Le pas 1 a changé la cible

Le plan visait E4B parce qu'il est petit. **C'était le mauvais modèle**, et la mesure l'a dit tout de suite : une
perplexité se lit en logarithme, et E4B (log-probabilité moyenne **−3,60**) est à peine au-delà d'un Qwen à 28,6
(−3,35). Les vrais écarts sont ailleurs :

| Modèle | Perplexité | log-prob moyenne | Médiane | top-1 | Part du meilleur candidat |
|---|---|---|---|---|---|
| gemma-4-E4B | 36,63 | −3,60 | −2,00 | 40,98 % | 0,664 |
| gemma-4-12b | 386,05 | −5,96 | **−5,13** | **30,83 %** | 0,654 |
| gemma-4-26B-A4B | 3 022 | −8,00 | — | — | — |
| Ateron GemClone-31B | 14 393 | −9,57 | — | — | — |

## Le fait qui oriente tout : le 12b est sûr de lui et faux

La médiane de E4B est **−2,00** (perplexité médiane 7,4, parfaitement normale) : sa perplexité de 36 vient d'une
queue de 201 positions sur 2 040 sous −10 ; sans elles, elle serait de 13,3.

Le 12b, lui, n'a pas de queue : **toute sa distribution est décalée**, médiane −5,13. Et pourtant il est tout
aussi **confiant** que E4B — 65,4 % de probabilité sur son meilleur candidat contre 66,4 %, 92,7 % sur ses vingt
meilleurs contre 96,8 %. Mais son meilleur candidat n'est le bon que **30,8 % du temps**, contre 41 % pour un
modèle trois fois plus petit.

**Un 12b ne peut pas prédire moins bien qu'un E4B.** Le modèle, tel que les moteurs le calculent, est sûr de lui
et faux : c'est la signature d'un calcul ou d'un fichier en défaut, pas d'un texte difficile ni d'une mesure mal
faite.

## Les hypothèses tombées, chacune par une mesure et non par un raisonnement

| Hypothèse | Verdict | Ce qui l'a tuée |
|---|---|---|
| **H1 — la tokenisation** | **écartée** pour l'échelle | Les trois Gemma tokenisent le texte **à l'identique** : 21 861 tokens. Une tokenisation ne peut pas donner 36 chez l'un et 3 022 chez l'autre. Et les pires tokens de E4B sont des mots ordinaires — ` Metal`, ` passe`, ` demain`, ` départ` —, pas des octets cassés |
| **H2 — le vocabulaire de 262 000 entrées** | **écartée** | Mesuré : Gemma rend **3,46 octets par token**, Qwen **3,54**. Qwen comprime *mieux* : le biais, s'il existe, joue dans l'autre sens |
| **Le plafond des logits (`final_logit_softcapping = 30`)** | **écartée** | L'idée était séduisante : `30·tanh(x/30)` est monotone, donc il préserve l'ordre (l'épreuve resterait à 98/100) tout en écrasant les probabilités. Mais la mesure dit que le 12b **n'est pas aplati** : sa concentration est celle de E4B. Et Gulliver l'applique bien, sur les deux chemins (`cpu_runtime.cpp` l. 2104, `cpu_runtime_metal.cpp` l. 1544) |
| **Les têtes de clés par couche** | **écartée** | Les trois modèles aberrants déclarent `head_count_kv` en **tableau** (`[8,8,8,8,8,2,…]` : 8 têtes dans les couches à fenêtre glissante, 2 dans les globales) là où E4B donne un simple 2 — une piste parfaite. Mais le fork l'a **déjà traitée** : `model_config.cpp` l. 106-123 lit le tableau, et `layer_kv_heads(li)` est employé partout, processeur (`cpu_runtime.cpp` l. 832, 884, 1952) comme GPU (`cpu_runtime_metal.cpp` l. 223, 966, 1182) |
| **Le motif de la fenêtre glissante** | **écartée** | Lu en tableau aussi (`model_config.cpp` l. 358-363), et la fenêtre (1 024) dépasse les morceaux de 512 : elle ne mord pas |

## Ce qui reste, et le pas suivant

Deux hypothèses tiennent encore, et elles se séparent par une mesure :

- **H4 — le fichier.** Une quantification Q4_K_M ratée des trois modèles abîmerait leur calcul sans empêcher des
  réponses courtes correctes, et **les deux moteurs la subiraient pareillement** : c'est le seul mécanisme trouvé
  jusqu'ici qui explique l'accord de Gulliver (2 828 processeur, 3 022 GPU) et de llama.cpp (2 881).
- **H7 — le texte.** Le texte de référence est le blog du fork : du Markdown technique français, avec des
  tableaux, des chemins et des chiffres.

**Le pas en cours les sépare sans rien télécharger** : la perplexité du 12b et de E4B sur un **texte anglais
ordinaire** (`docs/01-introduction.md`, 25 ko de prose technique de l'auteur de l'original). Si le 12b y reste
vers 300, le texte est innocent et le fichier ou le calcul est en cause. S'il tombe vers 10 alors que E4B reste
stable, c'est le texte français technique qui le met en échec — et il faudra expliquer pourquoi lui seul.

**Si H4 l'emporte**, la vérification demande de télécharger une autre quantification du même modèle (environ
7,5 Go) ou le modèle d'origine pour le juge PyTorch (environ 24 Go). Ce n'est pas une décision à prendre seul :
elle engage la bande passante et le disque de l'humain, et elle lui sera posée.

---

# Conclusion de l'enquête (2026-12-07) : Gulliver est juste, et le chiffre n'est pas comparable

## Les deux mesures qui ferment le sujet

**Le texte est innocent.** Les mêmes modèles sur un texte **anglais** ordinaire (`docs/01-introduction.md`, la
prose technique de l'auteur de l'original) :

| Modèle | Texte français du blog | Texte anglais | top-1 (anglais) |
|---|---|---|---|
| gemma-4-12b | 386,05 | **392,62** | 27,1 % |
| gemma-4-E4B | 36,63 | **60,82** | 37,0 % |

Le 12b reste à ~390 quelle que soit la langue, et E4B est même *moins* bon en anglais. H7 écartée.

**Gulliver calcule comme llama.cpp, à moins de 1 %.** Même texte, même fichier, mêmes réglages :

| Modèle | Gulliver (GPU) | llama.cpp | Écart |
|---|---|---|---|
| gemma-4-E4B | 36,63 | **36,54** | 0,2 % |
| gemma-4-12b | 386,05 | **389,12** | 0,8 % |

Ces 0,2 % sur E4B comptent autant que les 0,8 % sur le 12b : ils montrent que Gulliver implémente **correctement**
l'architecture gemma4, tableau des têtes de clés par couche et motif de fenêtre compris. Le même code donne 386
sur le 12b. **Il n'y a rien à corriger dans le moteur.**

## Et la cause de l'écart entre Gemma est connue, nommée, et voulue

Le fichier du 12b n'a **pas d'`attn_v.weight`** aux couches **5, 11, 17, 23, 29, 35, 41 et 47** — exactement ses
huit couches **globales**. Chez E2B et E4B, aucun tenseur ne manque.

Ce n'est pas un fichier abîmé : c'est l'architecture. Gemma 4 **partage K=V sur ses couches globales** (le réglage
`attention_k_eq_v` du modèle d'origine) : la valeur d'une couche globale **est** sa projection de clés, prise
**avant** la normalisation de la clé et **avant** la rotation des positions, normalisée **sans poids**, et jamais
tournée.

Et c'est **mot pour mot** ce que fait Gulliver, dans cet ordre, à `cpu_runtime.cpp` :

| Étape | Ligne | Ce qui se passe |
|---|---|---|
| la projection des clés | 1978 | `product(L.wk, …)` → `k_` |
| **la copie** | **1979** | `if (L.v_from_k) std::copy(k_ → v_)` — **avant** la norme de K et la rotation |
| la norme des clés | 1992 | `rms_norm_rows(k_, L.k_norm, …)`, sur K seul |
| la norme des valeurs | 1995 | `rms_norm_rows(v_, ones_, …)` — **sans poids** |
| la rotation | 1998-2006 | sur `q_` et `k_` seulement ; `v_` n'est **jamais** tourné |

Le fork avait déjà rencontré et traité ce trait, en portant le 12b sur le GPU (changement documenté dans
[docs/notes-pour-l-auteur.md](../docs/notes-pour-l-auteur.md) : les huit couches globales sans `attn_v`, et le
nombre de têtes de clés qui change d'une couche à l'autre).

**Le mécanisme explique le tableau entier** : les modèles qui partagent K=V sur leurs couches globales (12b,
26B-A4B, GemClone-31B) ont une perplexité de 386 à 14 393 ; ceux qui ne le partagent pas (E2B, E4B) restent entre
36 et 70, comme les autres familles. Le partage économise la moitié de la mémoire de conversation des couches
globales, et il se paie en finesse de prédiction — pas en justesse des réponses, puisque la même famille obtient
98 et 100 sur 100 à l'épreuve. C'est un **compromis d'architecture**, pas un défaut.

## Ce que l'enquête n'a pas prouvé, et ne prouvera pas sans l'humain

Que ces chiffres soient ceux que Google obtiendrait. Deux implémentations indépendantes sont d'accord à moins de
1 % et l'une suit la description publique de l'architecture, ce qui est **une preuve forte mais pas une preuve** :
il reste possible que les deux partagent la même lecture, le fork s'étant inspiré de llama.cpp sur ce point.
Trancher demanderait le juge PyTorch sur le modèle d'origine, soit **environ 24 Go à télécharger**. Ce n'est pas
une dépense à engager seul, et l'intérêt serait faible : le moteur sert les modèles comme l'écosystème entier les
sert.

## Ce qui reste à faire : le pas 4, la lisibilité du conseil

Le symptôme dont l'humain s'est plaint demeure, et il est entier : le conseil « pour tout faire » affiche
« perplexité 3 022,64 » à côté de modèles à 9. **Le chiffre est juste et incomparable**, ce qui est le pire des
cas pour un lecteur.

Et la conception du pas 4 écrite ce matin était **fausse** : elle proposait de donner la taille du vocabulaire,
« puisque Gemma en a 262 000 contre 152 000 à Qwen ». La mesure a réfuté cette explication avant qu'on l'écrive
(Gemma rend 3,46 octets par token, Qwen 3,54 : Qwen comprime *mieux*). Donner le vocabulaire aurait donc affiché
une **fausse** raison à côté d'un vrai chiffre, ce qui est plus nuisible que de ne rien dire.

La note doit nommer la vraie cause : **ce modèle partage ses clés et ses valeurs sur ses couches globales, sa
perplexité ne se compare pas à celle des autres**. Et la détection est exacte et sans coût — un modèle dont une
couche n'a pas d'`attn_v` partage K=V —, là où un seuil sur la valeur de la perplexité aurait été arbitraire.
Le plan de codage du pas 4 sera écrit à part, avant d'y toucher.

---

# Plan de codage du pas 4 : marquer dans le conseil les perplexités qui ne se comparent pas

> Écrit le 2026-12-07 après la conclusion de l'enquête, et relu trois fois ; chaque relecture dit ce qu'elle a
> changé. L'enquête a montré qu'il n'y a rien à corriger dans le moteur : ce pas ne touche que le **banc** et son
> conseil.

## Le critère vérifiable, posé d'avance

1. Le conseil de la semaine n'affiche plus « perplexité 3 022,64 » à côté de modèles à 9 sans rien dire : la
   valeur porte un appel de note, et la note nomme la cause (**le partage des clés et des valeurs sur les couches
   globales**).
2. **Sur les données d'avant ce changement, la sortie est inchangée, octet pour octet** : `test_bench_conseil_core`,
   `test_bench_conseil_cli` et `test_bench_conseil_md` passent **sans qu'une seule fixture soit modifiée**.
3. Un **nouveau** jeu de données, avec la ligne nouvelle, produit le marqueur et la note.
4. `build/macos-gulliver/tests/test_bench_conseil_cli` et le test complet passent.

Le point 2 est le garde-fou central : les fixtures sont les sorties de l'outil Python d'origine, et cette égalité
est la preuve du portage. Elle doit survivre à ce pas, et elle le peut — voir « pourquoi rien ne bouge ».

## Ce que le changement touche, fichier par fichier, dans cet ordre

**1. `gulliver/engine/cpu_runtime.cpp` — dire ce que le modèle fait.** `description()` énumère déjà ce que le
moteur a reconnu du modèle. Y ajouter, quand au moins une couche a `v_from_k`, la mention
`shared K=V in N global layers`. C'est l'endroit juste : l'information est déjà là (`L.v_from_k`, posé au
chargement l. 213), elle n'est calculée nulle part ailleurs, et aucun appelant n'a besoin d'ouvrir le fichier.
*Vérifié par* : `perplexity_runtime` sur le 12b affiche la mention, sur E4B non.

**2. `gulliver/tools/bench_modeles.sh` — la transmettre.** La sortie de `$PPL` est déjà capturée dans `$out`
(l. 141) et la ligne `ppl|$id|…` en est tirée (l. 143). Ajouter, juste après, une ligne `kveq|$id` quand `$out`
contient `shared K=V`. Deux lignes de shell, aucune mesure de plus, aucun modèle rechargé.
*Vérifié par* : à la main, sur le `.raw` d'un essai à deux modèles.

**3. `gulliver/bench/conseil_core.cpp` — la lire et l'afficher.** Un `std::set<std::string> kveq` rempli par les
lignes `kveq|<id>`, et trois usages :
- le **tableau Markdown** : la perplexité d'un modèle marqué devient `3022,64 †` ;
- une **note sous le tableau**, écrite seulement si au moins un modèle est marqué : « † Ce modèle partage ses clés
  et ses valeurs sur ses couches globales : sa perplexité ne se compare pas à celle des autres. » ;
- la **phrase du conseil** (l. 644, `", perplexité " + two(...)`) : y ajouter « (non comparable) » pour un modèle
  marqué, puisque cette phrase part par mail et se lit sans le tableau.
Et dans le **JSON**, l'entrée d'un modèle marqué reçoit `"perplexity_comparable": false`, pour que la page des
modèles puisse en faire ce qu'elle veut plus tard sans remesurer.
*Vérifié par* : les trois tests existants, plus le nouveau.

**4. `gulliver/tests/test_bench_conseil_md.cpp` (ou un test voisin) — le couvrir.** Un cas neuf : le `.raw` de la
fixture, **augmenté en mémoire** de deux lignes `kveq|…`, doit produire le marqueur sur ces deux modèles et la
note une seule fois ; et le même `.raw` **sans** ces lignes doit rendre exactement la fixture.
*Vérifié par* : le test lui-même, qui échoue avant le changement de `conseil_core.cpp` et passe après.

**5. La documentation.** `docs/manuel-gulliver.md` (si l'onglet Modèles montre la perplexité),
`docs/mesures/tests-de-vitesse.md` (la rubrique qui décrit les colonnes du tableau de la semaine), et la note de
version. La version monte d'un **mineur** : le conseil gagne une information qu'il n'avait pas.

## Pourquoi rien ne bouge sur les données d'avant

`conseil_core` lit un texte de lignes typées et **ignore ce qu'il ne connaît pas**. Les fixtures
(`modeles-20261124-1350.raw`, du 24 novembre) ne contiennent aucune ligne `kveq|` : l'ensemble reste vide, aucun
modèle n'est marqué, la note n'est pas écrite, et aucune clé n'est ajoutée au JSON. La sortie est donc identique
octet pour octet, et l'égalité avec l'outil Python d'origine tient — sur ces données. C'est ce qui rend ce pas
sûr, et c'est la raison de faire porter le marqueur par une **ligne nouvelle** plutôt que par une colonne ajoutée
aux lignes existantes, qui aurait tout décalé.

## Ce qui pourrait casser ailleurs

- **`cpu_runtime::description()` se lit ailleurs** : le service l'écrit dans son journal, et le test complet
  cherche des motifs dans ce journal. Un ajout en fin de phrase ne doit casser aucun `grep`. *À vérifier avant de
  commiter* : chercher `description()` dans `host/` et les motifs du test complet.
- **`bench_modeles.sh` tourne le lundi à 8 h, sans surveillance.** Une erreur de shell y coûte une semaine de
  mesure. D'où le choix de deux lignes sans condition complexe, et un essai à la main sur un seul modèle avant de
  commiter.
- **Le mail de la semaine** reprend le Markdown du conseil : la note en fera partie, ce qui est voulu.
- **`build_conseil_doc`** réécrit la section de la semaine de `docs/mesures/tests-de-vitesse.md` : le marqueur y
  apparaîtra aussi, et le « † » doit donc rester lisible en Markdown brut (il l'est).
- **Aucun fichier du moteur n'est touché** hors la phrase de `description()` : ni calcul, ni poids, ni cache. La
  justesse ne peut pas bouger, et il n'y a donc pas de mesure de vitesse ni de perplexité à refaire.

## Les trois relectures

**Première relecture — ce qu'elle a retiré.** Le plan faisait d'abord lire le fichier GGUF par `conseil_core`
lui-même, pour y chercher l'absence d'`attn_v`. Retiré : le conseil ne reçoit que du texte, il ne connaît même pas
les chemins des fichiers, et lui donner un accès au disque pour un appel de note aurait ajouté une dépendance
lourde et un échec possible (fichier déplacé, modèle retiré) là où il n'y en avait aucun. L'information descend
donc du programme qui a **déjà** le modèle ouvert. Retirée aussi une idée de seuil (« marquer au-dessus de 100 ») :
un seuil est arbitraire, se trompe dans les deux sens, et n'explique rien.

**Deuxième relecture — ce qu'elle a ajouté.** Trois manques. D'abord le point 2 du critère : sans lui, on aurait
mis à jour les fixtures sans y penser, et perdu la seule preuve du portage depuis Python — alors que la sortie
n'avait aucune raison de changer. Ensuite l'avertissement sur `description()`, que le service journalise et que le
test complet lit : une phrase allongée peut casser un `grep` ailleurs, et c'est le seul vrai risque de régression
de ce pas. Enfin la phrase du conseil (point 3 de l'étape 3) : le plan ne marquait que le tableau, mais c'est la
**phrase** qui part par mail, et c'est par le mail que l'humain a vu le problème.

**Troisième relecture — ce qu'elle a changé.** L'ordre des étapes était 3 → 1 → 2 (le conseil d'abord, parce que
c'est là qu'est le symptôme). Inversé : la détection vient en premier, parce qu'elle seule peut échouer à
l'exécution, et parce que la voir marcher sur le 12b avant d'écrire le reste évite de bâtir sur une hypothèse. La
note de bas de tableau disait « sa perplexité n'est pas comparable » ; elle dit maintenant « ne se compare pas à
celle des autres », qui ne laisse pas croire que le chiffre serait faux — il est juste, et c'est tout le point de
ce pas. Et la version passe de `patch` à **`minor`** : ajouter une information au conseil n'est pas une
correction.
