# Dlib Transformer Extensions sur macOS, épisode 89 : les quatre portes qui donnaient sur le même mur

> **Repère de vitesse** (Mac mini M5 Pro) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B) ; la lecture gagne 1,0 à 1,3 % à la fin de cet épisode. Mesures neuves, après 16 384 tokens de question : écriture **50,0 tokens/s** contre 50,2 pour llama.cpp et 54,8 pour MLX ; lecture **1 810 tokens/s** contre 1 171 et 2 012.

Suite de l'épisode 88 : le module d'anonymisation avait repris son nom. Cet épisode-ci ne rend rien à personne. Il raconte une étape où quatre chantiers ont été ouverts et quatre chantiers refusés — et où l'on a fini par comprendre que les quatre portes donnaient sur le même mur.

## Quatre portes, un seul mur

Le moteur de Gulliver écrit les mots d'une réponse l'un après l'autre. À chaque mot, il relit tout ce qu'il a en mémoire de la conversation. Plus la conversation est longue, plus cette relecture pèse : après 16 384 mots de question, elle occupe les trois quarts du travail du processeur graphique.

L'étape précédente avait laissé une liste de pistes pour alléger cette relecture. Elles ont toutes été essayées, dans l'ordre :

| Piste | Octets économisés | Temps gagné |
|---|---|---|
| Garder la mémoire de conversation en 4 bits au lieu de 8 | −47 % | −10,6 % |
| Faire lire les mots d'un brouillon par le chemin prévu pour les questions | (il recopie tout) | 1,64 fois plus lent |
| Faire servir une seule lecture à deux mots à la fois (« la tuile ») | −50 % | **0 %** |
| Découper la mémoire en tranches plus grandes ou plus petites | — | rien, le réglage en place était le meilleur |

Quatre portes, quatre échecs. Et le dernier chiffre est le plus parlant : la tuile divise la lecture par deux et met **exactement le même temps**.

## Le camion à moitié vide qui met le même temps

Imaginons un camion qui fait une tournée de livraison. On le charge de moitié, en espérant qu'il revienne plus tôt. Il revient à la même heure. La conclusion est sans appel : ce n'est pas le poids qui dicte la durée, c'est le trajet.

C'est exactement ce que dit la mesure. Pour une passe de huit mots après 16 384 de question, l'ancien noyau lit 9,66 gigaoctets en 57,8 millisecondes — 167 gigaoctets par seconde. La tuile lit 4,83 gigaoctets, la moitié, en 57,0 millisecondes — 85 gigaoctets par seconde. La puce, elle, sait lire jusqu'à 284 gigaoctets par seconde. Ni l'un ni l'autre n'approche cette limite.

Autrement dit : le moteur n'attend pas la mémoire. Il attend autre chose. Et toute optimisation qui consiste à lui donner moins à lire est, par construction, sans effet.

Ce qu'il attend, c'est d'avoir assez de travail en vol. Le processeur graphique a vingt cœurs ; chacun jongle avec plusieurs petits paquets de calcul à la fois, et c'est ce jonglage qui cache le délai des lectures. Comme une caisse de supermarché : ce qui compte n'est pas que les paniers soient petits, c'est que la file ne se vide jamais. La tuile faisait exactement l'inverse — elle rendait les paniers plus gros et la file deux fois plus courte.

Le balayage du découpage l'a confirmé en dix minutes. En tranches de 2 048 positions, le noyau ralentit de 16 % alors qu'il lit les mêmes octets et fait les mêmes calculs : seul le nombre de paquets change, 4 096 tombe à 512, soit 25 par cœur. En tranches de 32, la réunion des tranches explose et le noyau double. Entre les deux, le réglage qui était déjà en place.

## La sonde qui courait sur une autre route

Reste à expliquer pourquoi la tuile avait été écrite. Parce qu'un banc d'essai séparé — une sonde, un petit programme qui ne fait tourner que le noyau étudié — annonçait **−28,5 %**. Un chiffre franc, obtenu dans la géométrie du moteur, à volume de données égal. On a écrit le noyau. Il est juste : les huit mots d'un brouillon sortent au bit près comme avant. Il ne gagne rien.

L'erreur est instructive, et elle est entièrement du côté du portage. La sonde balayait un volume si grand qu'aucune mémoire rapide ne pouvait le retenir : elle travaillait donc dans un régime où la lecture est bien le facteur limitant, et où diviser les octets par deux paie plein tarif. Le moteur, lui, travaille dans un régime où la lecture est déjà masquée.

