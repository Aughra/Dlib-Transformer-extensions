# Dlib Transformer Extensions sur macOS, épisode 86 : les quatre pas qui manquaient

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé depuis [l'épisode 84](84-les-seize-lecons-qui-sattendaient.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B) ; l'atelier instruit l'apprenti à **1 545 tokens/s**. Cet épisode ne mesure rien de nouveau : il vérifie, pour la première fois jusqu'au bout, une chose qu'on croyait acquise.

Suite de l'épisode 84 : onze étapes avaient rendu l'atelier d'entraînement presque trois fois plus rapide, et chacune s'était accompagnée de la même phrase rassurante — « le modèle appris reste identique ». Cette phrase vient d'être mise à l'épreuve, et elle n'a pas tenu.

## Dix pages d'un livre photocopié

Le chantier consistait à confier au processeur graphique du Mac une partie des calculs de l'entraînement, jusque-là faits par le processeur central. À chaque étape, on vérifiait que rien n'avait bougé de la façon suivante : on relançait l'entraînement, on le laissait faire **dix pas**, et on comparait les trois chiffres qu'il affiche à chaque pas — la perte, l'accord et la norme des gradients — avec ceux de la version d'avant. Dix fois trois chiffres identiques, on passait à l'étape suivante.

C'est comme vérifier une photocopie de livre en lisant les dix premières pages. Si elles sont fidèles, la machine fonctionne : l'inférence est tentante. Mais un entraînement n'est pas un livre, c'est une **route** : chaque pas part d'où le précédent s'est arrêté. Une erreur minuscule au dixième pas n'est pas une erreur minuscule au cinq-centième, parce qu'elle a eu le temps de dévier la trajectoire.

L'entraînement complet de l'apprenti fait **570 pas**. On en avait vérifié dix.

## Le pas 14

On a donc refait l'entraînement en entier, aux réglages exactement identiques à ceux de l'élève retenu début décembre : le même petit modèle de départ, les mêmes 4 788 leçons dictées par le grand modèle, deux époques, les mêmes nombres partout. Et on l'a comparé, pas par pas, à la trace complète d'un entraînement mené **avant** que le moindre calcul ne parte sur le processeur graphique.

Les treize premiers pas sont identiques, chiffre pour chiffre. Le quatorzième ne l'est plus : l'accord passe de 59,31 % à 59,29 %. Deux centièmes de point.

Les contrôles s'arrêtaient au dixième pas. Il en manquait **quatre**.

Et ensuite la différence s'installe : sur les 570 pas, **458 finissent par différer**.

## Trois interrupteurs pour trouver le coupable

Restait à savoir lequel des onze changements avait rompu l'égalité. L'atelier garde pour chacun un interrupteur, qui remet le comportement d'avant sans recompiler — une précaution prise étape après étape, et qui vient de payer. On les a actionnés un à un, comme on débranche les appareils d'une maison pour trouver celui qui fait sauter le disjoncteur.

| Ce qu'on éteint | Ce qui se passe |
|---|---|
| Tout le processeur graphique | les trente premiers pas redeviennent **identiques** |
| Le chevauchement des leçons | la différence revient, au pas 14, **aux mêmes chiffres** |
| La nouvelle façon de sommer la norme | la différence revient, au pas 14, **aux mêmes chiffres** |

Le verdict se lit tout seul. Le chemin du processeur central n'a pas été abîmé : onze étapes de modifications l'ont laissé intact au chiffre près. Et les deux changements qu'on soupçonnait sont **innocents** — mieux, ils sont confirmés : ils affirmaient ne pas déplacer un seul chiffre, et c'est exact. Les trois variantes qui emploient le processeur graphique donnent même des résultats identiques **entre elles** : ce chemin-là est parfaitement reproductible. On l'a vérifié une fois de plus sans le chercher : deux entraînements lancés à trois quarts d'heure d'écart, sur une machine différemment occupée, ont donné les **mêmes chiffres** aux 251 pas comparés. Ce n'était pas évident : il y a maintenant un second fil d'exécution et une file de commandes envoyées à une autre puce, deux choses qui ne garantissent en général aucun ordre.

Il ne reste donc qu'une cause possible, et c'est celle qu'on ne peut pas corriger.

## Deux caissières, le même panier

Une bibliothèque de calcul matriciel ne fait pas les additions dans l'ordre où on les lui donne : elle découpe le travail en morceaux, les répartit, et additionne les morceaux. Celle du processeur central et celle du processeur graphique ne découpent pas de la même façon — elles n'ont pas les mêmes contraintes, ni le même nombre d'unités de calcul.

Or une addition de nombres à virgule flottante **n'est pas associative** : additionner trois nombres dans un ordre ou dans l'autre peut donner deux résultats qui diffèrent au dernier chiffre représentable. Deux caissières qui scannent le même panier dans un ordre différent annoncent le même total au centime ; si on leur demandait le total au millionième de centime, elles ne seraient plus d'accord.

Autrement dit : l'égalité au bit entre les deux chemins était **hors de portée dès le premier calcul porté sur le processeur graphique**, c'est-à-dire dès la première étape du chantier. Ce qu'on vérifiait depuis onze étapes, sans le savoir, ce n'était pas que les deux calculs donnaient le même résultat — c'était que leur écart restait encore sous la quatrième décimale affichée. Pendant treize pas.

## Ce qui dérive, et ce qui tient

Il faut maintenant deux phrases, et surtout ne pas s'arrêter à la première.

La première : la trajectoire **dérive**, et de plus en plus. Sur les cent premiers pas, l'écart maximal est de 0,0001 sur la perte et 0,0010 sur la norme des gradients — invisible. À la seconde époque, il atteint 0,0083 sur la perte, 0,40 point sur l'accord et 0,88 sur la norme des gradients, soit environ un cinquième de sa valeur. Ce n'est plus du bruit d'affichage.

La seconde : le **résultat**, lui, tient. L'entraînement s'arrête douze fois en chemin pour s'évaluer sur des leçons qu'il n'a jamais apprises, et c'est ce chiffre-là qui dit si l'élève a appris. Aux onze évaluations comparées, les deux entraînements ne s'écartent jamais de plus de **0,0001** sur la perte et **0,02 point** sur l'accord. Au dernier pas, l'un donne 0,9834 et l'autre 0,9838.

Les deux routes ne se superposent pas, et elles arrivent au même endroit. C'est exactement ce que le critère du chantier demandait en le disant mieux que nous : « le même accord à peu de chose près ». Ce sont les comptes rendus d'étape qui ont durci la formule au-delà de ce qu'ils mesuraient.

## Corriger ses propres textes

Une documentation qui affirme plus que ce qu'elle a vérifié est un défaut, au même titre qu'un test qui mentirait. Il a donc fallu reprendre nos textes : sept passages des notes de version annonçaient « le modèle appris est identique », dont un « identique au bit » que personne n'avait jamais vérifié à ce niveau-là ; sept lignes du tableau des différences disaient la même chose ; la feuille de route généralisait en « toutes les étapes ». Tous disent maintenant ce qui a été vérifié — dix pas — et renvoient à ce que la vérification complète a trouvé.

Deux changements y gagnent, au passage : ceux dont les interrupteurs ont prouvé qu'ils ne déplacent effectivement pas un chiffre. Ils affirmaient quelque chose de vrai, et ils peuvent maintenant le dire avec une preuve.

## Deux maladresses, puisqu'elles font partie de l'histoire

La première : le second passage a été lancé en écrivant dans le **même fichier** de journal que le premier, qu'il a donc écrasé. Les chiffres en avaient été extraits, mais la pièce à conviction a disparu et il a fallu refaire le passage. L'erreur est facile à commettre, et on l'a commise.

La seconde : on a d'abord cru l'entraînement long de 1 140 pas, parce que chaque ligne affiche « pas N sur 570 » et qu'il y a deux époques. En réalité il fait 285 pas par époque, numérotés de 1 à 570 **au total** — 4 549 leçons d'entraînement par paquets de seize. Ce chiffre faux était déjà parti dans deux documents ; il a été rectifié.

Il y a enfin une chose qu'on ne s'expliquait pas en écrivant ces lignes, et qu'on ne cachera pas : deux passages ont été **arrêtés net dans leur dernière minute**, après avoir pourtant franchi les 570 pas, juste avant d'écrire leur évaluation finale. Le journal de la surveillance thermique est muet, et l'atelier figure dans la liste des programmes qu'elle épargne ; le système n'a enregistré aucun plantage. On en avait conclu que l'arrêt venait de l'extérieur de la machine.

**Correction, ajoutée à l'étape suivante** (le reste de l'épisode est inchangé) : c'était bien la mémoire du Mac, et la phrase ci-dessus était fausse. Le programme fuyait 161 mégaoctets par pas et finissait par dépasser les soixante-quatre gigaoctets de la machine ; le système tue alors le plus gros consommateur sans laisser de rapport, et c'est précisément cette absence de trace qu'on avait prise pour une preuve d'innocence. Le récit de cette méprise, et du défaut qui la causait, est [l'épisode 87](87-la-corbeille-quon-ne-vidait-jamais.md).

## Une corroboration qu'on ne cherchait pas

Ce passage n'était pas une mesure de vitesse, et il ne peut pas en être une : une seule séance, aucune alternance entre les deux versions, ce que la méthode du projet interdit. Mais il a tout de même relevé ses tokens par seconde à chacun des 570 pas, et la médiane passe de 523 à 1 447, soit **×2,77**.

Le gain du chantier, établi proprement par quatre tours alternés sur dix pas, était annoncé à ×2,82. Deux méthodes, deux séances, deux échelles — et 2 % d'écart. C'est la première fois que ce chiffre est vu sur un entraînement entier plutôt que sur dix pas.

## Pour les curieux : la commande, et ce qu'elle rend

L'entraînement se refait à l'identique en nommant explicitement tous ses réglages, le tirage aléatoire étant fixé dans le programme :

```
atelier_eleve instruire <apprenti.gguf> <lecons.bin> <sortie.gguf> 2 5e-5 16 1.0
```

Chaque pas écrit une ligne, et c'est elle qu'on compare :

```
epoch 1 step 13/570: loss 1.7098, agreement 62.35 %, gradient norm 7.938, rate 2.17e-05
epoch 1 step 14/570: loss 1.7737, agreement 59.31 %, gradient norm 8.330, rate 2.33e-05   <- référence
epoch 1 step 14/570: loss 1.7737, agreement 59.29 %, gradient norm 8.330, rate 2.33e-05   <- avec le GPU
```

Les trois interrupteurs s'actionnent par l'environnement, sans recompiler, et chacun s'arrête après trente pas :

```
ATELIER_GPU=0        ATELIER_PAS=30 atelier_eleve instruire …   # tout sur le processeur central
ATELIER_PIPELINE=0   ATELIER_PAS=30 atelier_eleve instruire …   # sans le chevauchement des leçons
ATELIER_NORME_SEQ=1  ATELIER_PAS=30 atelier_eleve instruire …   # norme sommée à l'ancienne
```

Et l'écart, mesuré sur les 570 pas :

| | Cent premiers pas | Maximum sur tout l'entraînement |
|---|---|---|
| Perte | 0,0001 | 0,0083 (pas 392) |
| Accord | — | 0,40 point (pas 466) |
| Norme des gradients | 0,0010 | 0,88 (pas 455) |
| Évaluations sur leçons inconnues | 0,0001 de perte, 0,02 point d'accord | les mêmes |

## La suite

Le chantier de l'atelier avait deux pistes encore ouvertes, et toutes deux étaient décrites comme « menaçant pour la première fois l'égalité au bit ». On sait maintenant que cette phrase est fausse : l'égalité au bit est perdue depuis la première étape. Ce que ces pistes menacent, c'est la **tolérance** qu'on vient de mesurer — et c'est elle, désormais, qu'il faudra surveiller, sur un entraînement entier et non sur dix pas.

Changer d'étalon ne rend pas le travail moins rigoureux. Cela le rend seulement honnête sur ce qu'il prouve.
