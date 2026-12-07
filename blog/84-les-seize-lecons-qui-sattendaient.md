# Dlib Transformer Extensions sur macOS, épisode 84 : les seize leçons qui s'attendaient

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé pour les modèles de référence depuis [l'épisode 68](68-la-tete-trop-large.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B). Nouveau à cette étape, et sans rapport avec la génération : l'atelier instruit l'apprenti à **1 545 tokens/s**, contre **548** avant ce chantier — les deux versions mesurées en alternance dans la même séance, soit **×2,82**.

Suite de l'épisode 83 : un calcul avait été confié au GPU bien qu'il y perde quinze pour cent, parce que personne n'attendait son résultat. Cet épisode-ci commence par un instrument qui manquait depuis le début du chantier, et qui a dit quelque chose d'inattendu.

## Onze étapes sans savoir si le GPU travaillait

Depuis onze étapes, le chantier portait des calculs de l'entraînement vers le GPU du Mac, un bloc après l'autre, en mesurant chaque fois le gain. Et pendant onze étapes, personne n'avait posé la question la plus simple : **le GPU, pendant ce temps, est-il occupé ?**

La question paraît naïve. Elle ne l'est pas. On peut porter du travail sur un calculateur déjà saturé : il le fera, mais plus tard, et le gain sera nul. On peut aussi en porter sur un calculateur qui passe la moitié de son temps à ne rien faire, et là le gain existe mais il plafonne vite. Sans ce chiffre, chaque étape du chantier avançait à l'aveugle sur ce point précis.

Il se trouve que Metal, la couche graphique du Mac, horodate chaque envoi de commandes : l'heure où le GPU a commencé, l'heure où il a fini. Le pont pour les lire **existait déjà** dans le code du moteur, écrit pour autre chose et oublié là. L'étape a donc coûté trois lignes au lieu du module qu'on avait prévu d'écrire. C'est le genre de découverte qui récompense la lecture du code avant sa rédaction, et il faut dire franchement qu'une étape sur deux de ce chantier aurait été plus courte en commençant par là.

## Le chiffre qui change le sujet

Voici ce que l'instrument a répondu, sur un pas d'entraînement de 59,3 secondes :

| | Secondes | Part du pas |
|---|---|---|
| Le GPU a calculé | 32,4 | **54,6 %** |
| Le processeur a attendu le GPU | 23,9 | **40,4 %** |
| Le processeur a donc travaillé | 35,3 | 59,6 % |

Les deux calculateurs du Mac **se relaient** au lieu de travailler ensemble. Pendant que l'un calcule, l'autre regarde. Et le calcul qui en découle donne le vertige : si leurs 35,3 secondes et leurs 32,4 secondes se recouvraient parfaitement, un pas prendrait **35 secondes au lieu de 59**.

C'est une image de cuisine : deux personnes dans la même cuisine, l'une qui épluche, l'autre qui fait revenir. Si chacune attend que l'autre ait fini avant de commencer, le dîner prend deux fois plus de temps que nécessaire — alors que rien, dans la recette, n'interdit d'éplucher pendant que ça cuit.

Ce chiffre ferme une porte et en ouvre une autre. Porter davantage de calcul sur le GPU n'était plus le sujet : il est libre près de la moitié du temps. L'attention du modèle, qui occupait 17,5 % du pas et paraissait la cible évidente du relevé précédent, cessait d'en être une.

## Ce que personne n'avait remarqué dans la boucle

L'entraînement avance par **lots de seize leçons**. Une leçon, c'est une question et la réponse que le grand modèle avait écrite ; l'apprenti essaie de la deviner, on mesure son erreur, et l'on accumule les corrections à apporter à ses poids. Au bout des seize, on applique la somme des corrections d'un coup.

Et voici le fait qui dormait dans le code depuis le premier jour : **ces seize leçons ne dépendent pas les unes des autres**. Chacune lit les mêmes poids, que rien ne modifie avant la fin du lot. Aucune n'a besoin du résultat d'une autre. Elles étaient pourtant traitées l'une après l'autre, sagement, parce que c'est ainsi qu'une boucle s'écrit.

Autrement dit : pendant que la leçon numéro trois attend le GPU, les cœurs du processeur sont libres, et le travail de la leçon numéro quatre est là, prêt, sans la moindre raison d'attendre.

## Le piège, et la façon de ne pas y tomber

Reste que faire deux choses à la fois, dans un programme qui additionne des nombres à virgule, est une manière éprouvée de casser ce qu'on voulait accélérer.

Le danger est précis. Les corrections des seize leçons s'additionnent dans un même grand tableau : celle de la première, puis celle de la deuxième, et ainsi de suite. Or l'addition des nombres à virgule d'un ordinateur **n'est pas associative** : additionner dans un autre ordre donne un résultat qui diffère au dernier chiffre. Deux leçons menées de front, chacune avec son propre tableau de corrections sommé à la fin, auraient donc produit un apprenti **légèrement différent** — pas pire, pas meilleur, mais différent, et impossible à comparer chiffre pour chiffre avec le précédent. Le critère qui protège ce chantier depuis onze étapes serait tombé.

Trois façons de faire étaient possibles ; deux perdaient ce critère. Celle qui a été retenue n'avance que la **première moitié** du travail d'une leçon — celle qui devine la réponse —, parce que cette moitié-là n'écrit rien dans le tableau des corrections. Elle ne remplit que ses propres brouillons. Les seize contributions s'ajoutent donc toujours dans l'ordre des leçons, exactement comme avant.

C'est la différence entre deux cuisiniers qui écrivent dans le même carnet de commandes et deux cuisiniers dont un seul tient le carnet : le second arrangement ne demande aucune règle, aucun tour de parole, aucune surveillance.

## Le résultat

| | Sans chevauchement | Avec |
|---|---|---|
| Tour 1 | 1 042 | 1 467 |
| Tour 2 | 1 041 | 1 463 |
| Tour 3 | 1 039 | 1 490 |
| Tour 4 | 1 041 | 1 371 |
| **Moyenne** | **1 041** | **1 448** |

**+39 %**, le plus gros gain d'une étape de ce chantier. Et la justesse est identique **chiffre pour chiffre** : même erreur, même taux d'accord, même norme des corrections, aux quatre tours.

Deux remarques sur ce tableau, parce qu'un tableau de mesures se lit avec méfiance. D'abord la colonne de gauche ne varie que de trois pour mille d'un tour à l'autre : la comparaison est nette, ce qui n'a pas toujours été le cas dans ce chantier. Ensuite le quatrième tour de droite, 1 371, est plus bas que les autres — la machine s'était chargée pendant la séance. On le garde tel quel : même ce mauvais tour dépasse de 32 % le meilleur de la colonne de gauche, et effacer les mesures qui dérangent est le meilleur moyen de se tromper. L'étape précédente l'a d'ailleurs montré à l'envers : une mesure polluée avait été écartée, et le gain réel s'est révélé **plus grand** que ce qu'on annonçait prudemment.

Le chevauchement coûte 1,5 gigaoctet de mémoire — le second jeu de brouillons. Sur les 64 du Mac mini, le prix est juste.

## Pour les curieux : les trois vérifications d'avant l'écriture

Ajouter un fil d'exécution à un programme, c'est exposer d'un coup tout ce qu'il partage sans y avoir pensé. Trois points ont été vérifiés dans le code **avant** d'écrire la première ligne :

- les objets de calcul de Metal sont construits une fois au démarrage, puis seulement lus : deux fils peuvent les lire ensemble sans précaution ;
- la fonction qui lance un produit de matrices sur le GPU crée son propre objet à chaque appel, dans la liste de commandes du fil qui l'appelle : rien n'est partagé ;
- l'ouverture du GPU est une variable statique locale, et le langage C++ garantit depuis 2011 que son initialisation ne se fait qu'une fois, même si deux fils la demandent en même temps.

Aucun verrou n'était donc nécessaire. Une seule chose a dû être signalée dans le programme lui-même : le relevé par phase additionne maintenant les secondes de deux fils, si bien que ses pourcentages dépasseraient cent. Le programme l'écrit désormais noir sur blanc et renvoie au témoin qui rétablit l'ancien comportement.

Une dernière, moins glorieuse : la première version du code déréférençait un tableau non alloué quand on éteignait le chevauchement — c'est-à-dire que le **témoin de mesure** aurait planté, et sans témoin il n'y a pas de résultat. Une relecture avant compilation l'a trouvé. L'erreur est banale ; ce qui l'est moins, c'est qu'elle n'aurait pas cassé la fonction qu'on écrivait, mais l'instrument qui devait la juger.

## Le chantier, de bout en bout

Onze étapes plus tard, on a remis côte à côte le programme d'avant le chantier et celui d'aujourd'hui, mesurés en alternance dans la même séance, comme la règle de ce fork l'impose :

| | Avant le chantier | Aujourd'hui |
|---|---|---|
| Tours | 547 · 551 · 544 · 551 | 1 504 · 1 561 · 1 551 · 1 564 |
| **Moyenne** | **548** | **1 545** |

**×2,82.** Une heure quarante-cinq d'entraînement en devient une petite quarantaine de minutes. Et le plus satisfaisant n'est pas le facteur : c'est que les deux programmes, celui d'avant et celui d'après, donnent la même erreur, le même taux d'accord et la même norme des corrections **au dernier chiffre**. Onze étapes, dont le transport de blocs entiers de calcul vers le GPU, et pas un bit déplacé.

## La suite

Le chantier de l'entraîneur a maintenant donné quatre gains à deux chiffres et quelques pour cent de rattrapage. Ce qui reste — l'attention du modèle découpée tête par tête, la demi-précision — demande des calculs écrits à la main pour le GPU, dans un fichier partagé avec le moteur, et menacerait pour la première fois l'égalité au dernier bit. Ce n'est pas une raison pour s'arrêter, c'en est une pour y aller prudemment.
