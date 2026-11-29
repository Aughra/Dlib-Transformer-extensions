# Une pile pour petits modèles de langage, construite en C++ sur une seule machine

> Traduction française de l'article de l'auteur d'origine ([version originale en anglais](01-introduction.md)). En cas de doute, l'original fait foi.

*Notes sur l'assemblage d'une chaîne complète, du corpus au modèle servi, sans grappe de calcul, et sur le jugement qui décide à partir de quand un modèle est assez petit.*

La question intéressante, au sujet des petits modèles de langage, n'est pas de savoir comment en fabriquer un. C'est de savoir jusqu'à quelle taille un modèle peut descendre avant de ne plus valoir la peine d'être exécuté, et cette limite se déplace selon ce qu'on lui demande. Un modèle qui répond mal aux questions de culture générale à 500 millions de paramètres peut très bien résumer des documents à la même taille. Trouver où passe la ligne pour une tâche donnée est un exercice de jugement, et le jugement a besoin d'une chaîne de traitement que l'on peut faire tourner vite.

Depuis plusieurs mois, je construis cette chaîne sous le nom de Dlib-Transformer, un ensemble d'extensions pour Dlib, la bibliothèque d'apprentissage automatique en C++. Le dépôt importe des modèles à poids ouverts depuis des conteneurs `GGUF`, les exécute de deux manières différentes, les affine, les distille en modèles plus petits, les élague en profondeur et s'en sert pour chercher dans des collections de documents. Tout y tourne sur un seul ordinateur portable, sur un processeur ou sur une seule carte graphique grand public, parce que cette contrainte est le propos même, et non une limite dont il faudrait s'excuser.

Cet article est une carte de ce travail et du compromis qu'il explore.

## La contrainte est le sujet

Il existe une version de ce domaine où progresser signifie disposer de plus de puissance de calcul, et une version où cela signifie obtenir un comportement acceptable d'un matériel qui existe déjà. La seconde est devenue nettement plus intéressante ces deux dernières années, pour des raisons qui tiennent autant à la maîtrise qu'au coût.

Une organisation qui fait tourner un modèle sur ses propres machines sait où vont ses données. Elle ne dépend ni du calendrier d'abandon des versions d'un fournisseur, ni de ses limites de débit, ni des changements de ses conditions d'utilisation. On avance surtout cet argument pour les secteurs réglementés, et il s'y applique, mais il vaut tout autant pour quiconque veut un système qu'il pourra encore faire tourner dans cinq ans.

Le prix à payer, c'est la qualité. Un modèle assez petit pour tourner sur une station de travail est moins bon qu'un modèle qui tourne dans un centre de données, et prétendre le contraire n'aide personne. La question utile est : moins bon de combien, à quelle taille, pour quelle tâche ? C'est une question empirique, et y répondre suppose de pouvoir construire plusieurs modèles et de les comparer, ce à quoi sert précisément cette chaîne.

## Pourquoi Dlib, et ce que cela implique ou non

L'idée que le C++ serait inhabituel pour ce travail est dépassée. `llama.cpp` est écrit en C et en C++, et c'est là que se fait une grande part de l'inférence locale ; `ggml`, la bibliothèque de tenseurs sur laquelle il repose, est en C. Ce qui est vrai, c'est que la plupart des gens accèdent à ces bibliothèques par des liaisons Python (*bindings*), de sorte que le C++ sous-jacent est pour eux un moteur d'exécution plutôt qu'un langage dans lequel ils écrivent.

Dlib est une proposition différente, et son histoire explique pourquoi. Davis King la maintient depuis 2002 [1], et elle a commencé comme une collection généraliste de composants indépendants : réseau, fils d'exécution, algèbre linéaire, structures de données, optimisation numérique, réseaux bayésiens. Le traitement d'images et la vision par ordinateur ont fini par dominer sa partie visible au fil des années, et pour beaucoup de gens Dlib signifie détection de visages et prédiction de formes. Cette réputation sous-estime ce qui se trouve en dessous.

