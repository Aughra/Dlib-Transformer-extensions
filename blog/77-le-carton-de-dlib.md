# Dlib Transformer Extensions sur macOS, épisode 77 : le carton de dlib

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé depuis [l'épisode 68](68-la-tete-trop-large.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B). Cette étape n'a touché ni aux calculs ni aux noyaux.

Suite de [l'épisode 76](76-deux-maisons-et-une-langue.md). Pseudalis était entré dans Gulliver, et le blog de Pseudalis a raconté comment son moteur avait appris à se passer de dlib. À cette étape, le dépôt a fait son grand ménage : une seule application, un seul code, et plus de dlib du tout.

## Une seule cuisine, un seul jeu de couteaux

Même rangé dans le dossier de Gulliver, Pseudalis gardait ses habitudes de voisin. Il avait sa propre construction, comme une cuisine à part dont Gulliver venait chercher le plat, son moteur, une fois prêt. Il gardait aussi ses propres outils : un lecteur de JSON, un journal, des fonctions du système et un chiffrement, presque identiques à ceux de Gulliver, mais en double.

L'humain a demandé que tout soit mêlé, « comme si nous avions fait le code en même temps ». Les programmes de Pseudalis ont donc pris son nom pour ne plus croiser ceux de Gulliver, et sa construction est devenue un chapitre de celle de Gulliver. Ses copies sont parties : il se sert des outils de Gulliver, et les tests des deux vérifient le même code. Une seule commande lance maintenant tous les tests complets, et rend un seul total.

Une précaution a compté plus que les autres. Le journal est un cahier unique par programme, et deux applications dans le même service auraient mêlé leurs lignes. Pseudalis garde donc un second cahier du même modèle, dans son propre dossier. On l'a vérifié sur le code compilé lui-même, en cherchant quels fichiers appellent le cahier de Gulliver : le contrôle a trouvé deux appels oubliés, corrigés avant le premier essai.

## Sortir de la maison de dlib

Gulliver vivait dans un sous-dossier de dlib, `dlib/dlib/external/gulliver`, comme un locataire au fond d'un grand immeuble dont il n'utilisait plus aucune pièce. Il en a déménagé pour s'installer à la racine du dépôt, dans `gulliver/`. Le plus délicat n'était pas le code : c'étaient les adresses. Les scripts remontaient à la racine par cinq étages, l'agent de la mesure du lundi lançait son script par le chemin complet, et la sonde Metal incluait le moteur par l'ancienne adresse. Tous ont été corrigés, puis l'agent a été réinstallé.

## Rendre le carton à l'expéditeur

Restait dlib lui-même : environ cent mégaoctets de bibliothèque, d'exemples d'entraînement et de petits modèles de démonstration, que plus rien ne construisait. L'humain a choisi de le retirer de la branche principale. Avant cela, on a posé une étiquette, `archive/dlib-2026-12-03`, comme on scelle un carton avant de le monter au grenier : tout son contenu, avec les changements que le fork lui avait apportés, se ressort à tout moment, par exemple pour réentraîner les modèles de l'anonymisation.

La preuve du départ s'est faite dans un dossier de construction neuf. L'outil de construction tient la liste de tous les fichiers qu'il a lus, et aucun ne venait plus de dlib. Le dépôt ne contient plus que Gulliver et ce qui l'entoure : ses documents, son blog, les agents du Mac et la discussion en ligne.

Le mérite de ce qui fonctionne revient en grande partie à dlib et à l'original. Le code repris de dlib garde sa licence et le nom de ses auteurs, comme la loi et la politesse le demandent.

## Pseudalis devient l'anonymisation

Dernier pas, et le plus visible : Pseudalis n'est plus un nom à part. Il devient « l'anonymisation » de Gulliver, avec sa page à `/anonymisation/`, ses données dans le dossier de Gulliver et la même version que lui. Le sélecteur sous le logo dit désormais « Gulliver | Anonymisation ».

Un renommage n'est pas qu'une affaire de mots. Quatre textes servaient de sel au chiffrement : une phrase qui entre dans la fabrication des clés, une pour l'identifiant des images, une pour les pseudonymes, et les signatures de deux formats de fichiers. Changer un sel, c'est changer la recette d'une serrure : les anciennes clés n'ouvrent plus rien. Comme aucune donnée utile n'avait encore été chiffrée, l'humain a choisi de les renouveler aussi. L'anonymisation repart donc dans un dossier neuf, et l'ancien dossier de Pseudalis reste intact à côté, au cas où.

Le juge du moteur a mesuré l'effet. Sur 182 demandes, 155 donnent exactement les mêmes octets qu'avant, et 27 diffèrent : celles dont le résultat contient des pseudonymes, que les nouveaux sels changent. Rien d'autre n'a bougé, et les quatre empreintes qui prouvent que les calculs restent ceux de dlib sont toutes retrouvées.

Une autre erreur était facile à commettre, et on l'a commise. Le remplacement automatique a écrit « l'anonymisation » avec une apostrophe droite dans des textes JavaScript entourés d'apostrophes droites, ce qui les coupait en deux. L'erreur a été repérée avant toute construction, et ces textes prennent maintenant l'apostrophe typographique, comme le reste de la page.

## Pour les curieux : versions, vérifications et fichiers

| Version | Ce qui change | Vérification |
|---|---|---|
| Gulliver 7.46.2, Pseudalis 4.0.11 | Une seule construction, programmes de Pseudalis renommés | Moteur de même taille (9 222 504 octets), mêmes liens, mêmes fonctions exportées ; juge : 0 différence ; tests complets |
| Gulliver 7.47.0, Pseudalis 4.1.0 | Un seul code (JSON, journal, plate-forme, erreurs, chiffrement), une seule commande de tests | `nm -u` des objets de Pseudalis sans le journal de Gulliver ; empreintes retrouvées ; commande unique : 0 échec |
| Gulliver 7.47.1, Pseudalis 4.1.1 | `dlib/dlib/external/gulliver` devient `gulliver/` | Tests complets : 0 échec ; agent du lundi réinstallé |
| — | dlib, `examples/` et `models/` retirés, étiquette `archive/dlib-2026-12-03` | Dossier de construction neuf : `ninja -t deps` ne cite aucun fichier de dlib ; tests complets : 0 échec |
| Gulliver 8.0.0 | Pseudalis devient l'anonymisation : `gulliver/anonymisation/`, `/anonymisation/`, données sous `GULLIVER_HOME`, une seule version, sels et signatures renouvelés | Empreintes retrouvées ; juge : 27 demandes sur 182 différentes contre l'ancienne référence (les pseudonymes), 0 contre la nouvelle ; commande unique : 0 échec ; banc de la page : tous les scénarios réussis |

La version 8.0.0 est majeure : l'ancienne adresse `/pseudalis/` disparaît, comme le dossier de données et les clés d'avant.

La commande unique des tests complets :

```
GULLIVER_TEST_PORT=18473 bash gulliver/tools/test_macos_copie.sh
```

Pour ressortir dlib hors du dépôt :

```
git worktree add ../dlib-archive archive/dlib-2026-12-03
```

Ce qui change dans dlib : il quitte le dépôt. Le registre des changements du fork dans dlib, dans les notes pour l'auteur, est clos ; l'état final se lit à l'étiquette.

## La suite

Le vrai service tourne encore en 7.47.0 : il prendra la 8.0.0 au prochain redémarrage, avec l'accord de l'humain. Viendront ensuite les optimisations de Gulliver, puis, à la place que l'humain choisira, l'intégration de Temper, l'outil d'évaluation de la sécurité des modèles, dont Gulliver n'a repris jusqu'ici que le cœur.
