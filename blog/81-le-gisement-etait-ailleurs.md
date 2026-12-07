# Dlib Transformer Extensions sur macOS, épisode 81 : le gisement était ailleurs

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé pour les modèles de référence depuis [l'épisode 68](68-la-tete-trop-large.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B). Nouveau à cette étape, et sans rapport avec la génération : l'atelier instruit l'apprenti à **755 tokens/s**, contre 547 avant ce chantier.

Suite de l'épisode 80 : le bloc du vocabulaire est passé sur le GPU et l'entraînement a gagné dix-sept pour cent. Le même relevé qui avait servi à choisir ce bloc disait aussi qu'il ne pesait qu'un sixième du travail. Restaient cinq sixièmes, et il fallait savoir lesquels valaient le voyage.

## Relever le terrain une deuxième fois

Une fois le vocabulaire parti sur le GPU, on a refait le relevé des produits de matrices. Chaque produit se chronomètre tout seul à l'endroit du code où il est appelé, ce qui donne une carte assez précise :

| Bloc de calcul | Part du temps | Vitesse du processeur |
|---|---|---|
| **Le réseau intermédiaire (le MLP)** | **43,8 %** | 1 417 à 1 802 GFLOP/s |
| Les quatre projections de l'attention | 22,9 % | 1 015 à 1 456 |
| L'attention tête par tête | 10,7 % | **143 à 657** |
| Le reste : vocabulaire sur le GPU, normes, portes, optimiseur, lecture | 22,6 % | — |

Trois enseignements, dont deux allaient contre l'intuition.

Le premier : ce qu'on appelait « les couches », et qu'on comptait porter d'un bloc, est en réalité deux choses très différentes. Le réseau intermédiaire pèse à lui seul **plus que le double** des projections de l'attention. Et c'est justement sur lui que le GPU est à son avantage, parce que ses matrices sont larges : deux mille quarante-huit colonnes contre mille vingt-quatre.

Le deuxième : les projections de l'attention, elles, sont des carrés de mille vingt-quatre, et le GPU y **perd** quinze pour cent. Les porter aurait ralenti l'entraînement. On les laisse où elles sont.

Le troisième n'a pas encore servi, mais il est le plus intéressant. L'attention tête par tête ne pèse que dix pour cent du temps, et c'est le seul endroit où le processeur est franchement mauvais : cent quarante-trois milliards d'opérations par seconde, contre près de dix-huit cents ailleurs. Ce sont de toutes petites matrices, réparties sur les cœurs tête par tête — et une liste de commandes Metal ne se partage pas entre fils d'exécution. Les porter ne serait pas un remplacement mais une refonte. C'est noté pour plus tard.

## Ce qu'on croyait devoir faire, et qu'on n'a pas eu à faire

Le plan écrit la veille affirmait une chose qui paraissait de bon sens : porter les produits d'une couche sans porter aussi ce qui les sépare — les normes, la porte SiLU, la rotation des positions — obligerait à revenir au processeur entre chaque produit, et chaque aller-retour mangerait le gain. Il fallait donc, disait-il, commencer par écrire ces noyaux-là.

Les mesures de l'épisode précédent disaient le contraire sans qu'on l'ait remarqué. Un seul produit porté avait gagné 2,7 %, et deux produits groupés 11,4 % alors que leur poids n'était que le triple : l'attente du GPU coûte donc peu, et le regroupement l'amortit encore. Or, dans le réseau intermédiaire, les produits se suivent déjà naturellement par paquets : deux à l'aller, puis un ; deux au retour, puis quatre. Quatre attentes par couche, et pas une ligne de noyau à écrire.

On a donc commencé par le plus simple, qui s'est révélé suffisant.

## Vingt-neuf pour cent

Quatre tours alternés, huit passages, le même programme comparé à lui-même — seul `ATELIER_GPU=0` change :

| Tour | Processeur | GPU |
|---|---|---|
| 1 | 587 tokens/s | 745 tokens/s |
| 2 | 586 | 761 |
| 3 | 587 | 750 |
| 4 | 584 | 766 |
| **Moyenne** | **586** | **755** |

**Vingt-huit virgule neuf pour cent**, sans le moindre chevauchement : la série du processeur tient entre 584 et 587, celle du GPU entre 745 et 766. L'arithmétique promettait au mieux une réduction de 18,8 % du temps ; la réduction obtenue est de 20,2 % sur un temps total qui comprend pourtant vingt-cinq secondes de chargement que rien n'accélère.

Depuis le début de ce chantier, l'entraînement de l'apprenti est passé de 547 à 755 tokens par seconde : **trente-huit pour cent**. Environ sept points de ces trente-huit viennent d'un changement qui n'a rien à voir avec le GPU — l'entraînement cessant de reprendre ses tableaux de travail à chaque leçon et, pour deux d'entre eux, à chaque couche, soit cinquante-six fois par leçon.

Et pour la troisième étape de suite, le modèle appris est **identique au chiffre près** : même perte, même accord, même norme des gradients aux dix premiers pas. La tolérance que le plan s'autorisait n'a jamais eu à servir.

## Le défaut qu'aucun test n'aurait trouvé

Reste à raconter une erreur, parce qu'elle est instructive et qu'on l'a commise.

Chaque paquet de produits était écrit d'une façon qui semblait naturelle : « envoie le premier au GPU **et** envoie le second ; si l'un des deux n'a pas pu partir, refais tout sur le processeur ». Le piège est dans le « refais tout ». Si le premier produit était bien parti et le second non, le processeur refaisait le premier une seconde fois. Pour un produit qui *écrit* son résultat, aucune conséquence : la seconde écriture écrase la première. Mais plusieurs de ces produits n’écrivent pas, ils *ajoutent* — ce sont les gradients des poids, qu'on accumule sur les seize leçons d'un lot. Ceux-là auraient été comptés deux fois.

Le plus gênant est que ce défaut était invisible. Sur cette machine, les produits d'un même paquet ont les mêmes dimensions et vivent dans les mêmes tampons : ils partent ensemble ou pas du tout, et le cas fautif ne se présente jamais. Aucun test ne l'aurait signalé, aucune mesure non plus. Il a été trouvé en relisant le code écrit dix minutes plus tôt — ce qui est le seul filet disponible pour cette catégorie d'erreurs.

La correction sépare la question de la réponse : une fonction demande d'abord, pour chaque produit du paquet, s'il peut partir ; et l'on n'envoie rien avant que le paquet entier soit accepté.

## Pour les curieux : pourquoi un seuil ne savait pas trier

La première version du plan prévoyait de choisir les produits portés d'après leur taille : un seuil sur le nombre de termes, au-dessous duquel un produit reste sur le processeur. Les chiffres paraissaient nets — le réseau intermédiaire pèse 838 millions de termes par couche, les projections de l'attention 419 millions. Un seuil à 500 millions séparait proprement les deux familles.

La troisième relecture du plan a montré que c'était faux. Ces deux nombres valent pour une leçon de quatre cents tokens, et les leçons vont de quelques dizaines à mille vingt-quatre. Une leçon courte fait tomber le réseau intermédiaire **sous** le seuil ; une leçon longue fait monter l'attention **au-dessus**. Le seuil n'aurait pas trié les familles : il aurait trié les leçons, et laissé silencieusement une partie du travail là où elle est la plus lente.

Le choix des calculs portés vient donc de l'endroit du code, décidé par la mesure, et le seuil n'est plus qu'un garde-fou contre un produit si petit que son envoi coûterait plus que son calcul. Sa valeur par défaut est descendue de mille à cent millions de termes, et elle ne porte plus aucune décision.

## La suite

Le réseau intermédiaire et le vocabulaire sont portés, les projections de l'attention restent sur le processeur par choix mesuré, et l'attention tête par tête attend qu'on accepte de la restructurer. Cet épisode annonçait ici le pas de l'optimiseur, qui parcourt quatre tableaux d'un gigaoctet et demi à chaque pas : « exactement le genre de travail qu'un GPU aime ». Un relevé fait juste après a montré que c'était faux, et la correction mérite d'être lue avant la suite. Le pas de l'optimiseur ne pèse que **0,5 %** du temps : il est déjà partagé entre tous les cœurs, et il tourne à 258 gigaoctets par seconde, c'est-à-dire la vitesse à laquelle cette machine sait lire sa mémoire. On ne peut pas aller plus vite que la mémoire, ni sur le processeur ni sur le GPU.

Le même relevé a trouvé beaucoup mieux, et là où personne ne regardait : pendant que le GPU calcule, **le processeur attend, et il attend quarante pour cent du temps**. Les deux travaillent l'un après l'autre, jamais ensemble. Les faire travailler en même temps vaudrait, à lui seul, plus que tout ce que ce chantier a pris jusqu'ici. C'est le sujet de l'épisode suivant. Et une question plus intéressante encore attend derrière : l'entraînement en demi-précision, qui promet un facteur deux de plus, mais dont il faudrait d'abord prouver qu'il apprend la même chose.