Le cadre d'apprentissage profond ajouté plus tard a conservé la discipline d'origine de la bibliothèque. Un réseau y est un type plutôt qu'un graphe construit à l'exécution, si bien qu'une incompatibilité entre couches est une erreur de compilation, et non une erreur de dimensions à l'étape 400. La sérialisation est générée à partir du type. Le compilateur voit le réseau entier et intègre le code en ligne (*inlining*) par-delà les frontières entre couches. Point essentiel pour la suite, les passes avant et arrière sont explicites et inspectables à chaque couche : ajouter une couche nouvelle, c'est écrire les deux, et le cadre vous tient au contrat qui les lie.

Ce dernier point est ce qui a rendu ce projet possible. Étendre Dlib vers les transformeurs ne consistait pas à envelopper une bibliothèque de noyaux externe ; il fallait écrire les couches, les fonctions de perte et les optimisations dans un cadre qui savait déjà les composer et les différencier. L'attention à requêtes groupées (*grouped query attention*) [2], le plongement rotatif des positions (*rotary position embedding*) [3], la normalisation RMS, les blocs de propagation avant à porte (*gated feed-forward*) [4], le routage par mélange d'experts (*mixture of experts*), un cache clé-valeur : chacun est un composant écrit dans l'idiome propre à la bibliothèque, et non un cas particulier rapporté après coup.

Dlib-Transformer, l'ensemble d'extensions que décrit cet article, suit le même schéma à deux niveaux que Dlib emploie ailleurs. Les couches élémentaires existent et peuvent s'assembler à la main : c'est ainsi que sont écrits les exemples d'introduction, et c'est ainsi que devrait les lire quelqu'un qui apprend le sujet. Au-dessus se trouvent des couches de haut niveau qui encapsulent la complexité de l'implémentation, de sorte qu'un décodeur fonctionnel tient en quelques lignes plutôt qu'en quelques centaines. Rendre le prototypage fluide sans cacher ce qui se trouve en dessous est l'un des principes de conception de longue date de Dlib, et il s'applique ici sans changement.

Cette conception a des coûts. Le temps de compilation croît avec la profondeur du réseau, les messages d'erreur des templates sont réputés difficiles, et une architecture ne peut pas changer sans recompilation. Le compromis est délibéré : la vérification de la justesse arrive plus tôt, la souplesse plus tard. Il convient à une chaîne où l'architecture est fixée une fois, puis entraînée de nombreuses fois.

Dlib vise aussi bien le processeur que CUDA, et ce depuis bien avant l'existence des transformeurs. Chaque programme dont il est question ici se construit et tourne des deux façons. Ce n'est pas un compromis ; c'est le contrat d'origine, et c'est ce qui rend le même code utilisable sur une station de travail sans carte graphique comme sur une station qui en a une.

## Lire des modèles entraînés par d'autres

Une bibliothèque qui ne sait qu'entraîner à partir de zéro reste un exercice pédagogique. La première capacité substantielle a été la lecture de `GGUF`, le format de conteneur établi par `llama.cpp`, sous lequel circulent aujourd'hui la plupart des modèles à poids ouverts.

Le chargeur reconnaît actuellement les identifiants d'architecture `llama`, `qwen2`, `qwen3`, `mistral`, `gemma` et `gemma2`, qui couvrent à eux tous une grande part de ce qui est publié en petites tailles. Côté quantification, il déquantifie les anciens formats, les k-quants de `Q2_K` à `Q6_K`, `IQ4_NL` et les formats à virgule flottante. Les i-quants à grille ne sont pas pris en charge.

Parmi les modèles que j'ai importés et exécutés figurent par exemple `TinyLlama`, `SmolLM2`, `SmolVLM-256M-Instruct` avec sa tour de vision, `Qwen2.5-1.5B-Instruct`, `Qwen3-0.6B` et `jina-embeddings-v5-text-small-retrieval`. La liste n'est pas close ; chaque nouvelle famille demande surtout de confronter ses conventions de métadonnées à ce qu'attend le chargeur.

Importer un modèle reste une opération assez exigeante, même avec les mécanismes qui en automatisent l'essentiel, et c'est un obstacle pour qui veut utiliser Dlib-Transformer plutôt que l'étendre. J'envisage un dépôt de modèles déjà importés, téléchargeables dans le format d'archive natif et utilisables immédiatement, afin que la première chose que fasse un nouveau venu soit d'exécuter quelque chose plutôt que de déboguer une conversion.

