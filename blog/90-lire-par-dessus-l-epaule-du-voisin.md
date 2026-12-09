# Dlib Transformer Extensions sur macOS, épisode 90 : lire par-dessus l'épaule du voisin

> **Repère de vitesse** (Mac mini M5 Pro) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 682 tokens/s** sur 512 tokens et **2 852** sur 4 096 (4B). Mesures neuves de cet épisode : sur un modèle à experts, l'écriture après 4 096 tokens de question passe de 76,2 à **78,0 tokens/s** et après 8 192 de 62,3 à **63,8** ; en lecture, Gulliver devance llama.cpp de 3,5 % sur 512 tokens et de **42 %** sur 4 096, accélérateurs neuronaux compris chez lui.

Suite de l'épisode 89 : quatre chantiers avaient été ouverts et quatre refusés, et l'on avait compris qu'ils butaient tous sur le même mur. Il restait une chose à faire, inscrite depuis des semaines au bas de la liste : aller lire comment les autres s'y prennent. Deux moteurs libres font le même travail sur le même Mac, et leur code est public. Cet épisode raconte ce qu'on y a vu — et les deux choses qu'on en a tirées, dont aucune n'était celle qu'on cherchait.

## Trois façons de découper le même gâteau

Au cœur d'un moteur de langage, quand il écrit un mot, il y a un calcul qui relit toute la conversation. C'est le poste le plus lourd. Les trois moteurs le font de la même façon sur le papier, et de trois façons différentes dans la machine.

Pour comprendre, une image. Imaginons une équipe de trente-deux personnes devant une longue étagère de dossiers, qui doit calculer un nombre pour chaque dossier. Trois organisations sont possibles :

- **Gulliver** : chaque personne prend un dossier entier et le lit du début à la fin. Trente-deux dossiers avancent en même temps.
- **llama.cpp** : on se met à huit par dossier, chacun lisant un chapitre. Quatre dossiers avancent en même temps.
- **MLX** : les trente-deux se mettent sur le même dossier, un chapitre chacun. Un seul dossier avance, mais très vite.

Aucune n'est bête. Elles achètent des choses différentes. À huit ou trente-deux par dossier, les pages qu'on tourne au même instant sont voisines, et l'étagère les sort d'un seul geste : c'est plus efficace pour aller chercher le papier. Un dossier par personne, en revanche, laisse chacun garder son propre brouillon de calcul.

## Le détail qui change tout : qui relit, et combien de fois

En regardant de plus près, on a trouvé une différence qu'on n'attendait pas, et elle est à notre avantage.

Dans ces modèles, plusieurs questions se posent en parallèle sur les **mêmes** dossiers — quatre, parfois huit. Gulliver calcule les huit réponses pendant qu'il tient le dossier ouvert : chaque page n'est lue **qu'une seule fois**. llama.cpp, lui, refait huit passages sur l'étagère, un par question. MLX fait pareil, et n'a ajouté que récemment une variante qui divise un peu ce gaspillage ; le commentaire de son code dit précisément pourquoi elle existe.

Résultat : nos deux voisins lisent **deux à quatre fois plus de papier que nous** — et ils vont quand même sept à dix pour cent plus vite.

C'est un fait qui ne laisse aucune place au doute. Depuis trois étapes, on soupçonnait que ce calcul n'attend pas le papier mais autre chose. Trois mesures l'avaient déjà dit. Celle-ci le dit une quatrième fois, et c'est la première qui ne vienne pas de nous : deux équipes qui ont le choix ont décidé, en connaissance de cause, de gaspiller du papier. On ne gaspille pas ce qui coûte cher.

## Ce qu'ils achètent avec ce papier, et ce que nous avons payé sans le voir

Ce qu'ils achètent, c'est de la place sur la table. Chaque personne de l'équipe n'a qu'un petit bureau — un nombre fixe de cases où poser ses brouillons. Plus on lui demande de calculer de questions à la fois, plus son bureau se remplit, et moins la machine peut faire travailler de personnes en même temps.

Gulliver a donc fait, sans le dire, un échange : **du papier économisé contre des bureaux encombrés.** Nos voisins ont fait l'échange inverse.

Et là, en regardant notre propre code, on a trouvé quelque chose de gênant. Cet échange, Gulliver sait **déjà** le faire dans les deux sens : il existe un réglage qui décide, selon la quantité de travail disponible, s'il vaut mieux huit questions par personne, quatre ou deux. Ce réglage avait été posé le 23 novembre, avec une mesure à l'appui. Depuis, le calcul lui-même a été réécrit trois fois.

