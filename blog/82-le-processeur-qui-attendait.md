# Dlib Transformer Extensions sur macOS, épisode 82 : le processeur qui attendait

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé pour les modèles de référence depuis [l'épisode 68](68-la-tete-trop-large.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B). Nouveau à cette étape, et sans rapport avec la génération : l'atelier instruit l'apprenti à **817 tokens/s**, contre 541 avant ce chantier — chiffre vérifié en mesurant les deux versions en alternance dans la même séance.

Suite de l'épisode 81 : le réseau intermédiaire est passé sur le GPU, l'entraînement a gagné vingt-neuf pour cent, et l'épisode se terminait sur une annonce. Cette annonce était fausse, et c'est en la vérifiant qu'on a trouvé le vrai gisement.

## L'instrument devenu aveugle

Le relevé qui avait guidé les deux étapes précédentes chronométrait chaque produit de matrices à l'endroit du code où il est appelé. Excellent outil — sauf qu'il ne chronométrait **que** les produits de matrices, et que les deux plus gros venaient de partir sur le GPU. Il mesurait désormais le tiers de ce qu'il mesurait avant, sans le dire.

Comme un relevé de dépenses qui ne compterait plus les deux plus gros postes depuis qu'on les paie par un autre compte.

On a donc écrit un deuxième relevé, qui ne suppose plus que tout le temps est dans des produits de matrices : il découpe un pas d'entraînement en huit morceaux — préparer la leçon, la passe avant, la perte, la passe arrière, remettre les gradients à zéro, calculer leur norme, le pas de l'optimiseur, et attendre le GPU. Les huit couvrent cent pour cent du temps mesuré, ce qui est le premier contrôle à exiger d'un tel découpage : s'il en manque, on ne sait pas où.

## Trois réponses, dont deux désagréables

**Le pas de l'optimiseur ne pèse rien : un demi pour cent.** L'épisode précédent l'annonçait comme le prochain chantier — « quatre tableaux d'un gigaoctet et demi parcourus à chaque pas, exactement le genre de travail qu'un GPU aime ». C'était faux, et la raison est instructive : cette boucle est déjà partagée entre tous les cœurs, et elle lit et écrit sa mémoire à deux cent cinquante-huit gigaoctets par seconde, c'est-à-dire exactement la vitesse à laquelle cette machine sait lire sa mémoire. Le tuyau est plein. On ne le remplira pas davantage en changeant de robinet.

**La remise à zéro des gradients ne pèse rien non plus : un dixième de pour cent.** Deuxième idée désignée par la lecture du code, deuxième démenti dans la même séance.

**Mais le processeur passe quarante pour cent du temps à attendre le GPU, les bras croisés.** Voilà ce que personne n'avait vu. Le GPU calcule trente-deux secondes, le processeur quarante-six, **l'un après l'autre, jamais en même temps**. Les faire travailler ensemble vaudrait, à lui seul, plus que tout ce que ce chantier avait pris jusque-là — et sans écrire une ligne de Metal de plus.

## Compter des pièces une par une

Avant d'y toucher, une petite chose sautait aux yeux du relevé : le calcul de la norme des gradients coûtait trois pour cent du temps. C'est le nombre qui sert à brider les gradients quand ils s'emballent, et on l'obtient en additionnant les carrés de trois cent cinquante millions de valeurs.

Le programme le faisait avec une seule boucle, une addition à la fois, sur un seul cœur — et chaque addition devait attendre la précédente, puisqu'elle s'ajoute au même total. Quatre cycles d'horloge par valeur, non pas parce que la mémoire est lente, mais parce qu'on fait la queue derrière soi-même.

On compte maintenant par piles : quatre-vingt-quatre piles de quatre millions de valeurs, chacune comptée par un cœur, puis les quatre-vingt-quatre totaux additionnés dans l'ordre. L'opération passe de deux cent quatre-vingt-sept millièmes de seconde à treize par pas, soit vingt-deux fois plus vite, et l'entraînement gagne **2,8 %**.

La taille des piles est fixe, et c'est le détail qui compte : le résultat ne dépend ni du nombre de cœurs ni de l'ordre où ils finissent, donc une autre machine donnera exactement le même nombre. Au passage, compter par piles est **plus** juste que compter d'une traite : l'erreur d'arrondi d'une somme grandit avec le nombre de termes.

## Une prédiction écrite avant la mesure

Changer l'ordre d'une somme change son dernier chiffre. Comme ce nombre sert à calculer les poids du modèle, on pouvait craindre de perdre l'égalité au chiffre près qui tenait depuis quatre étapes.

Le plan a pris le risque d'écrire d'avance que non, avec son raisonnement : l'écart est de l'ordre d'un millionième de milliardième, et ce qui en sort est arrondi en nombre à simple précision, dont le pas est dix millions de fois plus grand. L'arrondi avale l'écart.

C'est ce qui s'est passé. Perte, accord et norme des gradients identiques chiffre pour chiffre. Une prédiction vaut mieux qu'un pressentiment, parce qu'une prédiction, la mesure peut la démentir.

## Poster la lettre et s'en aller

Reste le gros morceau. Pour que le processeur et le GPU travaillent en même temps, il faut trouver des calculs dont **personne n'attend le résultat tout de suite**.

Il y en a, et ils étaient sous le nez. Quand le modèle apprend, chaque couche calcule deux sortes de dérivées : celles qui remontent vers la couche précédente — attendues immédiatement, tout le reste en dépend — et celles des poids eux-mêmes, qui s'accumulent et ne seront lues **qu'à la fin du lot**, seize leçons plus tard. Les secondes, on peut les confier au GPU et partir faire autre chose.

Jusque-là, le programme restait planté devant la boîte aux lettres à regarder le facteur partir. Il poste maintenant la lettre et s'en va : il enchaîne sur l'attention de la couche, qui est restée sur le processeur, et le GPU travaille pendant ce temps. La file d'attente de Metal étant traitée dans l'ordre, la prochaine fois qu'on attend quelque chose, les lettres précédentes sont forcément arrivées — le décalage s'obtient gratuitement, sans rien avoir à ordonner.

Le gain est de **dix pour cent et demi**, en mesures alternées sans chevauchement.

## Deux pièges, dont un tendu par nous-mêmes

**Le premier : réécrire ce que le GPU est en train de lire.** Les tableaux de travail avaient été mutualisés deux étapes plus tôt, justement pour ne plus les redemander à chaque couche. Mais un calcul laissé en vol lit encore son tableau, et la couche suivante allait le remplir. Rien n'aurait prévenu : pas d'erreur, pas de plantage, juste un modèle qui apprend un peu moins bien.

En allant voir, dans le code, qui réécrit quoi et à quel moment, on a trouvé que **deux tableaux sur cinq** seulement posaient le problème. Ceux-là existent maintenant en deux exemplaires, employés à tour de rôle selon que la couche est paire ou impaire — cinq mégaoctets, contre un gigaoctet huit pour le plus gros tableau de l'entraînement. Les trois autres étaient déjà protégés par la mécanique existante, et il n'y avait rien à faire.

**Le second, trouvé de la même façon** : la toute fin de la passe arrière ajoute à la main le gradient des mots du vocabulaire, sur le processeur — dans **le même** tableau où le GPU accumule le sien. Deux écrivains sur la même page. L'attente obligatoire a donc été placée avant cette boucle, et non après, ce qui était le réflexe naturel.

## Ce que cette étape a vraiment appris

Trois fois dans la même séance, une mesure a dit le contraire de la vérité.

La première : la norme des gradients gagnait bien ses deux secondes et demie au chronomètre, mais le temps total ne bougeait pas — parce que le GPU avait été un peu plus lent cette fois-là.

La deuxième : le relevé par phase donnait au recouvrement un gain d'un pour cent, avec une explication parfaitement convaincante (l'attente supprimée à un endroit réapparaissait à l'endroit suivant, ce qui est vrai et attendu). En mesures alternées, le gain était de sept et demi.

La troisième : deux essais lancés l'un après l'autre sous une machine chargée donnaient six cent dix-huit contre sept cent dix-neuf, soit l'inverse du résultat réel.

D'où la règle, qui vaut bien plus que les chiffres de cet épisode : **un relevé dit où le temps passe, jamais si un changement gagne.** Ce second jugement n'appartient qu'à la comparaison alternée du même programme avec lui-même, dans la même séance. C'est pour cela que chaque optimisation de ce chantier garde un interrupteur qui la désactive : non pas pour faire marche arrière, mais pour pouvoir la juger.

## Pour les curieux : les trois interrupteurs, et la file d'attente

**Trois témoins, dans le même programme.** `ATELIER_GPU=0` rend tout le calcul au processeur et la mémoire ordinaire ; `ATELIER_NORME_SEQ=1` rend à la norme sa boucle d'une seule traite ; `ATELIER_RECOUVRE=0` fait attendre le GPU à chaque étape. Sans eux, il aurait fallu comparer deux programmes compilés séparément, et la recompilation apporte avec elle tout ce qu'elle change par ailleurs.

**La fonction qui manquait existait déjà.** Le plan prévoyait d'ouvrir deux files de commandes en parallèle, ce qui était la pièce la plus risquée de l'étape. En allant lire le code du moteur avant d'écrire la première ligne, on a trouvé `flush()` — écrit deux chantiers plus tôt pour que la génération envoie sa première couche sans attendre la dernière. Elle fait exactement ce qu'il faut : envoyer sans attendre. L'étape a perdu son principal danger avant de commencer, simplement parce qu'on est allé lire au lieu de supposer.

**Les chiffres du relevé**, dix pas, apprenti Granite 4.0 350M :

| Où va le temps d'un pas | Part |
|---|---|
| la passe arrière | 56 % |
| la passe avant | 42 % |
| *dont attendre le GPU* | *41 %* |
| la norme des gradients | 3,7 %, puis 0,2 % |
| le pas de l'optimiseur | 0,5 % |
| la remise à zéro des gradients | 0,1 % |

**Le bilan du chantier, vérifié.** Chaque gain de ce chantier avait été mesuré par rapport à l'étape précédente, chacun dans sa séance ; mis bout à bout, ils annonçaient une fois et demie. Mais une chaîne de rapports n'est pas une mesure, et le programme d'avant le chantier avait été gardé exprès. Les deux versions mesurées en alternance dans la même séance donnent **540,75 contre 817 tokens par seconde**, soit **+51 %** — sans chevauchement, et avec perte, accord et norme des gradients **identiques chiffre pour chiffre entre les deux**. Sept étapes, quatre blocs de calcul déplacés sur le GPU, une addition réécrite, quatre calculs laissés en vol : pas un chiffre du modèle appris n'a bougé. Environ sept de ces points ne viennent d'aucun calcul déplacé, et dix de plus d'aucun produit porté sur le GPU : seulement de travail cessé d'être refait, et d'attentes cessé d'être subies.

## La suite

Il reste vingt pour cent du temps en attente que ce procédé ne sait pas prendre : celles de la passe avant, dont chaque résultat est attendu par la couche suivante. Pour celles-là, il faudrait travailler sur deux leçons à la fois — les seize leçons d'un lot sont indépendantes —, ce qui demande de dédoubler tous les tableaux de travail et d'additionner des gradients depuis deux endroits en même temps. Il reste aussi l'attention tête par tête, le seul endroit où le processeur est franchement mauvais, et qui demande de défaire sa parallélisation avant de la refaire. Et toujours la question la plus intéressante : l'entraînement en demi-précision, qui promet un facteur deux, à condition de prouver qu'il apprend la même chose.