La lecture se fait de deux manières, et la raison de cette dualité illustre on ne peut plus clairement ce que coûte et ce que rapporte la conception par templates.

Le **moteur d'exécution** (*runtime engine*) lit n'importe quel conteneur pris en charge et se façonne d'après lui. Le nombre de couches, les largeurs, le nombre de têtes et les formats de quantification proviennent du fichier au moment du chargement. Il sert un modèle sans recompilation, ce que l'on souhaite quand le modèle est une entrée de son programme plutôt qu'une partie de celui-ci.

La **voie statique** fait l'inverse. Un générateur de code lit le conteneur et produit un en-tête C++ qui déclare le réseau comme un type. Cet en-tête est compilé avec le programme, et dès lors le modèle est un réseau Dlib ordinaire : il s'entraîne avec l'entraîneur standard de Dlib, se sérialise avec son mécanisme standard et accepte des adaptateurs comme n'importe quel autre. Le prix est une étape de compilation par architecture. L'avantage est que tout le reste de Dlib s'y applique sans cas particulier.

Les deux voies doivent concorder, et vérifier qu'elles concordent attrape toute une catégorie de bogues d'import qui, sinon, produisent une sortie d'apparence plausible.

## Dense et creux, tous deux pris en charge

Deux familles d'architectures dominent ce qui se publie en petites tailles, et Dlib-Transformer gère les deux.

Un modèle **dense** fait intervenir chaque paramètre pour chaque token. Il est simple, prévisible, et son empreinte mémoire égale son empreinte de calcul. Presque tout ce qui compte moins d'un milliard de paramètres est dense.

Un **mélange d'experts** remplace le bloc de propagation avant par plusieurs blocs indépendants et une petite porte qui oriente chaque token vers quelques-uns d'entre eux. L'argument, défendu à grande échelle par Fedus et ses collègues [5], est que capacité et calcul cessent d'être la même grandeur : un modèle peut détenir des paramètres qu'il n'exécute pas à chaque étape.

Cette distinction compte davantage sur une seule machine que dans un centre de données, et d'une manière précise. Le routage creux échange de la mémoire contre du calcul, et sur une station de travail la mémoire est généralement la moins chère des deux. Une configuration sur laquelle je travaille comporte quatre experts routés deux à la fois : 269 millions de paramètres stockés, 151 millions activés. Le stockage se paie une fois au chargement ; l'arithmétique par token est celle d'un modèle bien plus petit.

Dlib-Transformer implémente les deux. Le moteur d'exécution sert les conteneurs à mélange d'experts, et la voie d'entraînement les construit en entraînant la porte conjointement.

## Dépenser de la profondeur là où la question est difficile

Un élément de l'architecture visée n'a d'équivalent dans aucun des modèles ouverts que je connais, et c'est la pièce que je trouve la plus intéressante.

Un transformeur consacre le même calcul à chaque token. Le mot « the » traverse les 28 blocs exactement comme un token qui demande un raisonnement. C'est manifestement du gaspillage, et l'idée de rendre ce calcul conditionnel est ancienne : Graves a proposé le temps de calcul adaptatif (*adaptive computation time*) pour les réseaux récurrents en 2016 [6], Dehghani et ses collègues l'ont transposé aux transformeurs avec les Universal Transformers en 2018 [7], et Banino et ses collègues ont reformulé la décision d'arrêt de manière probabiliste avec PonderNet en 2021 [8].

L'idée n'a pas gagné les modèles ouverts courants, et la raison en est honnête : le signal d'arrêt est difficile à entraîner. Un réseau à qui l'on donne la possibilité de s'arrêter tôt la saisira, parce que s'arrêter coûte peu et que la pénalité est différée. Empêcher le mécanisme de s'effondrer en « toujours s'arrêter immédiatement » exige un terme de régularisation dont le poids est lui-même un hyperparamètre, et se tromper sur ce poids gâche un entraînement.

Des travaux plus récents abordent le même but sous d'autres angles. Mixture-of-Depths [9] laisse un routeur sauter des blocs pour certains tokens sous un budget de calcul fixe, ce qui contourne le problème de l'arrêt en faisant du budget une contrainte plutôt qu'une grandeur apprise. Confident Adaptive Language Modeling [10] sort de façon anticipée à l'inférence en fonction de la confiance, sans modifier l'entraînement.

