# Dlib Transformer Extensions sur macOS, épisode 76 : deux maisons sous un toit, et une langue de moins

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé depuis [l'épisode 68](68-la-tete-trop-large.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B). Le passage du moteur GPU à Swift a été mesuré sans perte (voir plus bas).

Suite de [l'épisode 75](75-ce-que-la-page-gardait.md). La page de Gulliver rendait au service ce qu'elle calculait pour son compte. À cette étape, deux chantiers plus larges ont avancé côte à côte : Pseudalis est entré dans Gulliver, et l'Objective-C a quitté le dépôt au profit de Swift.

## Deux voisins, une seule porte

Jusqu'ici, le Mac faisait tourner deux services. Gulliver, pour discuter avec les modèles. Pseudalis, sur un autre port, pour retirer les données personnelles des documents. Chacun avait sa porte, sa serrure et son certificat ; on passait de l'un à l'autre par un lien, dans un autre onglet, et Gulliver parlait à Pseudalis en HTTPS, comme on écrit au voisin d'en face.

L'humain a demandé une seule application, avec un bouton pour passer de l'une à l'autre, la même connexion, et un Pseudalis qui ne dépende plus de dlib. Le travail a été découpé en trois phases : une seule application, puis Pseudalis sans dlib, puis le ménage. Le plan est au carnet, dans « Fusion de Pseudalis dans Gulliver ». La première phase est faite, sauf la bascule des vrais services, qui attend le feu vert de l'humain.

## Démonter les meubles avant de les porter

On ne déménage pas une armoire d'un bloc. Le service de Pseudalis a d'abord été allégé de ce qu'il empruntait à dlib : le chiffrement de ses clés et de son coffre passe par CommonCrypto, celui de macOS, les outils de texte des termes imposés sont copiés dans Pseudalis, et l'encodage base64 est écrit à la main. Chaque remplacement a été comparé à l'ancien : 9 000 comparaisons au hasard pour le chiffrement, 17 millions pour les outils de texte, sans une différence. La vraie clé maîtresse de l'humain, dérivée des deux façons, donne les mêmes clés : le coffre et les documents déjà protégés restent lisibles.

Le moteur de Pseudalis, celui qui reconnaît les noms, les adresses et les numéros, porte encore dlib. Plutôt que de le compiler dans Gulliver, on en a fait une bibliothèque à part, que le service charge au démarrage, comme on branche un appareil sur une prise. Elle n'expose que ses douze fonctions ; dlib reste à l'intérieur, sans jamais entrer dans la construction de Gulliver.

Puis le service a été coupé en deux : ce qui ouvre les données (clés, coffre, base, dossiers surveillés) d'un côté, son serveur HTTPS de l'autre. Le premier morceau s'ouvre maintenant dans le service de Gulliver, et ses routes passent sous `/pseudalis/`.

## Une clé pour un seul locataire

Deux programmes ne doivent jamais travailler ensemble sur les mêmes données : ils traiteraient à deux les fichiers déposés dans le dossier surveillé, chacun croyant être seul. Le dossier de Pseudalis a donc reçu un verrou, comme une clé qu'un seul locataire peut tenir à la fois. Tant que l'ancien service séparé tourne, Gulliver démarre sans anonymisation et le dit dans son journal ; il n'écrase rien.

Les règles d'accès ont été tranchées au plus prudent. Le coffre garde les originaux de tous les documents, sans séparation par profil : l'anonymisation suit donc la règle des réglages de Gulliver, libre sur le Mac lui-même, réservée à l'administrateur depuis la maison, refusée par Internet, y compris sa page. La passerelle de Cloudflare la refuse aussi, et un test le vérifie.

Le test complet de Pseudalis, ses 37 étapes (textes, fichiers, archives, dossier surveillé, termes imposés, colonnes, coffre), a été rejoué sur un service d'essai de Gulliver : tout passe. Le service séparé a ensuite été retiré du code : Pseudalis 4.0.0 n'a plus de programme à lui.

## Le passage d'une pièce à l'autre

Dans la page de Gulliver, un sélecteur « Gulliver | Pseudalis » existait déjà sous le logo ; il ouvrait l'autre service dans un nouvel onglet. Il mène maintenant à `/pseudalis/` dans le même onglet, et celui de Pseudalis ramène à la discussion. La page de Pseudalis envoie la connexion de Gulliver, et le relais, qui pseudonymise les questions envoyées à un modèle extérieur, appelle Pseudalis directement au lieu de lui écrire en HTTPS.

## Une langue de moins

L'Objective-C est la langue historique des programmes d'Apple. Le fork s'en servait là où il parle aux cadriciels du système : le texte comme JavaScript le voit, les PDF, la température de la puce, le chiffrement des connexions, le GPU. L'humain a demandé de tout passer en Swift, dlib compris.

Quatorze fichiers sont concernés (le quinzième fichier en « .m » du dépôt est du MATLAB, pas de l'Objective-C). La méthode n'a pas changé d'un fichier à l'autre : le C++ garde la logique, et Swift ne fait que parler aux cadriciels, par des fonctions C simples, comme on garde le même plan de maison en changeant seulement de plombier. Avant chaque remplacement, on a gardé l'ancien programme pour lui faire passer les mêmes épreuves que le nouveau :

| Morceau | Épreuve | Résultat |
|---|---|---|
| Titres des discussions | 3 890 cas | Mêmes octets |
| Mémoire de l'utilisateur | 4 541 cas | Mêmes octets |
| Lecture des PDF | 84 PDF du Mac, 7,4 Mo de texte | Mêmes octets |
| Connexions sortantes | 13 connexions réelles, plus un mandataire | Mêmes réponses |
| Épreuve des 40 questions | 4 169 réponses notées | Mêmes notes |
| Moteur GPU | Perplexité sur trois modèles, vitesse | Identique, sans perte |
| Backend Metal de dlib | `dtest --test_metal` | 4 041 contrôles verts |

## Le piège de l'emoji coupé en deux

Le premier fichier a appris quelque chose. Swift a deux façons de tenir un texte : la sienne, `String`, et celle d'Apple, `NSString`, qu'utilisait l'Objective-C. Quand un texte est coupé au milieu d'un emoji, il reste une moitié de caractère. `NSString` la garde telle quelle ; `String` la remplace par un « � ». Le titre d'une discussion coupé à 70 caractères n'aurait donc plus été le même. La règle a été écrite en tête du fichier commun : un texte reste un `NSString` d'un bout à l'autre. Les milliers de cas comparés ne montrent plus aucune différence.

## Le GPU ne doit rien perdre

Le moteur GPU était le morceau délicat : c'est lui qui écrit la réponse, et le projet veut le Gulliver le plus rapide possible. Chaque mot de la réponse demande des centaines de commandes au GPU, et chacune passe maintenant par Swift.

La justesse d'abord : la perplexité sur le GPU est identique au chiffre près sur trois modèles, dont un modèle à experts. Puis la vitesse, en alternant l'ancien et le nouveau. Une première série semblait donner un léger retard au nouveau ; c'était la puce qui chauffait d'une mesure à la suivante, de 66 à 74 °C, en pénalisant toujours celui qui passait en second. Mesurées en ordre croisé (nouveau, ancien, ancien, nouveau…), les deux versions sont à égalité. Sur le modèle à experts, un vrai petit écart restait : 0,5 % à la lecture, dû à une vérification que Swift fait sur ses objets à chaque accès. Elle ne sert à rien ici, où un seul fil tient chaque série de commandes ; une fois coupée, l'écart a disparu.

## Ce qui change dans dlib

Le backend Metal des tenseurs de dlib, ajouté par le fork, passe lui aussi en Swift : ses deux fichiers Objective-C++ deviennent un fichier Swift pour Metal et deux fichiers C++ pour le reste. Les messages d'erreur sont repris mot pour mot. Le changement a sa ligne au registre des notes pour l'auteur.

## Pour les curieux : les versions et les vérifications

| Version | Ce qui change | Vérification |
|---|---|---|
| Pseudalis 3.5.0 | Chiffrement par CommonCrypto et Security | 9 000 comparaisons, clés réelles identiques |
| Pseudalis 3.6.0 | Outils de texte copiés, base64 sans Mbed TLS | 17 197 568 + 3 000 comparaisons, 0 différence |
| Pseudalis 3.7.0 | Moteur en bibliothèque (`libpseudalis-engine.dylib`, 12 symboles) | Test complet 37/37 |
| Pseudalis 3.8.0 | `open()`/`close()`, verrou `service.lock` | 37/37 ; second service refusé |
| Gulliver 7.37.0, Pseudalis 3.9.0 | Pseudalis ouvert dans Gulliver (`/pseudalis/v1`) | 37/37 sur Gulliver ; test de Gulliver 93 étapes, 0 échec |
| Gulliver 7.38.0, Pseudalis 3.10.0 | Relais direct, sélecteur dans le même onglet | `test_host` : 3 contrôles neufs |
| Pseudalis 4.0.0, Gulliver 7.38.1 | Service séparé retiré | 38/38 par Gulliver |
| Gulliver 7.39.0 à 7.45.0 | Titres, mémoire, PDF, température, TLS, épreuve, débordements, moteur GPU en Swift | Voir le tableau plus haut |

- Les mesures croisées du moteur GPU (lecture d'un prompt de 3 584 tokens, Qwen3-VL 4B, ordre B A A B B A A B) :

  ```
  A moyenne 2501.7
  B moyenne 2516.8
  ```

- Le modèle à experts, sans la vérification d'exclusivité de Swift (`-enforce-exclusivity=unchecked`) :

  ```
  A lecture 1216.9 écriture 74.70
  B lecture 1217.5 écriture 74.80
  ```

- La frontière entre C++ et Swift : des fonctions déclarées `@_cdecl` en Swift ; un texte entre en pointeur et longueur, et sort dans un tampon pris par `malloc`, que le C++ rend par `free`. Les programmes sont liés par le C++ avec le Swift de macOS (`/usr/lib/swift`) : rien n'est embarqué.
- Fichiers de dlib touchés : `dlib/dlib/cuda/metal_dlib.swift` (nouveau), `metal_dlib.cpp` et `metal_kernels.cpp` (à la place de `metal_dlib.mm` et `metal_kernels.mm`), `metal_dlib_internal.h`, `dlib/dlib/CMakeLists.txt`.
- Une erreur en chemin, corrigée : un remplacement de texte en ligne de commande, mal délimité, a écrit une commande en tête de chaque ligne de deux scripts de mesure. Ils ont été remis depuis le dépôt avant d'être modifiés comme prévu.

## La suite

La fusion attend sa bascule : arrêter le Pseudalis séparé qui tourne encore, puis redémarrer Gulliver, qui l'ouvrira. Viendra ensuite la deuxième phase, la plus longue : réécrire le moteur de Pseudalis hors de dlib (détection, remplacement, lecture des documents), en prouvant à chaque étape qu'il donne les mêmes octets que l'ancien.