## Un seul bouton pour deux portes

Le réglage était un seuil unique : « en dessous de tant de travail, divise ». On l'a balayé. Voici ce que les mesures ont donné, en nombre de questions par personne, pour un modèle à experts :

| Longueur de la conversation | 8 questions | 4 questions | 2 questions |
|---|---|---|---|
| 512 tokens | 88,9 | 89,3 | **93,4** |
| 2 048 | — | **85,5** | 84,6 |
| 4 096 | 76,6 | **78,2** | 73,1 |
| 8 192 | 63,5 | **64,6** | — |
| 12 288 | **56,3** | 55,8 | — |
| 16 384 | **49,8** | 49,2 | — |

Il faut lire ce tableau en diagonale. Deux questions par personne ne valent que lorsque le travail manque vraiment, tout au début de la conversation. Quatre questions valent beaucoup plus loin. Huit ne reviennent qu'à la toute fin.

Le réglage de novembre, avec son seuil unique, faisait les deux descentes au même moment. Il était donc **juste pour les conversations courtes et faux pour les moyennes** : sur les tailles les plus courantes, il gardait huit questions par personne là où quatre valaient mieux. On a mis deux boutons à la place d'un, et la machine écrit **2,4 % plus vite** sur une conversation de quatre à huit mille mots, sans rien perdre ailleurs. La perplexité — la mesure de justesse — est identique jusqu'au dernier chiffre : le changement ne modifie aucun calcul, il les répartit autrement.

Ce n'est pas un gros gain. Mais il était gratuit, il dormait là depuis seize jours, et on ne l'aurait pas vu sans aller lire chez le voisin.

## Deux mesures qui mentaient, et deux témoins qui l'ont dit

Cette étape a aussi failli produire deux rapports faux, et dans les deux cas le plan écrit à l'avance a sauvé la mise.

**Le premier piège.** La première mesure a été faite sur le modèle que le service emploie tous les jours. Résultat : le réglage ne changeait rien du tout, trois dixièmes de pour cent, du bruit. On aurait pu conclure que ce mécanisme ne sert à rien et refermer le dossier. Mais le plan prévoyait de commencer par **reproduire le chiffre de novembre** avant de mesurer quoi que ce soit de neuf. Il ne se reproduisait pas, et il a fallu comprendre pourquoi : le modèle d'aujourd'hui a deux fois plus de travail disponible que celui de novembre. Un réglage qui décide quoi faire quand le travail manque est forcément invisible sur une machine qui n'en manque pas. Sur le bon modèle, le chiffre de novembre est revenu, et même un peu plus fort.

**Le second piège.** À la fin, en validant le changement, la moyenne annonçait un gain de 2,4 % sur les très longues conversations — aussi net que sur les moyennes. Sauf que sur les très longues, le réglage **ne change rien** : les deux versions font exactement le même travail. Un gain y était donc impossible. En regardant les chiffres bruts, on a trouvé la cause : une mesure aberrante dans un tour sur trois. Sans ce régime identique qui servait de témoin, le rapport aurait annoncé un gain sur toute la plage. Un écart là où la théorie en interdit un n'est pas une découverte : c'est un défaut de mesure.

## Le voisin avait aussi la clé d'une porte qu'on croyait fermée

En lisant le code de llama.cpp, on est tombé sur un fichier qu'on n'y cherchait pas.

Les puces M5 ont des unités de calcul neuves, faites pour les matrices. MLX les emploie, et on soupçonnait depuis des semaines que c'était là l'essentiel de son avance. La question était restée ouverte faute d'un chiffre : combien valent-elles vraiment ? Pour le savoir, il aurait fallu écrire soi-même le calcul en question, ce qui est presque tout le chantier.

Or llama.cpp l'a écrit. Et mieux : il offre un interrupteur pour l'éteindre. Le même programme, le même fichier de modèle, la même séance, avec et sans — et la réponse tombe pour le prix de deux commandes.

**Elles valent 2,8 fois.** Avec ses unités neuves, llama.cpp lit un texte de 512 mots à 2 540 mots par seconde ; sans elles, 896. Ce n'est pas un détail, c'est l'essentiel de la vitesse de lecture d'un moteur sur un M5.