`dlib` comporte une couche ACT, et l'architecture que je construis l'utilise. Le pari est qu'un petit modèle en tire davantage profit qu'un grand : quand la capacité totale est rare, la dépenser de façon sélective compte davantage. C'est un pari, et non un résultat. Je n'ai pas encore entraîné le modèle qui permettrait de trancher.

## Quatre façons de rendre un modèle plus petit

La taille est ce qui sépare un modèle à poids ouverts d'une machine capable de l'exécuter, et le dépôt met en œuvre quatre approches pour la réduire.

L'**adaptation de rang faible** (*low-rank adaptation*) est la moins ambitieuse et la plus utilisée. LoRA [11] attache de petites matrices aux projections de l'attention, gèle les poids de base et fusionne les adaptateurs à la fin de l'entraînement. Dlib-Transformer implémente LoRA et DoRA, avec la possibilité de garder les paramètres de base dans la mémoire de l'hôte et de les matérialiser couche par couche.

La **distillation sur les logits** fait grandir un nouveau modèle à partir des prédictions d'un modèle plus grand. L'idée vient de Hinton [12] : une étiquette stricte dit que le token suivant est X, tandis que la distribution d'un enseignant dit X, mais Y était presque aussi bon et Z était plausible. Cet ordre sur le vocabulaire n'est pas présent dans le corpus, et aucun élève ne pourrait le déduire du seul texte.

L'implémentation enregistre l'enseignant une seule fois sur un corpus, en stockant ses k meilleurs logits à chaque position dans un fichier de trace, puis entraîne des élèves à partir de cet enregistrement sans refaire tourner l'enseignant. Comme le transfert se fait au niveau de la distribution de sortie, l'intérieur de l'élève n'est pas contraint : un enseignant dense peut former un élève à mélange d'experts d'une autre largeur et d'une autre profondeur. La seule chose que les deux doivent partager est le tokenizer.

L'**élagage en profondeur** (*depth pruning*) prend le parti inverse : garder les poids de l'enseignant, retirer des blocs entiers et redonner forme aux survivants par distillation. Les blocs retirés sont choisis par la mesure plutôt que par supposition, en enregistrant à quel point chaque bloc modifie ce qui le traverse.

Prenons un modèle pour illustration. Mesuré ainsi, `Qwen3-0.6B` fait l'essentiel de son travail au début et à la fin de ses 28 blocs, et plusieurs blocs de son tiers central changent à peine ce qui les traverse. Ce profil ne lui est pas propre, et la même mesure sur un autre modèle donnerait un autre ensemble d'indices de blocs, ce qui est justement l'intérêt de mesurer plutôt que de supposer.

Les deux méthodes de distillation échangent la même chose dans des sens opposés. L'élagage part des poids de l'enseignant et ne peut pas changer l'architecture ; la distillation sur les logits part de rien et peut tout changer. À budget égal, la première l'emporte, et c'est précisément pour cela que la seconde existe.

Le **dimensionnement du vocabulaire** est la quatrième, et c'est celle dont personne ne parle. Un petit modèle publié hérite d'un tokenizer dimensionné pour le plus grand membre de sa famille : `Qwen3-0.6B` consacre 32 % de ses paramètres à une table de 151 936 entrées. Un projet qui entraîne son propre tokenizer n'y est pas obligé. Dimensionner le vocabulaire à la mesure du modèle limite la table de plongement à un sixième du nombre de paramètres et place la différence dans les blocs, où elle travaille.

Cette liberté doit être employée avec prudence. Un vocabulaire est un budget fixe partagé entre des systèmes d'écriture qui n'ont rien en commun. Les écritures latines mettent en commun leurs sous-mots, si bien que quatre langues européennes ne coûtent guère plus qu'une seule ; toute autre écriture part des octets bruts, et l'UTF-8 écrit un caractère han sur trois d'entre eux. Un budget trop dispersé laisse une langue découpée presque octet par octet, ce qui consomme du vocabulaire sans rien apporter.