C'est l'erreur de qui essaie une voiture sur autoroute pour prévoir ce qu'elle consommera en ville. Le véhicule est le bon, la route ne l'est pas. Et la leçon, qu'on retiendra : **un banc d'essai doit reproduire ce qui *borne* le programme, pas seulement ce qu'il *fait*.** Avoir la bonne géométrie et le bon volume ne suffit pas.

Le code de la tuile a été retiré. Le garder derrière un interrupteur aurait obligé chaque modification future du noyau le plus sollicité du moteur à rester correcte pour un chemin qui ne sert à rien.

## L'écart qu'on poursuivait n'existait plus

Avant de chercher plus loin, une question de bon sens s'est posée : l'écart qu'on cherchait à combler est-il encore là ? Il figurait dans la feuille de route depuis la version 7.12.0 — l'écriture après 16 384 mots de question, « 25 à 45 % sous llama.cpp ». Six versions de travail avaient passé dessus depuis.

Remesuré, l'écart est de **7 %**, et il est **nul** au réglage par défaut du concurrent. En lecture, Gulliver garde 35 % d'avance sur llama.cpp, et reste 11 % derrière MLX.

La remarque vaut d'être notée pour elle-même : un écart relevé six versions plus tôt n'est pas une donnée, c'est un souvenir. Il se remesure avant qu'on dépense une étape à le combler.

## Le thermomètre qui chauffait le malade

Il restait à savoir où passaient ces 7 %. Pas dans la relecture de la mémoire, à son optimum. Pas dans les produits par les poids du modèle, qui tournent à 90 % de ce que la puce autorise. Restaient les **trous** entre les calculs — et là, un piège attendait, qu'on a failli ne pas voir.

L'outil de relevé donne le temps de chaque noyau. Leur somme fait 19,39 millisecondes, alors qu'un mot prend 21,03 millisecondes. Différence : 1,64 milliseconde de trous, soit 7,8 % — **exactement l'écart cherché**. Une piste parfaite, un chantier tout tracé.

Sauf que pour chronométrer chaque noyau séparément, l'outil les isole les uns des autres. Le moteur, lui, les envoie tous ensemble, en un seul bloc. L'outil mesurait donc un programme qui n'est pas celui qui tourne. Sans lui, le mot tombe à 20,0 millisecondes : l'instrument coûtait 5 %, et les trous réels valent 3 %, pour l'essentiel incompressibles.

C'est le thermomètre qu'on glisse entre chaque bouchée pour mesurer la durée d'un repas, et qui fait durer le repas. Conséquence heureuse : le chantier « envoyer tous les calculs d'un mot d'un seul coup », inscrit dans la feuille de route, était **déjà fait** depuis longtemps. Il a été rayé.

## Les 60 % qu'on ne voyait pas

Le même outil cachait quelque chose de plus gros, du côté de la lecture des questions. Sur une question de 4 096 mots lue en 1 473 millisecondes, la somme de tous les noyaux ne fait que 582 millisecondes. Quarante pour cent. Le reste était une boîte noire.

L'explication est simple : les gros produits de matrices du chemin des questions ne sont pas calculés par des noyaux maison, mais confiés à une bibliothèque d'Apple. L'outil ne chronomètre que les noyaux maison. C'est une facture d'électricité qui ne détaillerait que les quatre dixièmes de la consommation.

Il a donc fallu une horloge d'un autre genre : celle du processeur graphique lui-même, qui dit quand il a commencé, quand il a fini, et combien de temps il a réellement travaillé. Elle existait déjà dans le code, mais ne servait qu'aux mots écrits, jamais aux questions lues. Étendue aux questions, elle donne la réponse par soustraction :

| Sur une question de 4 096 mots | Temps | Part |
|---|---|---|
| Le processeur graphique au travail, en un seul envoi, sans attente | 1 425,8 ms | 100 % |
| Les noyaux du moteur | 462,5 ms | 32 % |
| **La bibliothèque d'Apple** | **963,3 ms** | **68 %** |

Deux enseignements. Le premier : le processeur graphique est occupé 95,6 % du temps d'une lecture, sans attendre — il n'y a rien à grappiller du côté de l'organisation du travail. Le second : les deux tiers du temps de lecture sont entre les mains d'une bibliothèque du système, déjà très rapide, et c'est là que se joue l'avance de MLX, qui a fait le choix inverse — écrire ses propres noyaux.

Et dans les 32 % qui restent au moteur, une ligne saute aux yeux : **148,7 millisecondes, soit 10,4 % du temps de lecture, à recopier des données d'un endroit à un autre.** Presque exactement les 11 % qui séparent Gulliver de MLX.

