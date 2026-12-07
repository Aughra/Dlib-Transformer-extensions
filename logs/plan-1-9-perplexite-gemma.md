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