## Là où le jugement s'exerce vraiment

Tout ce qui précède existe pour étayer une seule décision, prise et reprise : combien peut-on retirer avant que le modèle cesse de faire ce pour quoi on en a besoin ?

Les mesures sont sans ambiguïté sur un point. Élaguer `Qwen3-0.6B` de 28 à 24 blocs puis le distiller a produit un modèle qui complète encore « The capital of France is » par « Paris » comme première prédiction. Élaguer à 20 blocs et distiller sur cinq fois plus de données n'y est pas parvenu. **Quatre blocs de plus battent cinq fois plus de données**, avec une large marge, pour un cinquième du calcul.

Le profil des dégâts est le même d'une taille à l'autre. La compétence syntaxique survit facilement à l'élagage : les modèles réduits prédisent les mots grammaticaux avec une confiance égale ou supérieure à celle de l'enseignant. Ce qui se dégrade, c'est le rappel des faits, qui semble loger dans les blocs centraux que la mesure d'influence désigne comme inactifs. Le critère mesure à quel point un bloc déplace un vecteur, et non ce qui y est stocké, et un bloc peut déplacer peu tout en contenant beaucoup.

Voilà le compromis sous sa forme la plus nette. Un modèle élagué garde la langue et perd l'encyclopédie. Que ce soit acceptable dépend entièrement de la question de savoir si c'est l'encyclopédie dont on avait besoin, et pour un modèle qui répond à partir de documents retrouvés plutôt que de sa mémoire, ce n'est peut-être pas le cas.

## La recherche documentaire, qui change le calcul

Ajouter la recherche dans les documents a demandé moins de travail que prévu, pour une raison évidente après coup. Un modèle de plongement (*embedding*) est le décodeur déjà implémenté, privé de sa dernière étape : au lieu de projeter l'état caché final sur le vocabulaire, il renvoie cet état. Les conteneurs le disent eux-mêmes. `jina-embeddings-v5-text-small-retrieval` se déclare comme un `qwen3`, comporte les blocs habituels et la normalisation finale, et n'a aucune projection de sortie, si bien que le même chargeur le lit sans cas particulier.

Cela touche directement la question de la taille. Si un modèle répond à partir des passages qu'on lui fournit plutôt que de ce qu'il a mémorisé, le rappel des faits qu'abîme l'élagage pèse moins dans ce dont il avait besoin au départ. Un modèle plus petit associé à un bon index peut faire mieux qu'un plus grand qui travaille de mémoire, et il peut citer d'où vient la réponse.

Les éléments qui décident du succès sont sans éclat : découper les passages aux limites des phrases et les faire commencer sur un mot, encoder différemment les questions et les documents parce que les modèles de recherche sont entraînés sur des paires des deux, et présélectionner par esquisse angulaire une fois que l'index devient trop grand pour un parcours exact.

## Où en est Dlib-Transformer

Dlib-Transformer couvre l'import, les deux voies d'exécution, l'affinage, les deux méthodes de distillation, la recherche documentaire et une tour de vision pour les modèles qui lisent des images en plus du texte. L'outillage pour construire un modèle à partir de rien est lui aussi en place : collecte de corpus, entraînement et mesure d'un BPE au niveau des octets, pré-entraînement, ajustement aux instructions, bancs d'essai.

C'est cette complétude que je mettrais en avant, plutôt qu'une fonction particulière. Les composants nécessaires pour assembler un modèle, et pour en assembler un dont la structure s'écarte de ce qui est actuellement déployé, sont présents et fonctionnent ensemble. La bibliothèque a assez avancé pour que la question ne soit plus de savoir si les pièces existent, mais de savoir quoi construire avec.

J'évalue actuellement une réponse à cette question, une famille que j'appelle Cygnus : un vocabulaire dimensionné pour le modèle plutôt qu'hérité, une largeur de 640 sur 18 blocs, quatre experts routés deux à la fois, et le calcul adaptatif. Que cette expérience précise aille à son terme reste ouvert, car le calcul qu'elle demande se compte en semaines sur la carte graphique d'un ordinateur portable.

L'essentiel n'est pas cette conception particulière. C'est que les composants sont là pour quiconque veut essayer la sienne, ce qui est une situation différente de celle dans laquelle ce projet a commencé.

