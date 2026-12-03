# Pseudalis sur macOS, épisode 8 : le déménagement fini

> **Repère de débit** : inchangé depuis l'épisode 7 : protection d'un texte de 30 029 octets en **0,45 s** (66 Ko/s) sur le Mac mini M5 Pro. Cette étape n'a touché ni au moteur ni à ses calculs.

Suite de [l'épisode 7](07-le-moteur-sans-dlib.md) : le moteur sans dlib. Le moteur avait quitté dlib, mais il restait des cartons dans l'ancienne maison. Cette étape les a vidés, puis a rendu les clés.

## Une porte qui ne menait plus nulle part

Avant de vivre chez Gulliver, Pseudalis avait son propre service, à son adresse. Pour pseudonymiser un texte avant de l'envoyer à un modèle extérieur, Gulliver allait frapper à cette porte : il cherchait le dossier de Pseudalis sur le Mac, y lisait son numéro de port et son certificat, et lui écrivait par une connexion chiffrée.

Le service séparé avait été retiré, et Gulliver passait depuis par un appel direct, d'une pièce à l'autre. Mais le vieux chemin était toujours là, prêt à servir si l'appel direct manquait. Un chemin qui lit un dossier du disque pour savoir où envoyer des textes personnels, c'est une porte de service qu'on ne surveille plus : mieux vaut la murer. On l'a fait, avec trois cents lignes. Désormais, si Pseudalis n'est pas ouvert dans le service, aucune question ne part par le relais pseudonymisé, et la fiche du relais le dit.

## Garder le scellé sans garder l'huissier

Quatre tests comparaient encore Pseudalis à dlib, résultat par résultat : les petits outils du moteur, ses deux modèles appris, le chiffrement du service et les outils de texte. Pour les faire tourner, il fallait compiler dlib à côté, ce qui revenait à garder un pied dans l'ancienne maison.

On a donc demandé à dlib une dernière déposition. Chaque test a été compilé une fois contre dlib, hors du dépôt, et ses millions de résultats résumés en une empreinte, un code de 64 caractères qui change si un seul octet change, comme un scellé sur un carton. Cette empreinte est inscrite dans le test. Le code de Pseudalis, lancé sur les mêmes entrées, retrouve exactement les quatre empreintes de dlib. dlib n'a plus besoin d'être là.

Un détail a demandé du soin : l'un des tests fabriquait ses entrées avec l'encodeur base64 de dlib. On l'a réécrit dans le test, et on a vérifié, entrée par entrée, qu'il écrivait les mêmes caractères que l'original avant de lui faire confiance.

## Les derniers cartons

Restaient trois objets empruntés. Les poids des deux modèles appris dormaient dans un exemple de dlib : ils ont été copiés à l'identique chez Pseudalis, et l'exemple garde son rôle, celui qui entraîne les modèles et écrit leurs poids. Le SQLite des tests venait de la copie que dlib embarque : c'est maintenant celui de macOS, que Gulliver utilisait déjà pour le service de Pseudalis. Et la bibliothèque HTTP de dlib ne servait plus à aucun test.

Pour vérifier qu'il ne restait rien, on a construit Pseudalis dans un dossier neuf, puis demandé à l'outil de construction la liste de tous les fichiers qu'il avait lus : aucun ne venait de dlib.

## Rendre les clés

Le code de Pseudalis a enfin changé d'adresse : il vit maintenant dans le dossier de Gulliver, sous `pseudalis/`, et le dossier de dlib ne contient plus rien de lui.

## Une seule cuisine

Restait une habitude de l'ancienne vie : deux constructions. Construire, c'est passer des recettes aux plats ; Pseudalis avait sa cuisine, Gulliver la sienne, et Gulliver venait chercher chez la voisine le plat qu'elle avait préparé, son moteur. On avait d'abord gardé les deux cuisines, parce que chacune avait une recette du même nom, `test_host` par exemple, et qu'un seul livre de recettes n'accepte pas deux pages au même titre. On avait jugé le renommage trop coûteux pour le gain.

L'humain a tranché autrement : tout mélanger, comme si les deux avaient été écrits ensemble. Les recettes de Pseudalis portent donc maintenant son nom (`test_pseudalis_host`, `pseudalis_essai`…), et sa construction est devenue un chapitre de celle de Gulliver. Une commande bâtit tout, et le moteur de Pseudalis sort directement là où Gulliver le charge, sans aller-retour. Un détail a demandé une précaution : Gulliver lie à tous ses programmes les outils du GPU, dont Pseudalis n'a que faire ; son chapitre les écarte, et son moteur sort au même octet de taille qu'avant, avec les mêmes liens.

## Un seul jeu d'outils

Une cuisine commune ne suffisait pas : chaque cuisinier gardait encore son propre jeu de couteaux. Le JSON, le journal, les fonctions du système, les messages d'erreur et le chiffrement existaient en deux exemplaires presque identiques, l'un étiqueté `pseudalis`, l'autre `gulliver`. Pseudalis est donc rangé dans la maison de Gulliver (`gulliver::pseudalis`), et ses copies sont parties : il se sert des outils de Gulliver, et les tests des deux vérifient le même code.

Deux choses restent à lui, parce qu'il partage le service sans partager les fichiers : son cahier de bord, un second exemplaire du même modèle de journal, qui s'écrit dans son dossier, et l'adresse de ce dossier. La précaution compte : un seul journal pour deux aurait mêlé les lignes de Pseudalis à celles de Gulliver. On l'a vérifié sur le code compilé lui-même, où aucun fichier de Pseudalis n'appelle le cahier de Gulliver. Le contrôle a d'ailleurs servi : il a trouvé deux appels oubliés, corrigés avant le premier essai.

Les tests suivent le même chemin : une commande lance ceux de Gulliver, puis ceux de Pseudalis, sur les mêmes programmes, et rend un seul total.

## Pour les curieux : étapes, empreintes et fichiers

| Version | Étape | Vérification |
|---|---|---|
| Gulliver 7.46.0 | 3.1 : chemin HTTPS vers le service séparé retiré | Test du service, test complet de Gulliver : 0 échec |
| Pseudalis 4.0.8 | 3.2 : tests de comparaison par empreinte | Quatre empreintes de dlib retrouvées ; test complet 42 sur 42 |
| Pseudalis 4.0.9 | 3.3 : construction sans dlib | Aucun fichier de dlib dans les dépendances de Ninja ; juge : 0 différence sur 182 demandes |
| Pseudalis 4.0.10, Gulliver 7.46.1 | 3.4 : code rangé dans `gulliver/pseudalis/` | Tests complets de Pseudalis et de Gulliver |
| Pseudalis 4.0.11, Gulliver 7.46.2 | 3.5 : une seule construction, programmes renommés | Moteur de même taille (9 222 504 octets), mêmes liens, mêmes fonctions exportées ; juge ; tests complets |
| Pseudalis 4.1.0, Gulliver 7.47.0 | 3.6 : un seul code (`gulliver::pseudalis`), une seule commande de tests | `nm -u` des objets de Pseudalis sans le journal ni le dossier de Gulliver ; empreintes ; juge : 0 différence ; commande unique des tests |

Les empreintes, relevées sur dlib et retrouvées par Pseudalis :

| Test | Résultats | Début de l'empreinte |
|---|---|---|
| `test_pseudalis_outils` (ex-`test_outils_moteur`) | 64 400 | `c204ea32` |
| `test_pseudalis_modeles` (ex-`test_modeles_moteur`) | 12 000 textes | `7cd00376` |
| `test_pseudalis_crypto` | 12 000 | `8eae6c1b` |
| `test_pseudalis_unicode` | 9 954 810 | `12faa392` |

Le test des modèles tourne en 47 s avec le code de Pseudalis, contre 112 s pour sa version compilée contre dlib.

La vérification de la construction :

```
ninja -t deps | grep /dlib/ | grep -v external/gulliver/pseudalis
```

ne rend aucune ligne. Aucun fichier de dlib n'a changé à cette étape.

## La suite

La fusion est faite : une seule application, un moteur à elle, et dlib rendu à son rôle de bibliothèque d'apprentissage, pour l'atelier d'entraînement à venir. Viennent maintenant les optimisations de Gulliver.
