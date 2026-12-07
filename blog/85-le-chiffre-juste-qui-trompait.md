# Dlib Transformer Extensions sur macOS, épisode 85 : le chiffre juste qui trompait

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé depuis [l'épisode 84](84-les-seize-lecons-qui-sattendaient.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B) ; l'atelier instruit l'apprenti à **1 545 tokens/s**. Cet épisode ne mesure pas une vitesse : il explique un chiffre.

Suite de l'épisode 84 : l'entraînement de l'apprenti allait deux fois et demie plus vite. Cet épisode-ci ne touche pas au moteur — il n'y avait rien à y toucher, et c'est tout l'objet de l'histoire.

## Un conseil qui se décrédibilisait tout seul

Chaque lundi, le Mac mesure tous ses modèles et écrit un conseil. Parmi les colonnes, la **perplexité** : un nombre qui dit à quel point un modèle est surpris par un texte. Plus il est bas, mieux le modèle devine le mot suivant. Les modèles installés se tiennent entre 8,7 et 28,6.

Et puis le conseil de la semaine affichait ceci :

> **Pour tout faire** : gemma-4-26B-A4B-it Q4_K_M, écriture 52,7 jetons/s après 512 tokens, **perplexité 3 022,64**, épreuve 100/100.

Trois mille vingt-deux, à côté de modèles à neuf. Un lecteur n'a que deux conclusions possibles : ou le modèle conseillé est une catastrophe, ou la mesure est cassée. Dans les deux cas, il ne croit plus le conseil — et c'est bien ce qui s'est passé.

Pire : la même famille donnait 386 pour le 12 milliards, 14 393 pour un 31 milliards, et 36 pour le petit E4B. Quatre modèles cousins, quatre ordres de grandeur.

## Ce qui rendait l'affaire étrange

Un fait, dans ce tableau, est impossible : **la perplexité montait avec la note à l'épreuve**.

| Modèle Gemma 4 | Perplexité | Épreuve |
|---|---|---|
| E2B | 69,7 | 85/100 |
| E4B | 36,6 | 90/100 |
| 12b | 386 | 98/100 |
| 26B-A4B | 3 022 | 100/100 |
| GemClone 31B | 14 393 | 100/100 |

Le modèle le plus mauvais à deviner le mot suivant répondait juste à quarante questions sur quarante. Les deux mesures ne peuvent pas être vraies en même temps — ou alors elles ne mesurent pas ce qu'on croit.

C'est la situation la plus inconfortable pour qui écrit du code : un de ses chiffres est faux, et on ne sait pas lequel.

## La règle de l'enquête : mesurer, pas raisonner

Un plan a été écrit avant la première mesure, puis relu trois fois. Il listait cinq explications possibles. Toutes les cinq sont tombées — et aucune par un raisonnement : chacune par une mesure qui disait non.

**Le jeton de début de texte.** Les modèles Gemma sont connus pour s'effondrer quand on oublie de leur mettre un marqueur de début. C'était l'explication évidente, celle qui vient en premier. Le code la rend impossible : il force ce marqueur pour cette famille, quoi que dise le fichier. Écartée en lisant trois lignes — mais il fallait les lire, et l'écrire noir sur blanc, sinon la prochaine personne reprendrait la même fausse piste.

**La découpe du texte en jetons.** Si un modèle découpait mal le texte français, il s'y casserait les dents. Mesuré : les trois Gemma découpent le texte **de façon identique**, 21 861 jetons chacun. Une découpe ne peut pas donner 36 chez l'un et 3 022 chez l'autre.

**Le vocabulaire géant.** Gemma connaît 262 000 jetons, Qwen 152 000 : avec un plus grand vocabulaire, chaque jeton porte plus d'information, et la perplexité monte mécaniquement. L'explication était commode, et c'est bien pour cela qu'il fallait la vérifier. Mesuré : Gemma rend **3,46 octets par jeton**, Qwen **3,54**. Qwen comprime *mieux*. Le biais, s'il existe, joue dans l'autre sens.

**Le plafond des logits.** Celle-ci était la plus séduisante, et elle mérite un mot, parce qu'elle était presque juste. Gemma écrase ses scores internes par une fonction en forme de S avant d'en faire des probabilités. Or cette fonction **conserve l'ordre** : elle ne change pas quel mot arrive en tête, donc elle ne changerait pas une note à l'épreuve, mais elle pourrait aplatir les probabilités, et une probabilité aplatie fait exploser une perplexité. Tout le tableau s'expliquait d'un coup. Le relevé a dit non : le modèle à 386 est **aussi confiant** que celui à 36 — 65 % de probabilité sur son premier choix contre 66 %. Rien n'est aplati.

**Le texte lui-même.** Le texte de référence est ce blog : du français technique, avec des tableaux et des chemins de fichiers. Peut-être Gemma y butait-il. On lui a donné de la prose anglaise ordinaire : le 12 milliards est resté à **392**. Et le petit E4B, lui, est monté à 60. Le texte est innocent.

## Le fait qui a tout orienté

Le relevé détaillé donne, pour chaque position du texte, le mot attendu, les vingt mots que le modèle proposait, et la confiance de chacun. En le lisant, une phrase s'est imposée : le modèle à 386 est **sûr de lui et faux**. Il est aussi confiant que son petit cousin, mais son premier choix n'est le bon que 30,8 % du temps, contre 41 % pour un modèle trois fois plus petit.

C'est une image de chef sûr de lui : il annonce son plat sans hésiter, et ce n'est pas celui qu'on avait commandé. Un modèle qui doute et qui se trompe est banal ; un modèle qui ne doute pas et qui se trompe a un défaut quelque part — dans ses poids, dans son fichier, ou dans la façon dont on le calcule.

## Huit tenseurs manquants

En listant ce que contient le fichier du modèle, un détail est apparu : la matrice qui fabrique les **valeurs** de l'attention est présente pour 40 couches sur 48. Huit manquent. Et les huit manquantes sont exactement les huit couches **globales** — celles qui regardent tout le texte, une sur six, les autres ne regardant qu'une fenêtre.

C'était le moment du soupçon : un fichier abîmé, une conversion ratée. Il n'en était rien.

**Gemma 4 fait exprès de ne pas les avoir.** Sur ses couches globales, la valeur *est* la clé : la même matrice sert deux fois. C'est une économie considérable — la moitié de la mémoire de conversation de ces couches —, et c'est écrit dans l'architecture du modèle. Les deux petits, E2B et E4B, n'en profitent pas : leurs matrices sont toutes là. C'est pour cela qu'ils ont une perplexité normale, et que leurs grands frères ne l'ont pas.

Reste le détail qui compte, celui où un portage se joue : la valeur est la clé prise **avant** sa normalisation et **avant** la rotation des positions, normalisée sans gain, et jamais tournée. Prendre la clé trois lignes plus loin dans le programme, et tout le reste serait resté juste en apparence, avec un modèle qui répond encore à peu près et qui prédit mal — le défaut le plus difficile à voir qui soit.

Le code du portage le fait dans le bon ordre. La copie est à la ligne qui suit la projection, les normalisations viennent après, la rotation ne touche que les requêtes et les clés. Et le fork avait déjà rencontré ce trait des mois plus tôt, en portant ce modèle sur le processeur graphique du Mac.

## La preuve, et elle ne vient pas de nous

Deux programmes indépendants, sur le même fichier et le même texte :

| Modèle | Gulliver | llama.cpp | Écart |
|---|---|---|---|
| gemma-4-E4B | 36,63 | 36,54 | **0,2 %** |
| gemma-4-12b | 386,05 | 389,12 | **0,8 %** |

Les deux pour mille sur le petit modèle comptent autant que les huit sur le grand : ils montrent que le portage lit cette architecture correctement, dans ses moindres détails. Et le même code, sur le grand, donne 386.

Il faut dire ce que cette preuve ne prouve pas. Deux implémentations d'accord ne garantissent pas qu'elles ont raison toutes les deux, surtout quand l'une s'est inspirée de l'autre. Trancher demanderait de faire calculer le modèle d'origine par un troisième outil, soit vingt-quatre gigaoctets à télécharger, et la décision n'appartient pas au programme. Un indice va d'ailleurs dans ce sens : une troisième implémentation, MLX, donne 1 734 là où les deux autres donnent 2 938 et 2 881 — même ordre de grandeur, mais 40 % plus bas. Cette question-là reste ouverte, et elle est écrite comme telle.

## Ce qui a été corrigé : le chiffre, non ; sa présentation, oui

Il n'y avait rien à corriger dans le moteur. Mais le problème du conseil demeurait entier : **un chiffre juste et incomparable est pire qu'un chiffre faux**, parce que personne ne peut deviner qu'il ne se compare pas.

Le conseil marque donc désormais ces perplexités d'un appel de note, et la note dit la raison : ce modèle partage ses clés et ses valeurs sur ses couches globales, sa perplexité est juste, elle ne se compare pas à celle des autres, et sa note à l'épreuve, elle, se compare. La phrase envoyée par courriel le précise aussi, puisqu'on la lit sans le tableau.

La détection est exacte et gratuite : un modèle dont une couche n'a pas sa matrice de valeurs partage ses clés. Pas de seuil arbitraire — « marquer au-dessus de cent » se serait trompé dans les deux sens et n'aurait rien expliqué.

## Pour les curieux : la conception écrite avant les mesures était fausse

Le plan prévoyait d'afficher, à côté de la perplexité, la taille du vocabulaire du modèle, « puisque Gemma en a 262 000 contre 152 000 à Qwen ». C'est l'hypothèse que la mesure a réfutée ensuite.

Sans cette mesure, le programme afficherait aujourd'hui une **fausse raison à côté d'un vrai chiffre** — ce qui est plus nuisible que de ne rien dire, et beaucoup plus difficile à détecter ensuite, puisque l'explication est plausible et qu'elle rassure.

L'autre détail technique mérite d'être dit, parce qu'il a guidé la façon de coder. Le programme du conseil est le portage en C++ d'un ancien outil, et les tests comparent sa sortie, ligne à ligne, à celle de l'ancien sur de vraies mesures : c'est la seule preuve que le portage est fidèle. Ajouter une colonne au format des données aurait tout décalé et obligé à réécrire les références — c'est-à-dire à perdre la preuve. Le marqueur voyage donc sur une **ligne nouvelle**, que le programme ignore quand elle est absente. Sur les données d'avant, la sortie est identique octet pour octet, et les quatre comparaisons passent sans qu'un seul fichier de référence soit touché.

Et le test du cas nouveau a été vérifié dans les deux sens : il échoue quand on retire le code qu'il contrôle. Un test qui passe toujours ne prouve rien.

## La suite

Le chantier de l'entraîneur a deux pistes qui restent, et toutes deux menaceraient pour la première fois l'égalité au dernier bit. Avant cela, il y a plus simple et plus utile : un apprenti à installer, et quelques lignes de la feuille de route que personne ne regarde parce qu'elles sont petites — comme celle, réglée au début de cette étape, qui faisait échouer un test pendant soixante-six secondes sans dire pourquoi.
