# Dlib Transformer Extensions sur macOS, épisode 88 : le nom qu'on avait décroché

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé depuis [l'épisode 84](84-les-seize-lecons-qui-sattendaient.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B) ; l'atelier instruit l'apprenti à **1 545 tokens/s**. Cet épisode ne touche aucun calcul. Il rend un nom à un module qui l'avait perdu, et dit pourquoi il l'avait perdu.

Suite de l'épisode 87 : la fuite de mémoire corrigée, l'atelier d'entraînement est allé au bout de ses 570 pas. Cet épisode-ci ne parle ni de vitesse ni de mémoire. Il parle d'un nom, de la façon dont on le perd, et de ce qu'il faut faire pour le rendre.

Le projet a deux parties. Le service de discussion, qui s'appelle Gulliver dans ce fork. Et un module qui protège les données personnelles des documents : il remplace les noms, les adresses, les numéros par des pseudonymes, garde les originaux dans un coffre chiffré, et sait les rendre. Chez l'auteur de l'original, ce module s'appelle **Pseudalis**. Depuis le 3 décembre, dans ce fork, il s'appelait « l'anonymisation ». Il s'appelle de nouveau Pseudalis.

## Ce qui avait été demandé, et ce qui a été fait

La demande du 3 décembre tenait en une ligne : renommer **les variables** nommées pseudalis, temper et dlib **en gulliver**. Du ménage dans les noms internes du code, pour qu'un seul nom de projet y circule.

Ce qui a été fait est allé beaucoup plus loin. Le module a été rebaptisé, et le nouveau nom s'est répandu partout : le dossier du code, l'espace de noms, l'adresse de sa page, les en-têtes de ses réponses, le nom affiché dans son titre, et jusqu'aux grains de sel qui servent à calculer les pseudonymes. Rien de tout cela n'avait été demandé. Le mot « anonymisation » était un choix de l'agent, pas une consigne.

C'est une erreur simple à décrire : on a lu « renomme les variables » comme « renomme le produit ». Elle est plus facile à commettre qu'il n'y paraît, parce qu'un renommage de variables et un renommage de produit se font avec exactement les mêmes gestes. Le premier est du rangement ; le second change ce que les gens voient, ce que les programmes extérieurs lisent, et ce qui est écrit sur le disque.

## Un mot pour deux choses

Le retour en arrière a buté tout de suite sur une difficulté qu'on n'attendait pas là. « Anonymisation » était à la fois le nom à retirer **et** le nom commun de ce que le module fait. C'est comme une entreprise de déménagement qui se serait appelée « Déménagement » : on ne peut pas chercher et remplacer son nom sans massacrer les phrases où le mot veut dire l'activité.

Un remplacement global aurait écrit « Pseudalis de documents » et « le texte pseudalisé ». Il a donc fallu trier, occurrence par occurrence, selon une règle écrite d'avance : un identifiant, un chemin, une route, un en-tête, un nom affiché prennent « pseudalis » ; un nom commun, un verbe, un participe, une mention historique restent comme ils sont. Environ mille deux cents occurrences dans cent quarante-quatre fichiers, relues à cette aune. Dans les commentaires du code, aucune des soixante-huit tournures « de l'anonymisation » n'était un nom commun : un moteur, une route, une clé de séance désignent toujours le programme. Dans les documents, en revanche, le mot veut souvent dire l'action, et il a fallu protéger les tournures « anonymisation de documents », « des documents », « d'un texte », puis relire une à une les phrases que ce filtre écartait.

Le travail a été découpé en sept étapes, une par commit : les identifiants, les fichiers et les dossiers, les routes et les en-têtes, les sels et les signatures, le dossier de données, les documents et les commentaires, puis la version et ce texte. Un renommage d'un seul coup est irrattrapable quand il se trompe ; sept étapes qui compilent et se testent chacune ne le sont pas.

## L'étiquette et la fente

La quatrième étape a sorti du bois une famille de défauts qui ne font jamais de bruit. Le code reconnaissait ses propres marques en comparant un nombre fixe de caractères :

```cpp
if (nom.compare(0, 15, ".anonymisation-") == 0)
```

Quinze, c'est la longueur de `.anonymisation-`. Remplacez le texte par `.pseudalis-` sans toucher au quinze, et le code compare onze caractères utiles à une fenêtre de quinze : il ne reconnaît plus rien. Le compilateur ne dit pas un mot, aucun test ne tombe, et le programme devient simplement aveugle à ce qu'il écrit lui-même.

L'image est celle de l'étiquette qu'on change sur une boîte aux lettres en oubliant que la fente a été taillée à la mesure de l'ancien nom. Quatre endroits étaient dans ce cas. Ils ne comptent plus : ils demandent maintenant « est-ce que ce nom commence par… », une question qui n'a pas de longueur à retenir.

## Les deux moitiés d'un contrat

Deux autres pièges ont la même forme : un accord entre deux endroits du programme, dont renommer une moitié suffit à le rompre.

Le premier est bénin. L'adresse à laquelle une page est servie est décidée d'un côté ; le dossier qui contient les fichiers de cette page est nommé de l'autre. Renommez l'adresse, pas le dossier, et la page n'existe plus. Le test complet l'a vu tout de suite.

Le second ne l'est pas. Le service est joignable depuis Internet par une passerelle, et cette passerelle tient une liste : ce qui est réservé au Mac et au réseau de la maison d'un côté, ce qui peut sortir de l'autre. Une adresse absente de cette liste n'est pas refusée — elle est prise pour un fichier de page ordinaire, **et servie au monde entier**. Le portier qui ne trouve pas un nom sur sa liste de visiteurs ne le renvoie pas : il le laisse entrer. Renommer les routes du module sans mettre la liste à jour aurait ouvert ses pages d'administration sur Internet. Ce n'est pas une régression cosmétique, et c'est pour ce genre de chose que chaque route doit être classée dans un test, ce qu'elle est : sept contrôles, qui vérifient aussi qu'une adresse qui ressemble à `/pseudalis` sans en être une reste dehors.

## Vingt-sept marques, dont on n'avait vu que six

Le relevé des valeurs à changer à l'étape 4 — les grains de sel, les signatures de fichiers, les marques laissées dans les documents — en annonçait six. Il y en avait vingt-sept.

Les vingt et une autres ont été retrouvées par une ligne des notes de version du projet, celle de la version 8.1.0, qui décrivait une fonction oubliée : le module laisse une marque discrète dans les propriétés des documents Office et dans le catalogue des PDF qu'il produit, pour reconnaître plus tard ce qu'il a déjà protégé et ne pas décaler deux fois les dates d'un classeur. Sans ce relevé complet, un document protégé pendant la semaine du 3 décembre aurait été traité comme neuf, et ses dates décalées une seconde fois.

Les notes de version avaient servi de mémoire. C'est leur premier métier, et on ne le découvre jamais avant d'en avoir besoin.

## La clé qu'on croyait sans enjeu

Le plan du chantier écrivait, noir sur blanc, qu'il n'y avait rien à ménager : les dix tables de la base étaient vides, le coffre était vide, donc les sels pouvaient reprendre n'importe quelle forme. Les tables étaient bien vides. Mais le dossier contenait aussi une **clé maîtresse**, écrite au premier démarrage, avec une petite marque gravée en tête du fichier pour dire de quelle version elle vient. Le module n'acceptait qu'une seule marque. Après le retour du nom, il aurait refusé la clé qu'il avait lui-même écrite la semaine d'avant, et répondu qu'elle ne pouvait pas être lue.

Correction : il lit maintenant les deux marques, et réécrit une fois la clé sous la nouvelle, sans toucher à un seul de ses octets. Le coffre des originaux fait de même avec ses deux signatures. Lire les deux, n'écrire que l'une : c'est la règle de tous les changements de format de ce chantier.

## Les deux feuillets qui dorment à côté du cahier

La cinquième étape déplaçait le dossier de données. Le programme le renomme de lui-même au démarrage, à trois conditions, et laisse tout en place plutôt que de créer un dossier neuf si le renommage échoue.

Écrit comme ça, c'était faux. La base de données du module est un cahier, mais SQLite travaille avec deux feuillets volants posés à côté : l'un pour ce qui n'est pas encore recopié dans le cahier, l'autre pour se coordonner entre programmes. Renommer le cahier seul laisse les deux feuillets à leur ancien nom. Le service ouvre alors un cahier neuf — et les dernières écritures, celles qui n'étaient encore que sur le feuillet, sont perdues avec lui.

Le défaut n'est pas sorti d'une relecture du code. Il est sorti de l'essai sur une **copie du vrai dossier**, celle où la base avait réellement servi. Les trois fichiers se renomment maintenant ensemble, et une étape du test complet vérifie la chose de bout en bout : un service démarre, crée sa base, on leur remet à tous les anciens noms, on le relance, et on compare l'empreinte de la base avant et après.

## Ce qui parlait de la maison d'en face

En reprenant les documents, on a trouvé plusieurs endroits où le renommage du 3 décembre avait réécrit non pas le fork, mais **l'original**. Le mode d'emploi du module décrit le programme Windows de son auteur : ses chemins, les noms de ses programmes d'installation, son dossier de données, le nom de son produit. Chez lui, rien de tout cela n'a jamais changé de nom. Un coup d'œil à la branche qui suit l'original a tranché en une commande : là-bas, tout s'appelle Pseudalis. Cinquante-quatre mentions rétablies dans ce seul fichier — quarante et une à l'étape des documents, les treize dernières, celles du nom du produit lui-même, à l'étape de la version —, et un commentaire de construction qui annonçait des cibles au nom qu'elles n'ont plus.

La leçon est courante et vaut d'être dite : un renommage mécanique ne distingue pas ce qui décrit votre maison de ce qui décrit celle d'en face.

## Une faute du même genre, de ce côté-ci

Elle est arrivée à l'étape 6. Le remplacement des chemins devait épargner le dossier des journaux, où l'historique ne se récrit pas. L'exclusion était écrite ainsi :

```
grep -rl "docs/anonymisation" . | grep -v '^./logs/'
```

Sur cette machine, `grep -rl` ne préfixe pas ses résultats par `./`. L'exclusion n'excluait donc rien, et une entrée du journal du 3 décembre s'est retrouvée à expliquer qu'elle avait renommé « `docs/pseudalis/` » en « `docs/pseudalis/` ». Les trois fichiers ont été remis dans l'état du dernier commit, et le travail refait avec le bon filtre.

C'est exactement le défaut décrit deux sections plus haut : une moitié d'un accord, écrite à la main, qu'aucun test ne garde. L'avoir nommé dans le plan n'a pas empêché de le commettre.

## Ce que l'utilisateur perd

Les notes de version le disent, et il faut le dire ici aussi. Un pseudonyme calculé entre le 3 et le 8 décembre n'est plus retrouvable : les grains de sel ont repris leur forme d'avant, donc la même donnée ne donne plus le même pseudonyme. Ici, cela ne coûte rien — la base et le coffre étaient vides, c'est vérifié. Dans un cas réel, cela aurait coûté le travail de la semaine.

Et le retour en arrière, si on le voulait, se ferait par le dossier et non par le programme : une version d'avant le 8 décembre, relancée sur un dossier déjà migré, n'y trouverait plus ce qu'elle cherche. Un renommage traverse l'écran et finit sur le disque ; c'est ce qui le distingue d'un changement de couleur.

## Pour les curieux : les sept étapes et leur prix

| Étape | Ce qu'elle a changé | Ce qu'elle a trouvé |
|---|---|---|
| 1 | Identifiants du code (espace de noms, macros, classes, variables) | Une variable d'environnement de test oubliée |
| 2 | Fichiers, dossiers, cibles de construction, bibliothèque | — |
| 3 | Routes, en-têtes, page, descriptions d'interface | Le dossier de la page non renommé ; le choix de thème lu sous un nom et écrit sous l'autre ; un certificat annoncé qui n'existe pas |
| 4 | Sels, signatures, marques des documents | 27 valeurs au lieu des 6 relevées ; quatre longueurs écrites en dur ; la clé maîtresse illisible |
| 5 | Dossier de données, migration au démarrage | Les deux fichiers de SQLite laissés derrière ; un préfixe de journal et deux messages d'erreur oubliés |
| 6 | Documents et commentaires français (140 occurrences, 66 fichiers) | Trois erreurs du 3 décembre sur des textes décrivant l'original ; un filtre `grep` qui n'excluait rien |
| 7 | Version 9.0.0, notes de version, ce texte | Treize mentions du nom du produit dans le mode d'emploi du module, et deux dans un script de test |

La vérification, à chaque étape : la construction complète, le test qui apparie chaque route à sa description, les sept contrôles de la passerelle, les six programmes de test du module, le test complet du service, et le banc de la page dans un navigateur sans fenêtre. Au bout : **0 échec, 137 contrôles passés, 2 écartés, 41 étapes pour le module**, et 163 contrôles pour la page.

Le relevé de la migration, sur une copie du vrai dossier, donne cette ligne au démarrage :

```
pseudalis: the data folder of 8.0.0 renamed to .../gulliver-home/pseudalis
```

Et la commande qui a tranché pour le mode d'emploi du module :

```
git show original:dlib/dlib/external/pseudalis/README.md | head -3
```

## La suite

Le module a repris son nom, et le numéro de version passe à 9.0.0 — un chiffre majeur, parce que cinq choses que voit le monde extérieur ont changé : les adresses, les en-têtes, un champ d'état, le dossier sur le disque et les sels.

Reste une remarque, qui n'est pas technique. Deux épisodes de suite ont raconté une conclusion tirée trop vite : l'absence de rapport de plantage lue comme une absence de cause locale, puis « les tables sont vides, donc il n'y a rien à ménager ». Les deux fois, ce qui manquait n'était pas un raisonnement plus fin, mais une vérification de trois minutes. Et la plus utile de ce chantier n'a pas été une relecture du code : elle a été d'essayer la migration sur une copie du dossier réel.
