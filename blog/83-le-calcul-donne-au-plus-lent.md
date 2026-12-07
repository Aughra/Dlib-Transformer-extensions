# Dlib Transformer Extensions sur macOS, épisode 83 : le calcul donné au plus lent

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé pour les modèles de référence depuis [l'épisode 68](68-la-tete-trop-large.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B). Nouveau à cette étape, et sans rapport avec la génération : l'atelier instruit l'apprenti à **1 002 tokens/s**, contre 545 avant ce chantier — chiffre vérifié en mesurant les deux versions en alternance dans la même séance.

Suite de l'épisode 82 : le processeur et le GPU travaillent enfin ensemble au lieu de s'attendre. Cet épisode-là s'achevait sur une liste de ce qui restait à faire. L'étape qui suit n'y figurait pas : elle avait été écartée au début du chantier, sur une mesure que personne ne contestait.

## La mesure qui fermait la porte

Au tout début du chantier, avant d'écrire une ligne, on avait comparé le GPU et le processeur sur chacune des formes de matrices que l'entraînement rencontre. Le verdict était net et il tenait en trois chiffres : sur les matrices larges du vocabulaire, le GPU va **1,86 fois plus vite** ; sur celles du réseau intermédiaire, 1,85 et 1,68 fois ; mais sur les carrés de 1 024 sur 1 024 — ceux de l'attention — il fait **0,86 fois**, c'est-à-dire qu'il **perd quinze pour cent**.

La conclusion semblait évidente : l'attention reste sur le processeur. On ne donne pas un travail à celui qui le fait moins bien. Les épisodes 80 à 82 ont donc porté tout le reste, et à chaque relevé l'attention revenait dans la colonne « ne pas toucher ».

## L'hypothèse qu'on n'avait pas écrite

Une mesure juste peut fermer la mauvaise porte, quand la question qu'elle répond n'est pas celle qu'on pose.

« Le GPU est quinze pour cent plus lent » répond à : *qui finit ce calcul le premier ?* La question utile est : *combien ce calcul coûte-t-il à la machine ?* Les deux se confondent tant qu'un seul calculateur travaille à la fois — ce qui était le cas jusqu'à l'épisode précédent, où chaque envoi au GPU était suivi d'une attente. Le temps du GPU était alors du temps pris au processeur, et le plus rapide gagnait.

Depuis le recouvrement de l'étape 7, ce n'est plus vrai. Un calcul dont le résultat **n'est relu que plus tard** ne coûte plus le temps qu'il prend : il coûte zéro, tant que le processeur a de quoi s'occuper pendant ce temps-là. Et dans la passe arrière d'un entraînement, il y a justement une famille entière de calculs dans ce cas : les **gradients des poids**.

Il faut s'arrêter une seconde sur ce qu'ils sont, parce que « personne ne les attend » pourrait faire croire qu'ils ne servent à rien. C'est l'inverse : ce sont eux, et eux seuls, qui modifient le modèle. Ils s'additionnent dans un grand tableau de 1,4 gigaoctet, leçon après leçon, couche après couche ; au bout des seize leçons du paquet, on en prend la norme, puis l'optimiseur s'en sert pour déplacer les poids. Rien n'est jeté. Simplement, pendant ces seize leçons, **personne ne regarde ce tableau**. Les gradients des *activations*, eux, sont attendus tout de suite par la couche précédente : c'est le chemin critique.

> C'est la différence entre le sel qu'on vous passe maintenant, parce que votre plat refroidit, et les courses qu'on dépose dans le placard : on en aura besoin, mais pas avant ce soir. Le GPU peut prendre tout son temps pour ranger les courses, tant qu'il ne garde pas le sel.

> Un déménageur lent qui descend les cartons pendant que vous démontez les meubles vous fait gagner du temps. Un déménageur rapide qui vous prend le tournevis des mains vous en fait perdre. Sa vitesse n'est pas la question.

## Quatre calculs confiés à celui qui les fait mal

L'attention de chaque couche fait huit produits de matrices : quatre à l'**aller** (les projections des requêtes, des clés, des valeurs, et celle de la sortie) et quatre à l'**arrière** (les gradients des poids de ces mêmes quatre projections).

Ils ont été traités différemment, et c'est tout le propos :

| | Qui attend le résultat | Où il est calculé | Pourquoi |
|---|---|---|---|
| Les quatre projections de l'aller | la couche suivante, tout de suite | **processeur** | on l'attend, donc le plus rapide gagne — et c'est lui |
| Les quatre gradients de poids | personne, jusqu'à la fin du paquet | **GPU**, sans attente | il est plus lent, mais il ne prend rien à personne |

Deux détails ont compté. Les matrices concernées ont d'abord été déplacées dans la mémoire que le GPU sait lire — ce qui, sur un Mac, ne coûte **aucune copie** : la mémoire est la même pour les deux, un sujet déjà raconté à l'épisode 79. Et les trois gradients des requêtes, des clés et des valeurs partent **tous les trois ou aucun** : un seul des trois laissé sur le processeur et il aurait fallu attendre au milieu, ce qui annulait l'intérêt.

## Vingt-trois pour cent, et une estimation fausse d'un facteur trois

Quatre tours alternés dans la même séance, le même programme, un interrupteur pour revenir à la version d'avant : **798 tokens par seconde en moyenne sans le changement, 982 avec**. Soit **+22,9 %**, sans que les deux séries se touchent (758 à 821 d'un côté, 943 à 997 de l'autre). Le modèle appris est identique au chiffre près, aux dix premiers pas.

Le plan annonçait cinq à sept pour cent. Il s'est trompé d'un facteur trois, et il vaut la peine de dire pourquoi, parce que l'erreur est instructive : pour estimer ce que pesaient ces quatre gradients, le plan a repris un relevé fait **avant** que le réseau intermédiaire passe sur le GPU, et l'a divisé par douze produits supposés de coût égal. Deux approximations, dont une périmée. Une estimation assise sur un relevé périmé ne vaut pas mieux qu'une intuition — et c'est la première fois de ce chantier que l'erreur penche du côté agréable : les quatre estimations précédentes promettaient toutes plus que ce qu'elles ont tenu.

## Ce que l'étape change pour la suite

La leçon dépasse ses vingt-trois pour cent. Pendant trois épisodes, la question posée devant chaque calcul était : « le GPU y est-il plus rapide ? » Elle était incomplète. La bonne question en compte deux :

1. **Quelqu'un attend-il ce résultat ?** Si non, le calcul peut aller au calculateur libre, même mauvais.
2. **Si oui**, alors seulement : qui le fait le plus vite ?

Posée ainsi, la liste de ce qui reste à faire change de forme. Et le chantier, du premier pas à celui-ci, fait passer l'instruction de l'apprenti de 545 à 1 002 tokens par seconde, **×1,84**, sans qu'un seul chiffre du modèle appris ait bougé. Ce dernier chiffre n'est pas une addition des gains annoncés : les deux programmes, celui d'avant le chantier et celui d'aujourd'hui, ont été lancés quatre fois chacun en alternance dans la même séance (544,75 contre 1 001,75 de moyenne), et ils donnent au dixième pas la même perte, le même accord et la même norme des gradients, aux quatre chiffres affichés.

## Pour les curieux : la mesure

Le témoin s'appelle `ATELIER_ATTN_DW` : à `0`, les quatre gradients de poids de l'attention retournent sur le processeur, dans le même programme. C'est la seule façon honnête de mesurer — deux séances différentes sur cette machine varient de trois pour cent à elles seules, assez pour inverser un verdict, ce qui est arrivé trois fois dans ce chantier.

```
A tour 1 : 812 tokens/s      B tour 1 : 943 tokens/s
A tour 2 : 758               B tour 2 : 995
A tour 3 : 821               B tour 3 : 992
A tour 4 : 803               B tour 4 : 997
moyennes : 798,5                        981,75
```

Et à chacun des huit passages, la même ligne au dixième pas : `loss 1.7901, agreement 60.80 %, gradient norm 7.836`. Le contrôle par différences finies ne bouge pas non plus : 6,97·10⁻⁷ sur le jeton choisi, 1,1·10⁻⁵ sur la distribution du maître.

## À suivre

Il reste trois pistes, et la plus grosse est la plus ennuyeuse : la passe **avant** attend encore le GPU pendant un cinquième du temps, et rien ne peut occuper le processeur pendant ce temps-là — sauf à travailler sur **deux leçons en même temps**, ce qui demande deux exemplaires de tous les tableaux de travail. Un gros morceau, et le sujet d'un prochain épisode.
