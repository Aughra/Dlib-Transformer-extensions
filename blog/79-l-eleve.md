# Dlib Transformer Extensions sur macOS, épisode 79 : l'élève

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé pour les modèles de référence depuis [l'épisode 68](68-la-tete-trop-large.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B). Nouveau à cette étape : avec son apprenti instruit sur place, Granite 4.2 8B écrit **74,3 à 75,4 tokens/s** au lieu de 55,2 à 55,6.

Suite de [l'épisode 78](78-l-apprenti.md). Le commis était embauché, et il travaillait bien chez deux patrons sur trois. Chez le troisième, Granite 4.2 8B — le modèle que la mesure du lundi conseille « pour tout faire » —, il ne gagnait que 12 %. C'est là que l'atelier entre en scène, pour la première fois avec un but concret : non pas affiner un modèle pour le plaisir de l'affiner, mais fabriquer la pièce qui manque.

## Un commis qui n'a pas appris chez ce chef

Le seul petit modèle au vocabulaire compatible avec Granite 4.2 8B est Granite 4.0 350M, publié par IBM. Compatible, mais pas de la même promotion : il vient d'une génération antérieure, entraîné sur d'autres données, et il ne devine le mot que le grand modèle aurait écrit qu'une fois sur deux. Les duos qui marchaient bien, eux, tombent juste deux fois sur trois.

La différence paraît mince ; elle ne l'est pas. L'apprenti propose plusieurs mots d'affilée, et le grand s'arrête au premier faux. Si chaque mot a une chance sur deux d'être bon, deux mots d'affilée tiennent une fois sur quatre, trois une fois sur huit. On gagne donc le droit de proposer moins, et chaque brouillon rapporte moins. C'est un commis qui connaît le métier mais pas la maison : il faut lui dicter chaque geste.

Plutôt que de chercher un autre commis — il n'y en a pas —, on lui a fait apprendre la maison.

## Le maître dicte, l'élève recopie

Le procédé s'appelle la distillation, et il est plus simple qu'il n'y paraît. On fait écrire au grand modèle un grand nombre de réponses, et on demande au petit de les réciter, mot après mot, jusqu'à ce qu'il les devine. C'est le cahier du bon élève qu'on prête au voisin : le voisin ne devient pas le bon élève, mais il apprend sa façon de tourner les phrases.

Deux programmes ont été écrits pour cela dans Gulliver, tous les deux en C++, et tous les deux à côté du moteur, qu'ils ne touchent pas.

Le premier, le **maître**, fabrique les leçons. Il part d'une liste de 202 thèmes écrits à la main — la cuisine de tous les jours, le jardinage sur un balcon, les sauvegardes de données, l'hameçonnage et les arnaques en ligne, deux douzaines en anglais — et demande au 8B d'en écrire vingt questions par thème, ce qui en a donné 3 830 ; puis il lui fait répondre à chacune, en traitant huit questions à la fois sur le GPU. Un million trois cent mille mots dictés en une heure et demie. Aucune conversation de l'humain n'entre là-dedans : les leçons sortent entièrement du modèle.

Le second, l'**élève**, apprend. Il contient une petite machine à entraîner, écrite à la main : la passe avant du modèle, sa passe arrière — les dérivées, qui disent dans quel sens corriger chaque poids —, les produits de matrices confiés à Accelerate, et l'optimiseur AdamW. L'erreur n'est comptée que sur les mots de la réponse, pas sur ceux de la question : on n'apprend pas au commis à poser les questions du client.

## Comment on vérifie une machine à dériver

Une passe arrière écrite à la main se trompe silencieusement : elle produit des nombres plausibles, l'entraînement a l'air de tourner, et le modèle n'apprend rien. Il fallait donc un juge indépendant.

Il y en a un, très vieux et très sûr : la définition même de la dérivée. On prend un modèle minuscule, on bouge un poids d'un cheveu, on regarde de combien l'erreur a changé, et on compare au chiffre qu'annonce la passe arrière. Sur 4 512 poids, l'écart relatif n'a jamais dépassé 7 pour dix millions. C'est la pesée de la balance de cuisine avec un poids étalon : on ne pèse pas la farine, on vérifie la balance.

Deux autres contrôles ont suivi, moins élégants mais nécessaires : les scores du modèle calculés par l'élève, comparés à ceux du moteur de Gulliver sur les mêmes poids (même mot gagnant aux quinze positions regardées) ; et le fichier GGUF réécrit par l'élève, relu par le moteur, qui en tire le même mot aux mêmes places. Fabriquer un modèle ne sert à rien si le service ne sait pas le lire.

## Le chef marmonne en anglais

Le premier élève a appris ses 3 830 leçons en deux tours de cahier. Son accord avec le maître est monté de 56 à 66 %, exactement comme espéré. Et dans le moteur, le gain a sauté de 12 à 37 % : Granite 4.2 8B écrivait 55 mots par seconde seul, 62 avec le commis d'usine, 75 avec le commis formé maison.

Puis on a regardé le second mode du modèle, celui où il réfléchit à voix haute avant de répondre, et la belle courbe s'est aplatie : 3 % de mieux seulement. L'explication tient en une phrase du modèle. Quand Granite 4.2 raisonne, il commence invariablement par « Okay, let's see… », en anglais, avant de rédiger sa réponse en français. Les leçons du premier élève ne contenaient que des réponses directes : il n'avait jamais entendu son maître marmonner.

C'est aussi là qu'on a trouvé une erreur de mesure, qu'il faut dire franchement : le petit outil qui fait discuter le moteur en ligne de commande laisse le raisonnement ouvert par défaut, alors que la page de Gulliver ouvre les conversations sans raisonnement. Les chiffres de l'étape précédente, le fameux « +12 % », avaient été pris dans le mauvais mode. Ils n'étaient pas faux, ils ne décrivaient pas l'usage réel.

Le remède était évident : refaire dicter au maître 958 réponses de plus, celles-là en réfléchissant à voix haute, et instruire un second élève sur le mélange des deux cahiers. Ce second élève perd 1 % en réponse directe et gagne 9 % en mode réflexion. C'est lui qu'on garde.

| Granite 4.2 8B, 40 questions de l'épreuve | Sans raisonnement | Avec raisonnement |
|---|---|---|
| Seul | 55,2 à 55,6 tokens/s | 53,5 |
| Avec le 350M d'IBM | 62,4 à 62,8 | 58,4 |
| Avec l'élève 1 (réponses directes) | 75,6 à 75,7 | 61,4 à 61,5 |
| **Avec l'élève 2 (les deux cahiers)** | **74,3 à 75,4** | **67,1** |

Soit, par rapport au modèle seul, un tiers de vitesse en plus dans l'usage courant, et un quart quand il réfléchit. Les réponses, elles, restent celles du 8B : chaque mot proposé par l'élève est vérifié par le maître, qui refait le premier qui ne lui convient pas.

## Ce qui reste honnête de dire

Deux réserves, pour que le tableau soit complet.

La première est connue depuis l'épisode précédent : en réponse déterministe, une question sur quarante sort différemment, parce qu'une passe de plusieurs mots n'additionne pas dans le même ordre qu'une passe d'un mot, et qu'une égalité à 0,005 près finit par basculer. Le nombre total de mots écrits sur les quarante questions le montre : 6 651 sans apprenti, 6 652 avec le premier élève, 6 720 avec le second. L'élève ne change pas les réponses ; il change, très rarement, quelle réponse gagne un départage serré.

La seconde est pratique : le modèle instruit n'est livré avec rien. Il vit dans un fichier de 378 Mo sur le Mac qui l'a fabriqué, et il s'installe comme n'importe quel modèle venu d'ailleurs — déposé dans le dossier d'import, ajouté puis validé à la main dans l'onglet « Modèles », cette validation étant la signature que seule la machine de son propriétaire peut donner. Il faut aussi retirer le 350M d'origine : les deux fichiers font exactement la même taille, et le service, qui trie les apprentis du plus gros au plus petit, choisirait l'un ou l'autre au hasard du tri.

## Pour les curieux : les commandes et les chiffres

Les deux programmes sont dans le même dossier que le reste de Gulliver, `build/macos-gulliver/bin/` :

```
atelier_maitre questions grand.gguf themes.txt questions.txt [par_theme=10]
atelier_maitre reponses  grand.gguf questions.txt lecons.bin [tokens=400] [debut=0] [nombre=0]
atelier_maitre reponses-raisonnees ...   (les mêmes, raisonnement du modèle ouvert)

atelier_eleve verifier                                  (gradients contre différences finies)
atelier_eleve comparer  apprenti.gguf lecons.bin        (ses scores contre ceux du moteur)
atelier_eleve mesurer   apprenti.gguf lecons.bin        (accord avec le maître)
atelier_eleve instruire apprenti.gguf lecons.bin sortie.gguf [epoques=2] [pas=5e-5] [lot=16]
```

- Les leçons : 3 830 réponses sans raisonnement (1 305 956 tokens écrits en 5 306 s, soit 246 tokens/s, huit séquences par passe sur le GPU), plus 958 réponses avec raisonnement.
- L'entraînement du second élève : 2 époques, 570 pas, lots de 16, pas d'apprentissage 5·10⁻⁵, environ 1 h 45 sur le processeur (les produits de matrices par Accelerate ; le GPU n'a servi qu'au maître, pour dicter les leçons), 580 à 610 mots par seconde. Perte de contrôle 2,2987 → 1,4894, accord 55,99 → 65,73 % sur 239 leçons mises de côté.
- Mesuré sur les mêmes leçons (`atelier_eleve mesurer`) : réponses directes, 350M d'origine 55,3 %, élève 1 65,9 %, élève 2 66,2 % ; réponses avec raisonnement, 49,7 %, 54,5 % et 85,1 % — ce dernier chiffre est gonflé, ces leçons de contrôle ayant pu servir à l'entraînement de l'élève 2.
- Hors du moteur (`tests/apprenti_runtime grand.gguf apprenti.gguf questions.txt 3 200 40`), sans la recherche dans la conversation : le 8B seul écrit 48,7 à 49,5 tokens/s ; avec le 350M d'origine ×1,20 à ×1,23 (39,6 % des mots proposés gardés, 2,18 mots par passe) ; avec l'élève ×1,54 à ×1,55 (58,3 %, 2,73 mots par passe).
- Toutes les mesures du moteur sont alternées, deux tours, `engine_chat --temperature 0 --max 200`, charge de la machine entre 1 et 4, et aucune des 40 questions de mesure ne figure dans les 3 830 questions des leçons.
- Version : Gulliver **8.5.0**.

## La suite

L'atelier a fait sa première pièce utile, et il n'a pour l'instant qu'un seul outil : l'affinage complet d'un petit modèle sur les mots d'un grand. Les étapes suivantes de la feuille de route lui en ajoutent d'autres — apprendre sur les distributions complètes du maître et non sur son seul mot préféré, alléger un modèle en lui retirant des blocs, garder plusieurs adaptateurs sur une même base. Et une question reste ouverte, posée par les chiffres de cette étape : si un commis de 350 millions de poids fait gagner un tiers, que donnerait un commis fabriqué pour ce chef-là, et non emprunté à la génération précédente ?