Et pourtant, dans la même séance, Gulliver — qui n'a pas de calcul maison sur ces unités et confie ses matrices à une bibliothèque d'Apple — lit à **2 682**. Soit 3,5 % devant lui. Et sur un texte de 4 096 mots, 2 852 contre 2 007 : **42 % devant**.

## La bibliothèque qui faisait déjà le travail

L'explication la plus simple est aussi la plus plaisante. La bibliothèque qu'on utilise est écrite par Apple, pour ses propres puces. Elle emploie très probablement **déjà** ces unités neuves, en interne, sans rien nous demander.

Si c'est le cas — et Apple ne documente pas l'intérieur de ses bibliothèques, donc on ne peut que le constater de l'extérieur —, alors Gulliver s'en sert depuis le premier jour sans le savoir. Le grand chantier qu'on gardait pour plus tard n'était pas un chantier à faire : il était **déjà fait par le fournisseur**. C'est l'histoire de quelqu'un qui envisage de construire une route pour accéder à sa maison, et qui découvre que la route existe et qu'il l'emprunte tous les jours.

Cela éclaire aussi une mesure plus ancienne, qui restait en travers. Un calcul maison que Gulliver possède sur ces unités neuves plafonnait à douze ou quatorze unités de puissance, là où la bibliothèque d'Apple en atteint trente-quatre. On croyait comparer deux matériels ; on comparait en réalité notre code au code d'Apple, sur le même matériel.

## Ce que ça clôt

Avec cette mesure, le chantier de la vitesse n'a plus de piste ouverte qui vaille plus de deux pour cent. Les quatre portes de l'épisode 89 sont fermées, la cinquième — les unités de calcul neuves — n'est plus seulement fermée mais **réfutée**, et les deux dernières recopies qui restent sont documentées comme bornées par leur calcul, non par la mémoire.

C'est une fin qu'on n'attendait pas sous cette forme. On avait commencé en pensant qu'il y avait du retard à combler. On termine en ayant mesuré qu'en lecture Gulliver devance le plus répandu des moteurs libres de 42 % sur une question moyenne, unités neuves comprises chez lui, et qu'en écriture l'écart qui restait a fondu de quarante points à sept.

## Pour les curieux : les commandes et les sources

Les sources lues, toutes publiques :

- llama.cpp : `ggml/src/ggml-metal/kernels/fa_vec_common.metal` (le calcul d'un mot écrit), `kernels/mul_mm_tensor.metal` (le produit de matrices sur les unités neuves), `ggml-metal-ops.cpp` et `ggml-metal-impl.h` (les réglages). Dépôt `ggml-org/llama.cpp`, commit `5e01c72`.
- MLX : `mlx/backend/metal/kernels/sdpa_vector.h`, livré tel quel avec son paquet Python.

Les réglages clés, en regard des nôtres, pour une tête de 128 valeurs :

| | Gulliver | llama.cpp | MLX |
|---|---|---|---|
| Voies par position | 1 | 8 | 32 |
| Positions à la fois par simdgroup | 32 | 4 | 1 (4 préchargées) |
| Octets d'affilée par instruction | 16 | 64 | 256 |
| Questions du groupe traitées ensemble | **toutes** | 1 | 1 (ou quelques-unes) |
| Relectures du cache par mot | **1** | 4 à 8 | 4 à 8 |

Les deux témoins employés, l'un à nous, l'autre à llama.cpp :

```
GULLIVER_DEC_SPLIT8=64 ...   # reproduit l'ancien seuil unique
GGML_METAL_TENSOR_DISABLE=1 llama-bench -m modele.gguf -p 512,4096 -n 0 -r 3
```

Le second affiche, dans son journal de démarrage, `ggml_metal_device_init: has tensor = false` au lieu de `true` : c'est ainsi qu'on sait que l'interrupteur a bien agi.

Et la vérification de justesse, qui compte autant que la vitesse : la perplexité par le chemin de l'écriture, mot par mot, sur 4 095 positions notées, donne **5,3609** et 62,12 % de bonnes premières réponses — exactement les mêmes chiffres avec l'ancien réglage et le nouveau.

## La suite

Le chantier de la vitesse est instruit de bout en bout : il n'y reste rien qui vaille le travail. La suite du carnet quitte donc le moteur pour l'atelier — la partie de la feuille de route où Gulliver apprend à affiner, à alléger et à fabriquer ses propres modèles.