Une partie de ce qui est déjà construit passe facilement inaperçue, parce qu'elle se trouve à l'autre bout de la chaîne. Un programme d'exemple importe un modèle, démarre un serveur HTTP local et ouvre une interface de discussion fonctionnelle dans un navigateur, à côté d'une API qui parle la forme que la plupart des clients attendent déjà. Dlib-Transformer embarque une interface web complète, ce qui signifie qu'un modèle tout juste converti ou entraîné peut être essayé immédiatement et confortablement plutôt qu'en ligne de commande, et c'est là aussi qu'apparaîtra la recherche documentaire locale.

Le projet est actif, et d'autres choses arrivent.

## Ce à quoi j'espère que cela servira

Cette chaîne existe parce que je voulais explorer moi-même le compromis entre taille et utilité plutôt que de lire à son sujet. Si elle aide quelqu'un d'autre à faire de même, en C++ ou en lisant ce que fait le C++, ce sera la meilleure issue.

La direction générale que prend le domaine, vers des modèles qui tournent sur du matériel ordinaire sous le contrôle de leur propriétaire, me semble à la fois juste et sous-outillée. On écrit beaucoup sur ce que ces modèles savent faire, et comparativement peu sur la façon d'en construire un sur une machine que l'on possède déjà. C'est dans cet écart que se situe ce travail.

## Références

1. King, D. E. (2009). Dlib-ml: A Machine Learning Toolkit. *Journal of Machine Learning Research*, 10, 1755-1758. http://dlib.net
2. Ainslie, J., et al. (2023). *GQA: Training Generalized Multi-Query Transformer Models from Multi-Head Checkpoints*. arXiv:2305.13245. https://arxiv.org/abs/2305.13245
3. Su, J., et al. (2021). *RoFormer: Enhanced Transformer with Rotary Position Embedding*. arXiv:2104.09864. https://arxiv.org/abs/2104.09864
4. Shazeer, N. (2020). *GLU Variants Improve Transformer*. arXiv:2002.05202. https://arxiv.org/abs/2002.05202
5. Fedus, W., Zoph, B., et Shazeer, N. (2021). *Switch Transformers: Scaling to Trillion Parameter Models with Simple and Efficient Sparsity*. arXiv:2101.03961. https://arxiv.org/abs/2101.03961
6. Graves, A. (2016). *Adaptive Computation Time for Recurrent Neural Networks*. arXiv:1603.08983. https://arxiv.org/abs/1603.08983
7. Dehghani, M., et al. (2018). *Universal Transformers*. arXiv:1807.03819. https://arxiv.org/abs/1807.03819
8. Banino, A., Balaguer, J., et Blundell, C. (2021). *PonderNet: Learning to Ponder*. arXiv:2107.05407. https://arxiv.org/abs/2107.05407
9. Raposo, D., et al. (2024). *Mixture-of-Depths: Dynamically allocating compute in transformer-based language models*. arXiv:2404.02258. https://arxiv.org/abs/2404.02258
10. Schuster, T., et al. (2022). *Confident Adaptive Language Modeling*. arXiv:2207.07061. https://arxiv.org/abs/2207.07061
11. Hu, E. J., et al. (2021). *LoRA: Low-Rank Adaptation of Large Language Models*. arXiv:2106.09685. https://arxiv.org/abs/2106.09685
12. Hinton, G., Vinyals, O., et Dean, J. (2015). *Distilling the Knowledge in a Neural Network*. arXiv:1503.02531. https://arxiv.org/abs/1503.02531
13. Cydral. Dlib-Transformer-extensions. GitHub. https://github.com/Cydral/Dlib-Transformer-extensions

---

Si vous avez poussé un modèle plus loin vers le bas en taille que cela ne semblait raisonnable et qu'il faisait encore le travail, ou si vous avez trouvé le point où il a cessé de le faire, j'aimerais savoir où cette ligne est tombée et quelle était la tâche. Cette limite est tout le sujet, et personne ne peut la cartographier seul. Le dépôt est ouvert, et les articles qui suivent reprendront les parties de cette chaîne une à une.

---

[Retour à l'index des articles](Readme.md)