## Le seul gain de l'étape : un pour cent

Un de ces postes de recopie était absurde, et sa correction a été le seul changement livré de l'étape. Avant de lire une question, le moteur prépare les requêtes de l'attention : il les met à l'échelle et les réarrange. Il écrivait le résultat au même endroit, en pleine précision — puis un second noyau relisait tout pour le convertir en demi-précision, qui est ce que l'attention consomme. Soit, par couche, 67 mégaoctets écrits et 67 mégaoctets relus pour rien.

C'est recopier une liste au propre avant de la traduire, alors qu'on peut traduire en recopiant. Le nouveau noyau fait les deux d'un geste, dans le même ordre d'opérations — les réponses sont identiques jusqu'au dernier chiffre de la perplexité, sur deux modèles aux chemins différents.

Gain : les deux noyaux concernés passent de 104,25 à 87,84 millisecondes, et la lecture gagne 1,0 à 1,3 %.

On en espérait 3,5 %, soit la disparition complète du premier noyau. Il n'en a rien été : le nouveau noyau coûte presque autant que l'ancien (54,30 contre 55,86 millisecondes) alors qu'il écrit **moitié moins d'octets**. Tout le gain vient du second noyau, dont un quart disparaît.

Le lecteur attentif aura reconnu le mur. Ce noyau-là non plus ne coûtait pas sa mémoire : il coûtait son calcul. Quatrième démonstration indépendante du même fait en une étape.

## Pour les curieux : les chiffres et les commandes

Les mesures contre les autres moteurs, Qwen3-4B en Q4_K_M, 16 384 mots de question puis 64 écrits, deux essais en alternance :

```
Lecture   Gulliver 1 810   llama.cpp 1 171 (−35 %)   MLX 2 012 (+11 %)
Écriture  Gulliver 50,0    llama.cpp 50,2 (±0 %)     MLX 54,8 (+10 %)
Écriture  llama.cpp à son meilleur réglage : 53,5 (+7 %)
```

L'encadrement de l'unité du compteur du processeur graphique mérite un mot, parce qu'il valide tout le reste. Apple ne garantit pas que ce compteur donne des nanosecondes. On l'a encadré par deux impossibilités physiques : le débit des poids ne peut pas dépasser la capacité de la puce, ce qui impose au moins 0,866 nanoseconde par unité ; et la somme des noyaux ne peut pas dépasser la durée du mot, ce qui impose au plus 1,085. C'est donc la nanoseconde à 12 % près — et comme toutes les conclusions de l'étape sont des rapports, l'unité se simplifie et n'intervient pas.

Les commandes, pour qui veut refaire les relevés :

```
GULLIVER_GPU_TIMING=1 GULLIVER_GPU_PROFILE=1 BENCH_GPU_CONTEXT=262144 \
  build/macos-gulliver/tests/bench_runtime modele.gguf 6 4096 1 0 q8 metal
GULLIVER_ATT_PART=512 GULLIVER_GPU_PROFILE=4 \
  build/macos-gulliver/tests/bench_runtime modele.gguf 6 16384 8 0 q8 metal 8
GULLIVER_NO_FUSED_Q=1 ...   # l'ancien enchaînement, pour comparer
```

Un détail de méthode qui a sauvé plusieurs mesures : le Mac est partagé avec d'autres travaux, et la charge a varié de 1,6 à 19 pendant l'étape. Les temps absolus en sont gonflés. Mais le relevé par noyau lit l'horloge du processeur graphique, insensible à cela, et les deux versions comparées tournent dans la même séance, en alternance. C'est ce qui permet de conclure sur un gain de 1 %.

## La suite

Deux postes de recopie restent : celui qui défait le réarrangement sur les résultats, et celui qui rassemble la mémoire de conversation. Ensemble, 51 millisecondes sur une question de 4 096 mots.

Mais la leçon de l'étape interdit de s'y jeter. Avant d'écrire une ligne, il faudra savoir ce qui les borne — comme on l'a fait pour la relecture de la mémoire, en balayant leur découpage et en comparant leur débit à ce que la puce autorise. Sans cela, on refera un chantier de deux heures pour un gain de 1 % en espérant 3,5 %.

Et la grande question reste posée, intacte : les deux tiers du temps de lecture sont dans une bibliothèque d'Apple. MLX a choisi d'écrire les siens, et il a 11 % d'avance. Onze pour cent pour deux tiers du travail : c'est peu, et cela dit que la bibliothèque est bonne. La trancher ou non sera le sujet d'une autre étape.
