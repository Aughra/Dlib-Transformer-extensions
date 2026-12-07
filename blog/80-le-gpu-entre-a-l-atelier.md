# Dlib Transformer Extensions sur macOS, épisode 80 : le GPU entre à l'atelier

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé pour les modèles de référence depuis [l'épisode 68](68-la-tete-trop-large.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B). Nouveau à cette étape, et sans rapport avec la génération : l'atelier instruit l'apprenti à **640 tokens/s** au lieu de 547.

Suite de l'épisode 79 : l'atelier sait instruire un apprenti, mais il calcule tout sur le processeur, et un entraînement complet demande des heures. Le Mac a un GPU qui ne fait rien pendant ce temps. L'idée est évidente ; la façon de s'y prendre l'était beaucoup moins.

## D'abord mesurer, parce que l'évidence se trompe

On croyait savoir où allait le temps. Un modèle de langage finit chaque passage par une projection sur son vocabulaire : cent mille mots, chacun comparé à ce que le modèle vient de calculer. C'est le plus gros produit de matrices de la maison, et on le prenait pour l'essentiel du travail.

Un relevé des trente produits de matrices de l'entraînement, chacun chronométré à sa place, a dit autre chose :

| Où va le temps d'un entraînement | Part |
|---|---|
| Les gros produits des couches (projections d'attention, MLP) | 56,5 % |
| Le bloc du vocabulaire | **17,1 %** |
| L'attention tête par tête | 8,0 % |
| Tout le reste : normes, SiLU, softmax, optimiseur, lecture des leçons | 18,4 % |

Un sixième, pas la majorité. Et même en rendant ce sixième gratuit, on ne gagnerait qu'un septième du total. Le calcul est désobligeant mais il valait mieux le faire avant d'écrire mille lignes de Metal plutôt qu'après.

## La mauvaise nouvelle qu'il valait mieux connaître

Une deuxième mesure a été plus désagréable encore. Avant de porter quoi que ce soit, on a demandé au GPU et au processeur de faire les mêmes produits, en alternance, sur les formes exactes de l'entraînement :

| Forme | Processeur | GPU | Rapport |
|---|---|---|---|
| vocabulaire, 400 × 100 352 × 1 024 | 2 472 GF/s | 4 604 GF/s | **×1,86** |
| MLP, 400 × 2 048 × 1 024 | 1 785 | 3 297 | ×1,85 |
| attention, 400 × 1 024 × 1 024 | 1 353 | 1 159 | **×0,86** |

Le GPU ne gagne que sur les matrices larges. Sur les carrés de mille vingt-quatre — c'est-à-dire sur les quatre projections de l'attention — il **perd** quinze à vingt pour cent. Le processeur du M5 n'est pas un figurant : Accelerate y emploie des accélérateurs matriciels qui tiennent tête au GPU dès que la matrice n'est pas très large.

Cela change le chantier. Il ne s'agit plus de « tout mettre sur le GPU » mais de porter ce qui gagne et de laisser le reste où il est. C'est moins héroïque et c'est plus rapide.

## Le plan de travail partagé

Reste un obstacle qui, sur une machine ordinaire, suffirait à tout annuler. Les poids du modèle, leurs gradients et les deux mémoires de l'optimiseur font quatre tableaux d'un gigaoctet et demi chacun. Les envoyer au GPU avant chaque produit et les rapatrier après coûterait bien plus que le produit lui-même.

Sur une machine ordinaire, le processeur et la carte graphique sont deux cuisines séparées par un couloir : tout ce qu'on veut faire cuire d'un côté doit traverser. Sur un Mac à puce Apple, il n'y a qu'un plan de travail, et les deux cuisiniers y posent leurs plats. Un tampon Metal n'est pas « la mémoire du GPU » : c'est la même mémoire, avec une adresse que le processeur lit comme n'importe quelle autre.

Il a donc suffi d'un petit allocateur — quelques dizaines de lignes — qui demande sa mémoire au GPU et se comporte, côté processeur, comme un tableau de nombres ordinaire. Les quatre gigaoctets de l'entraînement y sont passés sans qu'une seule ligne de calcul change. Vérification : perte et accord identiques au chiffre près, et le temps par pas rigoureusement le même — **143,75 secondes de part et d'autre**, sur quatre tours alternés. Prendre sa mémoire au GPU ne coûte rien.

## Cinq pour cent trouvés par terre

C'est à ce moment qu'on a vu quelque chose qui n'avait rien à voir avec le GPU.

Pour que les tableaux de travail de l'entraînement puissent vivre dans la mémoire du GPU, il ne faut pas les redemander à chaque leçon : une allocation par leçon coûterait plus que tout le portage ne rapporte. En allant voir comment ils étaient créés, on a découvert que l'entraînement construisait un **jeu de tableaux neuf pour chaque leçon** — seize fois par pas, dont un tableau de cent soixante mégaoctets. Comme un élève qui rachèterait cahier et crayons à chaque exercice.

Il en garde maintenant un seul. Trois lignes changées, pas une de Metal, et **cinq pour cent de plus** : 547 tokens par seconde contre 576, en mesures alternées et sans chevauchement entre les deux séries.

C'est plus que ce que le portage du vocabulaire sur le GPU pouvait rapporter au mieux. La leçon se retient : avant de porter un calcul sur un processeur plus rapide, regarder ce que le calcul fait d'inutile là où il est.

## Deux lettres, un seul passage à la boîte

Le bloc du vocabulaire, c'est trois produits : la projection à l'aller, et ses deux gradients au retour. Entre les deux, le programme calcule la perte sur le processeur, et il doit donc attendre le GPU à cet endroit — c'est inévitable.

Les deux gradients du retour, en revanche, se suivent sans rien entre eux. On les a donc envoyés **ensemble** : deux produits encodés à la file, une seule attente pour les deux. Comme on ne fait pas deux allers-retours à la boîte aux lettres pour poster deux enveloppes.

Le résultat se lit d'un coup d'œil, en mesures alternées sur le même programme, la seule différence étant que le GPU travaille ou non :

| Ce qu'on a porté | Processeur | GPU | Gain |
|---|---|---|---|
| la projection de l'aller, seule | 566 tokens/s | 581 | +2,7 % |
| plus les deux gradients du retour | 574 | **640** | **+11,4 %** |

Mis bout à bout avec les cinq pour cent trouvés par terre, l'entraînement de l'apprenti est passé de 547 à 640 tokens par seconde : **dix-sept pour cent**. Pour un bloc qui ne pesait qu'un sixième du travail, c'est un peu plus que l'arithmétique ne le promettait — probablement parce que deux produits dans un même envoi amortissent mieux leur préparation qu'un produit tout seul.

## Les deux fois où on s'est trompé, et comment on l'a vu

Deux prévisions écrites noir sur blanc dans le plan se sont révélées fausses, et c'est précisément pour cela qu'on les écrit d'avance.

La première concernait la mémoire. Sur les **deux** premiers tours de mesure, le GPU paraissait coûter un point et demi : les deux passages avec sa mémoire étaient plus lents que les deux sans, sans chevauchement. On l'a noté comme un coût réel et assumé. Les deux tours suivants ont dit le contraire, et la moyenne des huit passages est exactement nulle. Les règles du projet demandent quatre mesures alternées au minimum ; sur un écart de l'ordre du pour cent, ce minimum ne suffit pas, et il faut doubler avant de conclure.

La seconde concernait la projection de l'aller. Le plan annonçait qu'elle pourrait être **plus lente** sur le GPU, puisqu'elle ajoute une attente sans en retirer aucune. Elle gagne 2,7 %. Le produit est assez gros pour payer son attente à lui seul.

## Ce qui n'a pas bougé d'un chiffre

Un entraînement plus rapide qui n'apprend plus la même chose ne vaut rien. Trois contrôles, dont le troisième est le plus parlant.

La perte, l'accord et la norme des gradients des dix premiers pas sont **identiques chiffre pour chiffre** entre le processeur et le GPU — pas « à la tolérance près » : identiques. Le juge de dernier recours, qui compare la passe arrière à des différences finies et calcule en double précision, donc toujours sur le processeur, est inchangé. Et l'outil qui confronte les logits de l'élève à ceux du moteur de Gulliver — c'est-à-dire exactement la sortie du bloc qu'on vient de porter — donne le même écart des deux côtés : 0,03403 sur des logits de 31,12, et le même mot le plus probable aux vingt-quatre positions contrôlées.

## Pour les curieux : le seuil, et une dimension inhabituelle

**Un seuil, pas une bravade.** Puisque le GPU perd sur les matrices carrées, un produit n'y va que si son nombre de termes dépasse un seuil, réglable par `ATELIER_GPU_MIN`, exprimé en millions de termes, mille par défaut. Le bloc du vocabulaire d'une leçon moyenne en compte quarante mille millions ; les produits des couches, moins de mille. On ne sort pas le camion pour livrer une lettre.

**Cent mille lignes d'un coup.** Le gradient des mots du vocabulaire est une matrice de 100 352 lignes, à obtenir en transposant l'opérande de gauche. C'est une dimension bien plus grande que tout ce que le moteur demande d'habitude à Metal Performance Shaders, et un refus aurait été une surprise coûteuse à découvrir au milieu d'un entraînement de deux minutes. On l'a donc mise dans le test unitaire, sur la vraie largeur de vocabulaire mais sur peu de colonnes pour que le test reste léger : MPS accepte, avec un écart de 6·10⁻⁸.

**Le témoin est dans le même programme.** Toutes les mesures de cette étape comparent le même binaire à lui-même : `ATELIER_GPU=0` rend à l'atelier la mémoire ordinaire et le calcul sur le processeur. Même compilation, même séance, même machine, et la seule chose qui change est celle qu'on mesure. Comparer deux binaires différents aurait mêlé à la mesure tout ce que la recompilation change par ailleurs.

**Les commandes.**

```sh
# le relevé des trente produits de matrices, et un arrêt après dix pas
ATELIER_PROFIL=1 ATELIER_PAS=10 build/macos-gulliver/bin/atelier_eleve instruire \
    apprenti.gguf lecons.bin sortie.gguf 2 5e-5 16 1

# le témoin : tout sur le processeur, mémoire ordinaire
ATELIER_GPU=0 build/macos-gulliver/bin/atelier_eleve instruire …

# le processeur contre le GPU sur les formes de l'entraînement, en alternance
build/macos-gulliver/bin/atelier_eleve gemm apprenti.gguf
```

## La suite

Le bloc du vocabulaire est porté, et il ne pesait qu'un sixième. Les cinq sixièmes restants sont les produits des couches, qui pèsent trois fois plus — mais les porter demande d'emmener aussi ce qui les sépare : les normes, les portes SiLU, la rotation des positions, le softmax de l'attention. Les noyaux existent déjà pour la génération ; il faudra les appeler depuis l'atelier, puis écrire leurs passes arrière, qui n'existent nulle part en Metal. Et laisser les quatre projections de l'attention sur le processeur, où elles sont plus rapides.
