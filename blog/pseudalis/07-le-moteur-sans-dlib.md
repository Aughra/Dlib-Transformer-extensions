# Pseudalis sur macOS, épisode 7 : le moteur sans dlib

> **Repère de débit** : Mac mini M5 Pro, mesuré en alternance à cette étape : protection d'un texte de 30 029 octets en **0,45 s**, soit **66 Ko/s**, contre 0,97 s (31 Ko/s) pour le moteur d'avant, sur la même machine. (Les chiffres des épisodes précédents venaient du MacBook Air M2.)

Suite de [l'épisode 6](06-chez-gulliver.md) : chez Gulliver. Pseudalis avait quitté sa maison, mais il portait encore dlib à l'intérieur de son moteur. À cette étape, le moteur a appris à se passer de lui, sans changer un seul octet de ce qu'il rend.

## Un déménagement sous contrôle d'huissier

Le moteur de Pseudalis, celui qui repère et remplace les données personnelles, empruntait à dlib environ 31 000 lignes : la détection, les lexiques, les dates, le pseudonymiseur, la lecture et la réécriture des documents Word et PDF, le ZIP, le chiffrement, et deux modèles appris. Les réécrire, c'était courir le risque de les changer, et un changement silencieux se paie cher : un pseudonyme qui n'est plus le même d'une version à l'autre, ou un document déjà protégé qui ne se restaure plus.

On a donc commencé par l'huissier. Un programme, le juge, fait passer 28 documents pleins de données personnelles inventées (lettres, tableaux, fiches, pages web, documents Word, PDF, archives) dans l'ancien moteur et dans le nouveau, avec la même clé, par les mêmes demandes, et compare tout, octet pour octet. Pour que deux moteurs tirent les mêmes « hasards », le moteur du juge, construit à part et jamais livré, tire les siens d'une suite fixée d'avance. Chaque étape devait finir par la même phrase : « 0 qui diffèrent ».

## Copier d'abord, changer ensuite

Les fichiers de dlib s'appellent les uns les autres par des chemins relatifs : changer un morceau du bas sans copier ceux qui l'appellent n'aurait rien changé au moteur. On a donc d'abord tout copié dans le moteur, tel quel, sous un autre nom de famille (l'espace de noms `psd`), avec une liste unique de ce qui venait encore de dlib. Puis chaque étape a vidé un peu cette liste, comme on coche les cartons d'un déménagement.

Les petits outils sont passés à macOS : le chiffrement par CommonCrypto, qui se sert des instructions AES de la puce, la somme de contrôle des ZIP par la zlib du système. Un test les compare à ceux de dlib sur 63 400 entrées tirées au hasard. Le compresseur des documents est resté celui de dlib : celui du système écrit d'autres octets, valides mais différents, et la règle de cette étape était l'identité.

## Deux modèles à refaire à la main

Restaient les deux modèles appris. Le premier, le marqueur de séquences, choisit pour chaque mot l'étiquette la plus probable compte tenu de ses voisins : un calcul classique, la recherche du meilleur chemin dans un graphe, qu'on a réécrit pas à pas en gardant l'ordre de dlib jusque dans les égalités.

Le second, le modèle des passages, est un petit transformer : 64 dimensions, 2 couches, 2 têtes d'attention. On l'a réécrit en C++ simple. Les passages trouvés étaient les mêmes, mais pas leur confiance, qui sort dans les résultats de la détection : elle différait au septième chiffre. C'est comme deux caissiers qui additionnent les mêmes tickets dans un ordre différent : au centime près, ils ne tombent pas toujours sur le même total.

Il a fallu retrouver l'ordre exact de dlib, couche par couche, en comparant chaque sortie intermédiaire. Le produit de matrices de dlib fait chaque multiplication-addition en une seule opération, arrondie une fois ; sa normalisation, non. Sa rotation des positions fusionne un produit sur deux. Et pour les fenêtres de moins de 29 octets, le compilateur réécrit à sa façon le produit des scores de l'attention : il arrondit les premiers produits séparément, par paquets de 16 puis de 4, et ne fusionne que les trois derniers. L'erreur est facile à commettre, et on l'a commise plusieurs fois avant de lire le code machine. Une fois chaque cas reproduit, les logits sont devenus identiques au bit près.

## Plus léger, et deux fois plus rapide

Le moteur sans dlib pèse 9,2 Mo au lieu de 12,1, et protège un texte de 30 000 octets en 0,45 s au lieu de 0,97 s, sur le même Mac, mesures alternées. Le mérite n'en revient pas à une astuce : le transformer de dlib recopiait son réseau pour chaque appel, par prudence, et faisait tourner une machinerie générale pour un tout petit modèle ; le calcul écrit pour lui seul n'a ni l'un ni l'autre.

## Une erreur de l'original, au passage

En comparant le décodage base64 du moteur à celui de dlib, on a trouvé une table de 255 cases lue à la case 255 : un octet `0xFF` dans le texte la lisait une case trop loin. AddressSanitizer, l'outil qui surveille la mémoire, le confirme sur le code de l'original. La correction tient en deux caractères dans dlib ; elle est notée pour l'auteur.

## Pour les curieux : étapes, mesures et fichiers

| Version | Étape | Vérification |
|---|---|---|
| 4.0.1 | Le juge et son corpus de 28 documents | Référence contre sa copie : 0 différence ; contre un vrai hasard : 10 documents diffèrent |
| 4.0.2 | Tout l'arbre copié dans `engine/` (espace `psd`) | Juge : 0 différence |
| 4.0.3 | SHA-256, HMAC, PBKDF2, AES par CommonCrypto ; CRC-32 par zlib ; base64 réécrit | 63 400 comparaisons avec dlib ; juge : 0 ; test complet 39 sur 39 |
| 4.0.4 | ZIP, documents, détection : liens coupés | Compilés sans le dossier de dlib ; juge : 0 |
| 4.0.5 | Marqueur de séquences : lecture du format de dlib, Viterbi à lui | 36 008 passages identiques ; une erreur volontaire en fait différer 415 textes |
| 4.0.6 | Modèle des passages : transformer en C++ simple | 3 graines, 12 042 textes, logits et confiance au bit près ; juge : 0 |
| 4.0.7 | Moteur construit sans dlib | Aucun symbole `dlib::` ; 9,2 Mo au lieu de 12,1 ; juge : 0 ; test complet 40 sur 40 |

Le débit, mesuré en alternance sur le Mac mini (protection d'un texte de 30 029 octets, ancien moteur puis nouveau, 6 fois) :

| Essai | Ancien moteur (4.0.1, dlib) | Nouveau moteur (4.0.7) |
|---|---|---|
| 1 | 0,966 s (31,1 Ko/s) | 0,453 s (66,2 Ko/s) |
| 2 | 0,968 s (31,0 Ko/s) | 0,453 s (66,2 Ko/s) |
| 3 | 0,967 s (31,1 Ko/s) | 0,457 s (65,7 Ko/s) |
| 4 | 0,966 s (31,1 Ko/s) | 0,452 s (66,5 Ko/s) |
| 5 | 0,966 s (31,1 Ko/s) | 0,453 s (66,3 Ko/s) |
| 6 | 0,966 s (31,1 Ko/s) | 0,454 s (66,2 Ko/s) |

Charge de la machine avant la mesure : 1,33. Le gain vient surtout du transformer, qui ne recopie plus son réseau à chaque appel, et du chiffrement de la puce.

Ce que l'ordre de dlib demandait, vérifié contre ses fonctions (`tt::gemm`, ses couches) :

- produit de matrices : chaîne de multiplications-additions fusionnées, dans l'ordre de l'indice commun ;
- normalisation RMS : carrés arrondis avant d'être ajoutés ;
- rotation RoPE : `fma(x0, c, -(x1·s))` et `fma(x0, s, x1·c)`, avec des tables calculées sinus et cosinus ensemble ;
- scores de l'attention sous 900 cases : le premier produit, puis `(hd-1) & ~3` produits arrondis ajoutés dans l'ordre, puis le reste fusionné.

Le changement de dlib à cette étape : `dlib/dlib/base64/base64_kernel_1.cpp`, table de décodage de `UCHAR_MAX + 1` cases au lieu de `UCHAR_MAX`.

## La suite

Le moteur ne doit plus rien à dlib ; il reste la phase 3, le ménage : ranger le code de Pseudalis dans la maison de Gulliver, retirer ce qui ne sert plus, et ne laisser à dlib que l'atelier d'entraînement à venir.
