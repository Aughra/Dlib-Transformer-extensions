# Dlib Transformer Extensions sur macOS, épisode 87 : la corbeille qu'on ne vidait jamais

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé depuis [l'épisode 84](84-les-seize-lecons-qui-sattendaient.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B) ; l'atelier instruit l'apprenti à **1 545 tokens/s**. Cet épisode ne change aucune vitesse. Il corrige une fuite de mémoire que personne n'avait vue, et qui touchait aussi le service de chat.

Suite de l'épisode 86 : la vérification de l'atelier d'entraînement était presque complète. Presque — il manquait un chiffre, celui de la mesure finale, et trois entraînements de suite étaient morts à quelques minutes de le produire. L'épisode précédent écrivait que cet arrêt venait « de l'extérieur du Mac ». C'était faux, et la vraie cause valait largement un épisode à elle seule.

## Trois morts sans un mot

Le programme d'entraînement franchit 570 pas, puis fait une dernière mesure sur 239 leçons mises de côté. C'est ce dernier chiffre qui dit ce que l'élève a appris. Trois fois de suite, le programme a disparu avant de l'écrire : le premier passage au pas 550, les deux autres juste après le 570.

Disparu, pas planté. Aucun message d'erreur, aucun rapport de plantage dans les dossiers où macOS les range, aucune ligne du surveillant — ce petit programme du projet qui arrête ce qui fait chauffer la machine trop longtemps, et qui de toute façon épargne les programmes de l'atelier.

De cette absence de trace, on a tiré une conclusion : si rien sur le Mac n'avait tué le programme, alors la cause était ailleurs. Le raisonnement a été écrit noir sur blanc dans le journal et dans les notes du portage.

Il était à l'envers. Il existe une façon de mourir qui ne laisse jamais de rapport : celle où le système, à court de mémoire, choisit le plus gros consommateur et le supprime sur place. Pas de message, parce qu'il n'y a plus de place pour en écrire un.

## Quatre minutes pour savoir

La vérification était d'une simplicité désarmante : relancer l'entraînement, s'arrêter au bout de quarante pas, et relever toutes les dix secondes la mémoire que le programme occupe.

| pas | mémoire occupée |
|---|---|
| 1 | 11 915 Mo |
| 6 | 12 927 Mo |
| 14 | 14 880 Mo |
| 24 | 16 064 Mo |
| 40 | 18 214 Mo |

Cent soixante et un mégaoctets par pas, qui ne redescendent jamais. À ce rythme, les 570 pas réclamaient plus de cent gigaoctets ; la machine en a soixante-quatre. Les trois morts n'avaient rien de mystérieux : le programme s'étranglait tout seul, et toujours vers la fin, parce que c'est là que le compte se dépasse.

## Une corbeille étiquetée « plus tard »

La cause tient à une habitude ancienne du logiciel Apple, et à un endroit où elle ne s'applique plus.

Les bibliothèques graphiques du Mac — Metal pour le GPU, MPS pour les produits de matrices — sont écrites en Objective-C, le langage d'avant Swift. Quand on y demande un objet, on ne reçoit pas un objet qu'on devra ranger soi-même : on reçoit un objet jeté dans une corbeille commune, avec une étiquette « à vider plus tard ». Dans une application à fenêtres, « plus tard » arrive à chaque passage de la boucle qui écoute la souris et le clavier : la corbeille est vidée des dizaines de fois par seconde, et personne n'a à y penser.

Mais l'entraîneur de l'atelier n'est pas une application à fenêtres. C'est un programme en ligne de commande, qui part d'un `main()` écrit en C++ et qui calcule jusqu'à ce qu'il ait fini. **Il n'ouvre aucune corbeille, et personne ne vient la vider.** Tout ce que Metal et MPS lui rendent s'y entasse jusqu'à la dernière ligne du programme.

Et il en rend beaucoup. Chaque produit de matrices confié au GPU fabrique au passage trois descripteurs, trois matrices et un objet de calcul ; il y en a des dizaines par pas. Chaque envoi de commandes au GPU fabrique un carnet de commandes et son crayon — et un carnet de commandes retient tout ce qu'on y a écrit, c'est-à-dire les données elles-mêmes.

L'image juste n'est pas celle d'une fuite au sens d'un robinet : rien ne s'échappe. C'est une corbeille de bureau qu'on remplit consciencieusement, en comptant sur un agent d'entretien qui n'a jamais été embauché.

## La piste naturelle, et pourquoi elle était fausse

Avant de trouver cela, une autre explication s'était présentée, bien plus séduisante. Le code garde, dans une liste, tous les carnets de commandes déjà envoyés au GPU — et cette liste n'est **jamais** vidée. Un coupable idéal, visible en trois lignes.

Il a fallu descendre d'un niveau pour voir qu'il était innocent : l'objet qui porte cette liste est détruit à chaque fois que le programme attend le GPU, c'est-à-dire plusieurs fois par pas, et la liste meurt avec lui. Le code avait l'air coupable et ne l'était pas.

C'est une mécanique à connaître quand on cherche une fuite : la première explication plausible est souvent celle qui se lit le plus vite, pas celle qui est vraie. La seule façon d'en sortir est de mesurer plutôt que de raisonner — ce qui, dans cette histoire, aurait aussi évité l'erreur du départ.

## Le correctif tient en sept endroits

Swift sait ouvrir une corbeille à la demande : `autoreleasepool { ... }` en ouvre une, et la vide en sortant du bloc. Le travail a consisté à en placer une dans les sept fonctions qui fabriquent un objet, et **seulement** dans celles-là : ouvrir le GPU, encoder un produit de matrices, envoyer les commandes, les attendre, allouer un tampon, envelopper de la mémoire, ouvrir un crayon.

Les fonctions voisines — celles qui ne font que poser une donnée sous le crayon déjà ouvert — n'en ont pas reçu. Elles ne fabriquent rien, et ce sont les plus appelées de tout le moteur : leur ajouter une corbeille aurait coûté sans rien rendre. La tentation du « tant qu'on y est » est précisément ce qui transforme un correctif en ralentissement.

Reste une question qu'il faut se poser à chaque fois qu'on vide une corbeille : et si l'on jetait quelque chose dont on a encore besoin ? La réponse tient à une règle que Swift applique sans qu'on le lui demande : un objet qu'on a rangé quelque part est tenu deux fois, par la corbeille et par la place où on l'a rangé. Vider la corbeille ne fait tomber que la première prise. Ce qui est rangé reste.

## Ce que cela change — et pas seulement pour l'atelier

Après correction, le même entraînement de quarante pas part de **8 790 Mo** et finit à **8 979**, stable dès le trentième pas. Le point de départ lui-même a baissé de trois gigaoctets : la fuite commençait dès le chargement des leçons.

Mais la découverte la plus désagréable était ailleurs. Ce fichier n'est pas celui de l'atelier : c'est celui par lequel **tout** le projet parle au GPU, moteur de chat compris. La même mesure, faite sur une lecture de 115 000 tokens :

| | avant | après |
|---|---|---|
| mémoire au début | 1 106 Mo | 1 035 Mo |
| mémoire à la fin | 1 733 Mo | revient à 1 035 Mo |

Environ cinq mégaoctets perdus par millier de tokens lus. Un service de chat laissé ouvert une journée, qui lit des documents et répond, grossissait donc sans fin, pour finir tué de la même façon que l'entraîneur — en silence. Personne ne l'avait mesuré, et c'est la question qu'il faut retenir : le défaut n'a été trouvé que parce qu'un programme avait la politesse de mourir trois fois au même endroit.

## Et la justesse ?

Une correction de mémoire ne doit toucher à aucun calcul. Ce n'est pas une évidence à affirmer, c'est une chose à vérifier, et c'était la vérification principale.

Les quarante premiers pas de l'entraînement, avant et après, donnent les mêmes perte, accord et norme des gradients — **chiffre pour chiffre**, comparés automatiquement ligne à ligne. La lecture d'un texte par le moteur sur le GPU rend la même perplexité, 25,4026, au centième près, les deux versions du programme mesurées en alternance dans la même séance.

Pour la vitesse : 1 614 tokens/s avant, 1 637 après, sur les mêmes quarante pas. La machine n'était pas dans le même état et cet écart n'est pas revendiqué. Ce qu'il dit suffit : une corbeille ouverte et vidée à chaque produit de matrices ne coûte rien de mesurable.

## Pour les curieux : les commandes

Le relevé qui a tout tranché, et qu'on aurait pu faire trois passages plus tôt :

```
ATELIER_PAS=40 nice -n 10 build/macos-gulliver/bin/atelier_eleve instruire \
  build/apprentis/granite-4.0-350m-Q8_0.gguf build/atelier/lecons-dist-mixtes.bin \
  /tmp/jetable.gguf 2 5e-5 16 1.0 &
# puis, toutes les dix secondes :
ps -o rss= -p <pid>
```

`ATELIER_PAS=N` arrête l'entraînement après N pas sans écrire de modèle : c'est le témoin de relevé déjà posé par le chantier de l'atelier, qui a servi ici à autre chose que ce pour quoi il avait été écrit.

La comparaison de justesse, lignes de pas seulement, sans les tokens par seconde qui varient d'un passage à l'autre :

```
grep "step " avant.log | sed 's/, [0-9]* tokens.*//' > a.txt
grep "step " apres.log | sed 's/, [0-9]* tokens.*//' > b.txt
diff a.txt b.txt    # aucune différence
```

Et la mesure du moteur, faite deux fois en alternance, avec le binaire d'avant reconstruit pour l'occasion puis remis :

```
build/macos-gulliver/tests/perplexity_runtime \
  build/apprentis/granite-4.0-350m-Q8_0.gguf build/atelier/corpus_blog.txt 512 400 q8 metal
```

Le détail du défaut, avec le relevé complet et le pourquoi du pool d'autorelease, est au changement 76 des notes du portage.

## Le chiffre qui manquait

L'entraînement complet a été relancé sur le programme corrigé, et il est allé au bout : 570 pas, puis l'écriture du modèle, puis la mesure finale. La mémoire a culminé à 10,3 gigaoctets, contre plus de cent réclamés par la version qui fuyait.

```
epoch 2 written to build/atelier/granite-4.0-350m-eleve5-pipeline.gguf
after: validation (239 lessons) loss 1.4014, agreement 66.20 %
```

La référence, calculée avant que l'atelier ne passe sur le GPU, disait **1,4014 et 66,22 %**. La perte est identique au dix-millième, l'accord s'écarte de deux centièmes de point. C'est la dernière ligne de la vérification commencée à l'épisode 86, et elle dit ce qu'on cherchait à savoir : treize évaluations, de la première à la dernière, s'accordent à un dix-millième de perte et trois centièmes de point près.

L'élève instruit par le GPU ne suit pas la même route que celui du processeur — on l'avait établi, pas après pas — mais il arrive au même endroit.

## La suite

Une remarque pour finir, qui n'est pas technique. Deux fois dans cette histoire, une absence de preuve a été lue comme une preuve d'absence : pas de rapport de plantage, donc pas de cause locale ; pas de différence sur dix pas, donc pas de différence. Les deux fois, la correction a tenu en quelques minutes de mesure. C'est un bon rappel du coût réel d'une conclusion tirée trop vite : non pas une erreur de calcul, mais trois entraînements de quarante minutes, et une phrase fausse publiée deux fois.
