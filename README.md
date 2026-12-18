# Journal de Dlib-Transformer-extensions

Ce que [Cydral/Dlib-Transformer-extensions](https://github.com/Cydral/Dlib-Transformer-extensions) ajoute, jour par jour, du plus récent au plus ancien. Résumés rédigés par une IA à partir du code : à vérifier avant de s'y fier.

## Où va l'auteur

- **Des petits modèles maison, entraînables de bout en bout.** L'auteur définit sa propre famille (Cygnus S pour processeur, M pour GPU) et empile les briques des architectures hybrides récentes (couches Mamba-3, mélange d'experts, attention différentielle, delta à mémoire bornée). Le dépôt passe de l'exécution de ces modèles à leur entraînement complet, sur CPU comme sur GPU, avec des gradients vérifiés.

- **Un entraînement distribué, collaboratif et respectueux de la vie privée.** La fédération (plusieurs machines entraînent ensemble sans partager leurs données) gagne en robustesse : moyenne tronquée, notation des participants, bruit de confidentialité cryptographique, budget cumulé entre sessions, envoi par fragments pour économiser la bande passante. Albireo-Training devient un produit Windows installable, où les élèves génèrent localement leurs dialogues synthétiques avec des modèles « enseignants » et collectent leurs documents en tâche de fond.

- **La vitesse d'inférence, mesurée contre llama.cpp.** L'effort porte sur le coût des lancements GPU (groupage, graphes rejoués), le calcul en entiers auto-chronométré, l'AVX2 sur processeur, et la répartition CPU/GPU selon des mesures réelles plutôt que des suppositions. Le moteur suit aussi vite les modèles publiés grâce à une chaîne safetensors → GGUF → exécution, et à la distillation entre tokenizers différents.

- **Des données d'entraînement propres et protégées.** La pseudonymisation évolue vers la fabrication de corpus avec valeurs fictives non réversibles, avec détection des secrets, lecture des documents Office/HTML, filtrage de qualité et dédoublonnage. Les lectures de fichiers refusent désormais les contenus corrompus ou forgés.

- **Compatibilité et fiabilité de déploiement (tendance plus discrète).** Le relais s'ouvre à d'autres fournisseurs (Copilot, Foundry, formats de réponses Mistral), et le produit se durcit : mises à jour automatiques, élévation Windows simplifiée, désinstallation complète, adéquation modèle/matériel.

---

## 18 décembre 2026

**Petits modèles Cygnus S/M définis dans la bibliothèque, distillation entre tokenizers différents, fédération en flux par fragments, dédoublonnage de textes, et chargement de fichiers sérialisés durci**
- *dlib (modèles)* : `cygnus_s` (37 M de paramètres, fenêtre 256, pour processeur) et `cygnus_m` (271 M, mélange d'experts, fenêtre 1024, pour carte graphique) sont désormais définis une fois pour toutes (mélange de couches « delta » à mémoire bornée et d'attention, mémoire de n-grammes hachés), et les programmes d'entraînement de base et d'instruction les partagent via `--model s|m`, avec un fine-tuning qui ne note que les réponses.
- *dlib (distillation)* : un élève peut apprendre d'un professeur qui a un autre tokenizer, en comparant la probabilité que chacun donne aux mêmes morceaux de texte (`slm_distill_ex --record-chunks` puis `--train-chunks`, avec un tokenizer d'élève pris dans un autre GGUF).
- *slm_federated_ex* : la fédération peut fonctionner en flux (`--fragments`, `--mixing`) : chaque tour ne synchronise qu'un fragment des paramètres, ce qui réduit les octets échangés par tour.
- *dlib (données et calcul)* : signatures MinHash et index de quasi-doublons pour dédoublonner un corpus ; calcul de la perte et du gradient softmax par lignes en AVX2, CUDA et NPU, et noyaux AVX2 pour les réseaux delta.
- *dlib (sérialisation)* : la lecture de tableaux, matrices, tenseurs, images, tokenizers et couches de n-grammes refuse les fichiers corrompus ou forgés avant d'allouer la mémoire déclarée.

➜ Cap : l'auteur construit sa propre famille de petits modèles entraînables de bout en bout (processeur comme GPU), distillables depuis n'importe quel modèle, et entraînés de façon distribuée avec peu de bande passante, tout en rendant les entrées de fichiers fiables.

<sub>Commits : [0e8edc1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0e8edc1dd4398e65abe4a10ae49a1e6824c290d6)</sub>

## 14 décembre 2026

**Pas de nouveauté fonctionnelle** (mise à jour des en-têtes de copyright : nouvelle adresse de contact Cydral Technology et rétablissement de la mention de Davis E. King dans les fichiers issus de Dlib)

<sub>Commits : [f861f2e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f861f2ed87ace0be724439e841f5583bb8dd033f)</sub>

## 13 décembre 2026

**Collecte en arrière-plan des documents de l'élève, entraînement du tokenizer sans Albireo, relais qui refuse les requêtes vides**

- *Albireo-Training 0.11.0* : le service collecte désormais seul les documents d'un abonnement, dès son démarrage et tant qu'un administrateur ne l'arrête pas (relances périodiques, sur demande ou après un changement de politique ou de dossiers, reprise espacée après échec), en n'utilisant qu'une part limitée du processeur (25 % par défaut) et en se mettant en pause selon la chaleur, le disque ou l'économie d'énergie.
- *Albireo-Training 0.11.0* : le corpus reste utilisable pendant une passe de collecte, et l'élève intègre les nouveautés à son tour suivant ; l'état détaillé de la collecte (en cours, en pause, en échec, en attente d'un utilisateur connecté) est visible dans le statut et la fenêtre.
- *Albireo-Training 0.11.0* : un maître peut entraîner le tokenizer (le découpage du texte en unités) d'un modèle de base sur un dossier de son ordinateur, sans passer par Albireo ; le délai d'inactivité peut être nul, et la fenêtre s'ouvre plus grande, reprend le focus après une invite Windows et trace ses lignes dans le rail seul.
- *Albireo 1.1.7 (relais)* : le relais répond désormais 400 à une requête dont les messages ne contiennent ni texte ni image après filtrage des rôles et contenus qu'il ne transmet pas, au lieu d'envoyer une liste vide au moteur externe.

➜ Cap : l'auteur rend l'apprentissage de l'élève autonome et continu en tâche de fond, sans dépendre de l'usage de la machine, tout en durcissant les frontières du relais.

<sub>Commits : [ecb8541](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ecb854178bb8f55953a27da51650ff5056b89958) [7108b29](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7108b295ad7b90a3a2b7370b7fb4b4a9d030ff50)</sub>

## 12 décembre 2026

**Réouverture des modèles fusionnés par llama.cpp, lecture des réponses Mistral en blocs typés, Mistral Large 4 sur Foundry**
- *Moteur (chargement de modèles)* : on peut désormais charger un modèle que llama.cpp a refusionné en un seul fichier (par exemple Qwen2.5 Coder 7B du catalogue), alors que le service le laissait non chargé ; un `split.count` à 0 est lu comme un modèle en un seul morceau.
- *Relais (API compatible OpenAI)* : il lit maintenant les réponses des moteurs Mistral qui raisonnent, écrites sous forme de listes de blocs typés (texte, raisonnement), en flux comme en réponse entière, donc le raisonnement est conservé et le texte n'est plus perdu.
- *Microsoft Foundry* : Mistral Large 4 est disponible (contexte d'1 million de jetons, images, effort de raisonnement low/medium/high), et le raisonnement de Mistral Medium 3.5 peut être activé ou coupé ; une demande sans raisonnement envoie `reasoning_effort none`, ou le niveau le plus bas du modèle.
- *Application web* : l'export marque les questions issues des suggestions de l'écran d'accueil (origine « suggestion »), tant qu'elles n'ont pas été modifiées.

➜ Cap : le projet cherche à être compatible avec les formats réels des modèles et des fournisseurs (fichiers fusionnés, réponses structurées, catalogues cloud) plutôt qu'à ajouter des fonctions propres.

<sub>Commits : [0e9f343](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0e9f3432a3e1df1e20111c6922ca754b41c61aaa)</sub>

## 11 décembre 2026

**Entraînement des décodeurs hybrides des familles olala et qwen4 : couches Mamba-3, experts routés, attention différentielle et mise à jour géodésique, avec noyaux CPU/CUDA**
- *dlib (mamba3)* : on peut désormais entraîner une couche Mamba-3 (modèle à état de taille bornée, qui résume la séquence lue) sur des lots de séquences, avec points de contrôle d'état et gradient exact calculé par retour dans le temps, en plus de l'inférence qui existait déjà.
- *dlib (routed_experts)* : on peut entraîner un mélange d'experts où chaque jeton choisit ses experts (scores sigmoïde dans un espace latent, ou softmax sur les meilleurs), avec équilibrage de charge par une perte ou par un biais de sélection ajusté à chaque passe arrière.
- *dlib (differential_attention, geodesic_update)* : on peut entraîner l'attention d'olala (produits de tenseurs, décalage de jeton, têtes différentielles qui retranchent le bruit) et un état caché qui tourne sur une sphère au lieu d'être normalisé ; la couche squared_relu est aussi ajoutée.
- *dlib (hybrid_transformer)* : de nouvelles briques (latent_moe, token_moe, geodesic_block, geodesic_stack) permettent d'assembler un modèle olala ou qwen4 en alternant les types de couches, tout en restant entraînable ; les tests comparent les gradients à des différences finies.

➜ Cap : le dépôt passe de l'inférence de ces architectures hybrides récentes à leur entraînement complet, sur CPU comme sur GPU.

<sub>Commits : [2fe2859](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2fe285974c4690a1f8d8574f37d3e187441ce80f) [efe19a4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/efe19a466188cb4529d2a6e7ad2c0f1745bfe301) [5fece8d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5fece8d2d69ca4a8b81fc0cce8359f286466b077)</sub>

## 10 décembre 2026

**Correction des gradients des embeddings par couche sur GPU (CUDA)**
- *dlib (couche d'embeddings n-grammes)* : l'entraînement sur carte graphique additionne désormais correctement les gradients de tous les pas d'un lot qui lisent la même ligne de la table (n-gramme répété ou collision de hachage), au lieu d'en perdre une partie.
- *dlib (tt::embeddings_gradient)* : la fonction exige maintenant une fréquence supérieure à 1 pour tout indice répété, et sa documentation précise quelles mises à jour sont atomiques (c'est-à-dire sûres en cas d'écritures simultanées).

➜ Cap : l'auteur fiabilise l'entraînement GPU de ses modèles à base de n-grammes pour qu'il donne les mêmes résultats que sur processeur, plutôt que d'ajouter de nouvelles fonctions.

<sub>Commits : [c9cb31b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c9cb31b91a85f5e63768d08b654504ce54904eab)</sub>

## 9 décembre 2026

**Dlib apprend à construire des décodeurs hybrides de type Qwen4 (attention linéaire, connexions hyper, plongements de n-grammes) et Albireo 1.1.5 sert Qwen4 35B A3B sur processeur**
- *Dlib (couches)* : on peut désormais empiler des réseaux « gated delta » (attention linéaire à état qui oublie et écrit, avec convolution causale courte), des hyper-connexions (plusieurs flux résiduels mélangés avant chaque bloc), des plongements par couche de n-grammes hachés dans une grande table, et une porte sigmoïde pour l'expert partagé, avec entraînement, sauvegarde et état conservé en génération incrémentale.
- *Dlib (attention)* : l'attention à groupes de requêtes accepte une porte de sortie et une rotation de position partielle (seulement les premières valeurs de chaque tête), via `gated_gqa_attention`.
- *Dlib (calcul)* : les nouvelles opérations existent sur processeur et sur GPU CUDA, avec des tests comparant les deux et des vérifications de gradient.
- *Dlib (exemple et tokenizer)* : l'exemple `slm_hybrid_ex` entraîne et fait générer un petit modèle de caractères avec ces couches, et le tokenizer lit le pré-découpage `qwen4`.
- *Albireo (moteur)* : le moteur calcule Qwen4 35B A3B sur processeur à partir d'un fichier GGUF en trois parties, avec son format de conversation et son entrée au catalogue ; le diff de code fourni ne montre pas ce moteur, seulement le message de commit.

➜ Cap : l'auteur ajoute à Dlib les briques des architectures hybrides récentes, entraînables et pas seulement exécutables, pour que les modèles servis par Albireo puissent aussi s'étudier et se reproduire en local.

<sub>Commits : [565720f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/565720f68d34ead585f275136ce16cfdbfe48379) [0a50d8c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0a50d8c0700a9a9061d07204016d7dc48368943e) [1ef7191](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1ef71913482d2e78c3f80e544cf73dffb112b393)</sub>

## 7 décembre 2026

**Élévation Windows sans dialogue propre et désinstallation qui efface aussi les discussions du navigateur**
- *Albireo-Training (0.8.0)* : un changement d'administrateur est désormais appliqué par le programme élevé dès que l'on accepte l'invite Windows (UAC, la demande d'autorisation du système), sans dialogue ni bureau privé ; une question simple n'apparaît que pour supprimer des données ou mettre fin à une adhésion.
- *Albireo-Training (0.8.0)* : les onglets d'une section n'affichent plus de barre de défilement ; ils défilent latéralement (molette comprise) quand le zoom les fait déborder, avec l'onglet courant ramené dans la vue.
- *Albireo (1.1.5)* : la désinstallation supprime les discussions que les navigateurs de tous les comptes de l'ordinateur gardent pour l'application web (IndexedDB, stockage de cache, pour Edge, Chrome, Firefox et une dizaine d'autres), sauf si l'on choisit de conserver les données.
- *Albireo (1.1.5)* : les brouillons de l'application web sont stockés dans la base du navigateur plutôt que dans localStorage, et un onglet relit un brouillon modifié par un autre onglet.

➜ Cap : l'auteur resserre la sécurité et la maîtrise des données (consentement unique de Windows, effacement complet à la désinstallation) pour faire de ces applications locales des outils dignes de confiance sur un poste partagé.

<sub>Commits : [905d627](https://github.com/Cydral/Dlib-Transformer-extensions/commit/905d6270dcaa483fb5f8238ca9b9f6eb131a4857) [ead5d85](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ead5d856e716907a2a166aa19aa354e1a57d0631)</sub>

## 6 décembre 2026

**Calcul matriciel accéléré pour processeurs AVX2 dans dlib, moteurs GPU (NVIDIA, Intel), données synthétiques et confirmation des actions d'administrateur**

- *dlib (produit matriciel AVX2)* : un nouveau produit de matrices pour les processeurs AVX2/FMA/F16C (tt::gemm, activé par l'option de compilation DLIB_AVX2_GEMM, désactivée par défaut) répartit le calcul sur plusieurs threads, avec un gain annoncé de 8 à 21 fois sur deux cœurs par rapport au produit de dlib compilé pour les mêmes instructions ; le détecteur de processeur reconnaît aussi LZCNT et MOVBE.
- *Albireo-Training (moteurs de calcul)* : le worker charge désormais un moteur choisi dans le menu « Accélérateur » (automatique par défaut) : x64 générique, AVX2, carte NVIDIA via CUDA, NPU ou GPU Intel via OpenVINO, le service n'en retenant un que si l'appareil est présent et écartant un moteur défaillant.
- *Albireo-Training (données synthétiques)* : les enseignants génèrent paraphrases, continuations, textes à partir de notes, instructions variées et conversations, gardent le meilleur de plusieurs réponses avec des paires de préférence, et un schéma « fondation » peut faire apprendre ces textes à côté des documents, dans une part fixée par son maître.
- *Albireo-Training (documents et administration)* : les documents lus par un élève sont conservés entre sessions (30 jours, 4 jeux au maximum), le maître peut demander une relecture, la fenêtre tourne sans élévation et chaque changement d'administrateur est confirmé dans une boîte de dialogue élevée, chaque compte Windows enregistrant ses propres dossiers.

➜ Cap : le projet vise un entraînement local sur le matériel de chaque poste, qu'il exploite au mieux (CPU, GPU, NPU), en renforçant les données qui l'alimentent et la sécurité de son administration.

<sub>Commits : [f1b5509](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f1b5509a41113b438b327f689bcda1f7d501cb28) [d839fd3](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d839fd3aa975523031b4396597fe91c0d67c004c) [18c70bf](https://github.com/Cydral/Dlib-Transformer-extensions/commit/18c70bf0b5f2832cb1c5a77f33ee15bd5654945f) [c2352bc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c2352bc675a75535463e27c3b347fb3f4434099b) [f1aca1f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f1aca1f2f8d0e3ec6916e7c7cf6f2f54d8425221) [6ecb291](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6ecb291c31325c9bff1738ce9fc34ab1723c7895) [dcfd9bc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/dcfd9bcd861bbecb12b30b06b81881589c253092)</sub>

## 5 décembre 2026

**Albireo-Training : le maître note chaque membre, le relais se protège, une seule fenêtre unifiée et un installateur qui ne casse rien**

- *Maître (apprentissage fédéré)* : il note la contribution de chaque participant (fiabilité, validité, alignement des mises à jour) et peut exclure ceux sous un seuil (`min_contribution`), ainsi que ceux qui envoient des messages qu'aucun programme légitime ne produit (plus de 32 refus par heure).
- *Relais* : un portail avant la base limite les requêtes par adresse (débit, requêtes malformées, inscriptions, connexions simultanées), et un quota quotidien de transfert (`daily_transfer_mb`) s'applique au poste étudiant ; une boîte de messages non lus du maître est plafonnée à 64 par membre.
- *Fenêtre Windows* : une seule fenêtre (page WebView2 pilotée par un modèle portable) remplace les précédentes, en cinq langues, avec saisie guidée des valeurs et réglages de calcul pendant l'usage de l'ordinateur ; la protection traite une carte graphique utilisée par d'autres programmes comme une activité de l'utilisateur et se met en pause.
- *Installateur et mises à jour* : l'installateur embarque la fenêtre et les licences, vérifie contenu et dossiers avant toute modification, restaure l'état initial en cas d'échec, et le service se met à jour automatiquement (redémarrage, reprise, quotidien) en migrant les données locales avec export et rapport.

➜ Cap : le projet passe du prototype à un produit Windows déployable et durci, avec un apprentissage collaboratif qui mesure la qualité de chaque participant et se protège des abus.

<sub>Commits : [d4f7f8c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d4f7f8cbba18660f2775602d80c1dc12681c290a) [044ef4c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/044ef4c03654f8099bb904938bf4a2dbc9169b2e) [ea947ce](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ea947ceb644629308b72b8c4884fd66748286dc5) [7cfa85f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7cfa85f6e2774e96682b274349816660aaa69ac8) [c8f7914](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c8f7914a51a932b0d8d15ba391fc8a6b3e2eb273) [b4bc291](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b4bc291dd9db70362d1486b05f970716f371e329) [f6d8514](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f6d8514eae924f7efe0c357e36c7764dcfd6a4eb)</sub>

## 4 décembre 2026

**Relais vers Microsoft Foundry, distillation et fine-tuning avec dialogues générés localement par chaque étudiant**
- *Albireo (service relais)* : on peut désormais brancher un sixième fournisseur, Microsoft Foundry (Azure) : le relais liste les déploiements d'une ressource avec leurs modèles et leurs niveaux d'effort de raisonnement, et route les modèles Anthropic et les autres vers la bonne interface, avec la clé gardée liée à son adresse.
- *Albireo (barre système Windows)* : une page dédiée à Foundry AI permet de saisir l'adresse et la clé, de choisir un déploiement dans la liste, et reconnaît automatiquement les modèles vendus directement par Azure (GPT, o-series, DeepSeek, Mistral, etc.), y compris les versions affinées ; les boutons de connexion à GitHub Copilot suivent désormais l'état du jeton.
- *Albireo-Training* : dans une distillation, le maître liste des modèles « enseignants » et chaque étudiant écrit ses propres dialogues avec les modèles génératifs de son Albireo local, sans que le maître ne voie ni enseignant ni dialogue, et sans consommer de budget.
- *Albireo-Training* : le fine-tuning, les adaptateurs et les exports peuvent aussi utiliser des enseignants, qui écrivent des exemples (résumé, explication, questions, traduction, appels d'outils) sur des passages des documents locaux de l'étudiant, avec les politiques locales de confidentialité qui s'appliquent et un nettoyage des dialogues quand un document change.

➜ Cap : l'auteur ouvre le relais à d'autres clouds et pousse l'entraînement collaboratif vers des données synthétiques générées chez chaque participant, afin que les documents privés ne quittent jamais la machine.

<sub>Commits : [4234192](https://github.com/Cydral/Dlib-Transformer-extensions/commit/42341921a486ea0ca4f327327cf9e0da3833c45f) [6edab39](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6edab39dff430f72c16381bd804fc9128894d952) [1ed935b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1ed935bee0b8e82ca93a6a607aa5a517d9d2ac51) [253978c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/253978c82437b7bbc08049b79990474b1bb8be69)</sub>

## 3 décembre 2026

**Entraînement fédéré : compression par blocs, bruit de confidentialité par générateur au choix, cumul du budget de confidentialité entre sessions**
- *dlib (delta_encoder)* : on peut désormais n'envoyer que certains blocs de paramètres à chaque tour ; un bloc écarté ne part avec aucune valeur et sa part est reportée (« résidu » de compression) au prochain envoi qui le contient, ce qui permet d'entraîner un facteur puis l'autre en alternance.
- *dlib (privatize_delta)* : le bruit gaussien qui protège une mise à jour peut maintenant être tiré d'un générateur de son choix (par exemple cryptographique) au lieu du seul Mersenne Twister de dlib, dont la graine de 32 bits permettrait de retrouver et retirer le bruit.
- *dlib (privacy_accountant)* : on peut additionner le budget de confidentialité dépensé par deux séries de publications sur les mêmes données (par exemple deux sessions sur les documents d'un même ordinateur) avec `compose`.

➜ Cap : l'auteur renforce les briques de dlib pour un apprentissage fédéré à adaptateurs avec une confidentialité réellement tenue d'une session à l'autre, au-delà du simple calcul local.

<sub>Commits : [525429d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/525429d305bdc359381006ddd7eabce61c510abe) [c9bfc4d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c9bfc4d68b5361b45e12068413b72e080b6095cc) [1af7f3a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1af7f3a02da9fa3aace0765a98cd5b65b77691be) [1e1a45d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1e1a45d4fb302e6515e9499a43093dca4928945e)</sub>

## 2 décembre 2026

**Icône de zone de notification fiable après mise à jour, Albireo-Training livré en MVP, relais Copilot limité aux modèles du compte, adéquation modèle/matériel**

- *Pseudalis Community 1.1.2 / Albireo (icône)* : après une mise à jour posée par le service, l'icône redémarre sur le nouveau programme, dans chaque session utilisateur concernée, et remplace l'ancienne (qui gardait sinon l'ancienne version et sa fenêtre « À propos » jusqu'à fermeture), la version du fichier étant lue directement dans ses octets.
- *Albireo 1.1.1–1.1.2 (icône et fenêtre des modèles)* : l'icône clignote pendant que le service travaille et indique la version et l'étape de la mise à jour ; l'infobulle nomme le moteur d'inférence (ex. « OpenVINO (GPU) · prêt ») ; les modèles adaptés à la machine apparaissent en gras bleu, évalués selon la mémoire et, pour les mélanges d'experts, selon les paramètres actifs (renseignés dans le catalogue pour Olala 1.0 mini 7A1B et Qwen3-VL 30B A3B).
- *Relais GitHub Copilot* : il ne liste plus que les modèles du compte (plus de modèle « automatique », le modèle par défaut du compte le remplace) et signale un jeton refusé (401) en attendant une nouvelle connexion.
- *Albireo-Training (MVP)* : un maître par infrastructure, avec une identité dont l'empreinte est épinglée par les étudiants (succession et révocation possibles), admet lui-même ses étudiants ; on peut affiner un modèle à partir d'un export ou par adaptateurs de faible rang (LoRA/DoRA), et la norme d'écrêtage se règle toute seule selon les réponses des étudiants, avec une page d'observation en « constellation ».

➜ Cap : le projet fiabilise le déploiement sur poste (mises à jour, adéquation au matériel) tout en bâtissant un entraînement distribué où la confiance repose sur une identité cryptographique plutôt que sur des sessions publiques.

<sub>Commits : [d5e01c7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d5e01c773723b61c8c9be6b9546cb1a0a9dcebc3) [ed6bfa4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ed6bfa4cbb0108257923c2d6a03afde1b0141d2c) [01e5a2b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/01e5a2b03a2bedbeb109b89fca1bb3d791f6d9a3) [1a4e569](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1a4e569afc6b0de510695358052f6a12dc207067) [e8e6dc6](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e8e6dc699ffde73903bd626b6d4b6cc14439139d)</sub>

## 30 novembre 2026

**Albireo 1.1.0 génère plus vite sur carte graphique, Copilot rejoint le relais, Pseudalis règle sa sensibilité, Albireo-Training devient un produit installable**

- *Albireo (dlib/cuda, moteur)* : la génération d'un token multiplie désormais en nombres entiers (activations arrondies sur 8 bits, instruction `__dp4a` sur cartes compatibles) pour les formats Q4_0/1, Q5_0/1, Q8_0, Q4_K, Q5_K, Q6_K, avec repli sur le calcul en flottants ; le moteur chronomètre lui-même les variantes sur les premiers tokens et garde la plus rapide (réglable par `ALBIREO_INTEGER_PRODUCTS`).
- *Albireo (relais)* : on peut brancher un compte GitHub Copilot (connexion par « device flow », liste des modèles du compte, routes d'administration dédiées), et tous les profils de relais saisis sont conservés.
- *Albireo (mises à jour)* : une vérification de mise à jour qui échoue (site injoignable, réveil de veille avant le réseau) est retentée au bout de 15 min, avec un délai doublé à chaque échec, jusqu'à 6 h.
- *Pseudalis Community 1.1.1* : un seuil de confiance `min_confidence` (4 niveaux, 80 par défaut, réglable à chaud, via curseur web ou `--threshold` en ligne de commande) permet d'arbitrer entre fausses détections et données personnelles laissées en clair ; les secrets et les règles explicites gardent leur propre confiance.
- *Albireo-Training* : le composant devient un vrai produit Windows — services maître/élève avec reprise sur point de contrôle et valeurs chiffrées, distillation des modèles génératifs d'Albireo vers les modèles Cygnus (dialogues multilingues, jeton propre à la session), fenêtre refaite avec icônes, installeur/désinstalleur complet.

➜ Cap : l'auteur pousse l'inférence locale vers le calcul entier auto-calibré, élargit les fournisseurs du relais, et industrialise l'entraînement collaboratif et la confidentialité en produits Windows installables.

<sub>Commits : [3ee62c4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3ee62c4d97595bbe53dba04e3dc1b58e041899d6) [56f5c73](https://github.com/Cydral/Dlib-Transformer-extensions/commit/56f5c737916342746538e319fb249e26700890d8) [fe7657f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/fe7657fb627e545f1d2cc781f5fea53d47335903) [c3cb6c1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c3cb6c18236e5529f1a498a5aaf688762501e76d) [7651f78](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7651f78400fbe073b2b5475c86c6b0e0e023c5ad) [88384b0](https://github.com/Cydral/Dlib-Transformer-extensions/commit/88384b00b37519ba380ec5b6a050ca991a75ab45) [d446636](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d446636c78d6efab6c0b4f2f9cc531eeaa0eb512) [29f12ea](https://github.com/Cydral/Dlib-Transformer-extensions/commit/29f12eab4c8d1ebac5c919d1c677f48492060481) [3777e66](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3777e66cf6e9404c38dcbf45398d6796b0b51595) [90b3ff0](https://github.com/Cydral/Dlib-Transformer-extensions/commit/90b3ff074904b930a9768e569b97b66c9c399285)</sub>

## 29 novembre 2026

**Lecture de documents Office et HTML, filtrage de qualité des corpus, comptabilité de confidentialité et moyenne tronquée pour fédérer des modèles**
- *dlib (documents)* : on peut extraire le texte brut de fichiers Word, PowerPoint et Excel (paragraphes, notes, cellules) et de pages HTML (en ignorant scripts et menus), pour alimenter un corpus d'entraînement.
- *dlib (corpus)* : on peut écrire des corpus de documents, mesurer la qualité d'un texte (part de lettres, lignes ou séquences répétées) et identifier laquelle des 24 langues officielles de l'UE il utilise, afin de filtrer les données avant entraînement.
- *dlib (fédération)* : la consolidation des mises à jour de plusieurs modèles accepte une moyenne tronquée coordonnée par coordonnée (on écarte les valeurs extrêmes, ce qui limite l'effet d'un participant défaillant ou hostile) ; un comptable de confidentialité (Rényi) calcule le budget (epsilon, delta) dépensé, et une mise à jour d'envoi échoué peut être réintégrée dans l'encodeur au lieu d'être perdue.
- *dlib (réseaux, exemple slm_federated_ex)* : les mélanges d'experts gardent une même disposition de paramètres dès la première passe, ce qui permet de les fédérer ; l'exemple garde les poids quantifiés en mémoire (taille proche du fichier), exporte dans le type d'origine et offre une option `--trim`.

➜ Cap : le projet prépare l'entraînement fédéré de petits modèles sur des données réelles de documents, avec des garanties de robustesse face aux participants fautifs et de confidentialité chiffrée.

<sub>Commits : [9174229](https://github.com/Cydral/Dlib-Transformer-extensions/commit/91742295b485e439a4d00070377303d7d94c02d2)</sub>

## 28 novembre 2026

**Génération de corpus d'entraînement avec valeurs fictives plausibles, et protection plus fiable des champs Word et des textes issus de traitements de texte**
- *dlib/privacy (fictive_values)* : on peut désormais remplacer chaque donnée personnelle (noms, adresses, téléphones, IBAN, cartes, dates, secrets…) par une valeur fictive plausible de même type, langue et forme, tirée d'une clé de corpus, sans table de correspondance et de façon non réversible. Les variantes d'un même nom restent liées, et les valeurs reprennent des plages réservées à la fiction (téléphones, IBAN de test, domaines d'exemple, IP de documentation).
- *document_anonymizer* : accepte un « écrivain de valeurs » pour les formats texte, CSV et balisage : au lieu d'étiquettes ou de substituts, on obtient directement un texte réécrit avec des valeurs fictives (les formats Word, Excel, PowerPoint et PDF sont refusés dans ce mode).
- *Service (/v1/corpus)* : le service fabrique, écrit et supprime des corpus fictifs par lots (jusqu'à 256 textes ou 4 Mio), avec une clé protégée et effacée à la suppression, un jeton d'administration et un journal sans aucun texte ni valeur. Il refuse la restauration. L'interface web liste les appelants et le document OpenAPI décrit les sept routes.
- *ooxml_anonymizer / pii_detector* : les instructions de champs Word qui renvoient à un autre endroit du document (REF, PAGEREF, TOC, SEQ…) ne sont plus altérées, donc les renvois ne cassent plus ; les espaces insécables en bord de valeur sont ignorés, les restes d'une protection précédente ne sont plus pris pour un identifiant, et un identifiant en minuscules isolé dans une phrase n'est retenu que si le modèle de spans le confirme. Le détecteur de NIR accepte les mois 13 à 19, ce qui permet de reprotéger un texte écrit avec des valeurs fictives.

➜ Cap : l'auteur passe de la simple détection et pseudonymisation réversible à la production de jeux de données d'entraînement réalistes et non réversibles, tout en fiabilisant le traitement des documents Office réels.

<sub>Commits : [06c6d8e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/06c6d8ed8c6cb108de7f6b10cd3d1ed78ac3c91d)</sub>

## 27 novembre 2026

**Entraînement fédéré, écriture de fichiers GGUF, adaptateurs LoRA sur modèle GGUF et rejeu des lancements GPU en graphes**
- *dlib (entraînement fédéré)* : plusieurs « élèves » entraînent chacun une partie d'un texte, envoient des mises à jour compressées (avec report des erreurs) et des résumés de courbure, et un maître les fusionne par consensus de courbure, le pas étant validé par les réplicas ; l'exemple `slm_federated_ex` le démontre sur un petit modèle qui récite ensuite le texte entier.
- *dlib (GGUF)* : on peut désormais écrire un conteneur GGUF (`gguf_writer`, encodage F16/BF16/Q8_0) et y exporter un réseau entraîné (`export_gguf_weights`), puis le recharger dans le moteur d'exécution.
- *dlib (adaptateurs LoRA)* : `runtime_transformer` entraîne des adaptateurs LoRA/DoRA (petites matrices de correction) directement sur un modèle chargé depuis un GGUF, calcule la perte, les fusionne dans les poids et réécrit un GGUF fusionné.
- *dlib (CUDA)* : `tt::gguf_launch_graphs` enregistre une séquence de lancements GPU une fois, puis la rejoue en une seule soumission (utile sous Windows, où chaque lancement coûte cher), et `gguf_matvec_group` accepte les biais des projections Q/K/V, ce qui supprime trois lancements par couche pour les modèles qui en ont.

➜ Cap : l'auteur ferme la boucle entre apprendre (fédéré, LoRA), exporter en GGUF et servir en inférence, tout en rognant l'écart de vitesse GPU avec llama.cpp (161 contre 260 tokens/s mesurés sur qwen2.5 1.5B).

<sub>Commits : [ed97abd](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ed97abdf231d88dcaae2c745896a4d90844b8783) [ed14585](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ed14585006ce1964b373f8cd62249ef03679f3e1)</sub>

## 26 novembre 2026

**Calcul groupé des produits matrice-vecteur sur GPU et fusion de la porte SwiGLU, pour accélérer la génération token par token**
- *dlib (CUDA)* : `tt::gguf_matvec_group()` multiplie jusqu'à trois matrices quantifiées de même format et même largeur par les mêmes données en un seul lancement GPU (typiquement les requêtes, clés et valeurs d'une attention), avec des résultats identiques aux appels séparés.
- *dlib (CUDA)* : `tt::gguf_matvec_swiglu()` calcule en un seul lancement la partie « porte » du bloc feed-forward d'un token (silu(gate·x) × (up·x)), au lieu de deux produits suivis d'une multiplication ; sans CUDA, les fonctions retombent sur les versions existantes.
- *Albireo* : d'après le message de commit (les fichiers du moteur ne figurent pas dans le diff fourni), une couche de modèle dense passerait de 13 à 9 lancements GPU par token, et le choix automatique de l'arithmétique des longs produits serait chronométré sur la plus large matrice d'une couche, avec mémorisation de ce que le modèle ne supporte pas ; une demande de haute qualité de service sous Windows y est aussi décrite.

➜ Cap : l'auteur s'attaque au coût fixe des lancements GPU, qui domine la génération token par token, pour combler son retard sur llama.cpp sur carte graphique.

<sub>Commits : [6bf7f04](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6bf7f04e1629d3ee5c35393041f15657ef365a71)</sub>

## 23 novembre 2026

**Pas de nouveauté fonctionnelle** (correctif de compilation : le code CUDA des blocs GGUF, qui calcule sur carte graphique, se construit désormais avec le compilateur Microsoft sous Windows)

<sub>Commits : [ac9a836](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ac9a836f4ccb24cb341872f3bd45a521a0b814fc)</sub>

## 22 novembre 2026

**Albireo 1.0.28–1.0.29 : le processeur gagne des calculs vectorisés AVX2, la carte graphique traite les longs prompts et les couches Mamba-3 en un seul lancement**

- *dlib (AVX2)* : les activations (tanh, sigmoid, silu, gelu, mish, elu), le softmax et les produits sur poids quantifiés GGUF (formats de poids compressés des modèles) choisissent au démarrage une version écrite pour AVX2 (instructions vectorielles x86), sans exiger ce processeur : sur un cœur, tanh passe de 21,4 à 1,0 ns par valeur et Q4_K de 1,4 à 5,4 milliards de poids/s.
- *dlib (CUDA)* : de nouveaux produits multi-tokens existent (`gguf_gemm` avec trois précisions : simple, TF32 ou demi-précision, et `paged_attention_rows`), ainsi que `add_rms_norm_rows` et `rope_rows` en un seul lancement : un long prompt s'attend désormais sur la carte au lieu de repasser par le processeur.
- *dlib (Mamba-3)* : `mamba3_step` accepte T tokens d'une séquence en un seul appel, en un seul lancement GPU (au lieu de quatre) et sur CPU ; `geodesic_update` est parallélisé par bloc de 256 threads.
- *Albireo (runtime)* : le moteur chronomètre les couches de la carte face au processeur, ne garde sur la carte que les passes plus rapides ; un défaut où la carte reprenait des états périmés d'une séquence calculée par le processeur est corrigé ; `bench_runtime` et `bench_offload` reprennent le protocole de llama-bench (pp512, tg128) pour se comparer à llama.cpp.

➜ Cap : l'auteur cherche la performance de bout en bout, mesurée contre llama.cpp, en répartissant le calcul entre processeur et carte selon les mesures réelles plutôt qu'en supposant que la carte gagne toujours.

<sub>Commits : [7e9a096](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7e9a0963594c9e9e2cc920bca62779636a693321) [2dab890](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2dab89083f52ccd4cc0453547307efe1fb6f8854) [ebc12cd](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ebc12cdb04c36aedf7a94fcae73b212a316fbb04) [446370c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/446370cbbf7fdf3fdd9c5c9ab1be327c924d8300)</sub>

## 21 novembre 2026

**Un décodeur hybride tourne désormais entièrement sur carte CUDA, et la protection des données gagne un type SECRET (mots de passe, clés, jetons)**
- *dlib (outils tensoriels)* : on peut exécuter sur GPU les couches de mélange d'experts (routage, produit par experts choisis, activation ReLU au carré, mélange pondéré) avec les mêmes opérations sur processeur ou CUDA : `expert_routes`, `gguf_matvec_picked`, `squared_relu`, `mix_rows`.
- *Moteur d'inférence (runtime CPU/offload)* : un décodeur hybride (couches Mamba-3, experts, attention) peut être calculé sur la carte, états de séquence compris, avec repli automatique sur le processeur si la carte échoue ou diverge à la vérification ; le pool de threads et les produits de petites matrices sont aussi plus rapides.
- *Pseudalis / anonymiseur (dlib privacy)* : mots de passe, codes PIN, clés d'API, jetons et clés privées sont détectés par leur forme, leur clé, leur libellé ou le contexte, remplacés par un code qui ne révèle ni longueur ni type de caractères, puis restaurables ; les versions de logiciels ne sont plus prises pour des dates.
- *dlib (réseaux de neurones)* : une couche linéaire peut être élargie avec de nouvelles classes de sortie sans perdre ce qu'un modèle déjà entraîné savait (`widen_outputs`), ce qui permet de rajouter une étiquette et de poursuivre l'entraînement.

➜ Cap : l'auteur pousse l'inférence de modèles hybrides entièrement sur GPU avec garde-fous, tout en faisant de l'anonymisation un outil évolutif couvrant aussi les secrets techniques.

<sub>Commits : [aa9ca54](https://github.com/Cydral/Dlib-Transformer-extensions/commit/aa9ca546212d25b19869e1f36462f89a87890771) [af5c811](https://github.com/Cydral/Dlib-Transformer-extensions/commit/af5c8113dd56e7326d71178c7e84555922a5bbbc)</sub>

## 20 novembre 2026

**Génération plus rapide des petits passes (quelques jetons) pour les décodeurs hybrides et les mélanges d'experts, et catalogue filtré selon la version d'Albireo**
- *Moteur CPU (qkernels, runtime)* : plusieurs produits de matrices indépendants d'une même couche sont calculés dans une seule section parallèle du pool de threads (qk_matmul_group, résultats identiques bit à bit), ce qui ramène environ 800 sections par jeton à 260 pour Olala 1.0 mini 7A1B lors de la génération et des passes de moins de 8 jetons.
- *Mélanges d'experts (autres architectures)* : les portes et les premiers produits des experts, puis leurs seconds produits, sont groupés de la même façon ; les prompts longs gardent le calcul expert par expert.
- *Offload (CUDA, code hôte dlib)* : un groupe de produits est accepté par le périphérique quand il laisse tout au processeur sans rien mesurer ; sinon, retour au calcul produit par produit (OpenVINO ne groupe rien, car il mesure chaque produit).
- *Catalogue (Albireo)* : une entrée peut indiquer dans « since » la première version d'Albireo capable de servir son modèle ; une version plus ancienne ne le liste ni ne le télécharge, mais garde le catalogue signé complet pour que la version suivante après une mise à jour le retrouve (Olala 1.0 mini 7A1B : depuis 1.0.26).

➜ Cap : l'auteur réduit le coût de synchronisation des threads pour rendre la génération sur CPU plus fluide avec des modèles à experts, tout en préparant des mises à jour d'Albireo où les modèles du catalogue évoluent plus vite que les versions installées.

<sub>Commits : [7d775a1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7d775a1da6caf29c9cbfe03124c5ced3463d67e5)</sub>

## 19 novembre 2026

**Support d'Olala 1.0 mini (décodeur hybride Mamba-3 / attention différentielle / experts latents) et conversion des poids safetensors en GGUF**
- *dlib (moteur d'exécution, `runtime_transformer`)* : on peut désormais charger et faire tourner un modèle hybride de la famille olala depuis un fichier GGUF, token par token (couches Mamba-3 à états persistants, attention différentielle à clés/valeurs en produits tensoriels, experts dans un espace latent, mises à jour « géodésiques » du flux résiduel). Limites : le contexte ne glisse pas (`step()` lève une erreur quand la capacité est atteinte), pas de sauvegarde en archive, pas d'import dans le réseau gabarit.
- *dlib (tensor_tools, CPU et CUDA)* : deux nouvelles opérations, `geodesic_update` (rotation de l'état caché sur sa sphère vers la sortie d'un bloc) et `mamba3_step` (un pas de couche Mamba-3 multi-entrées/sorties), avec noyaux GPU vérifiés contre le CPU dans les tests.
- *dlib (GGUF et gabarits de chat)* : reconnaissance de l'architecture olala et de sa géométrie, nom lisible du format de quantification d'un fichier (`gguf_quantization_name`), et nouveau gabarit de chat « channels » (tours ChatML à canaux nommés, instructions lues dans le gabarit du modèle, réponse extraite du canal final).
- *slm_safetensors_to_gguf.py (outil autonome, numpy seul)* : on peut télécharger un checkpoint depuis Hugging Face (reprise, vérification SHA-256), le convertir en GGUF (f32, f16, bf16, q8_0, q6_k, q5_k_m, q4_k_m), puis vérifier, inspecter et comparer les fichiers ; les tenseurs que le format arrondirait à zéro sont gardés en BF16, et les variantes affinées (summarise, translate) sont gérées.

➜ Cap : l'auteur ouvre son moteur d'inférence aux architectures hybrides non-Transformer et fournit toute la chaîne, des poids ouverts au GGUF vérifié puis à l'exécution, pour pouvoir suivre rapidement les modèles publiés.

<sub>Commits : [966c178](https://github.com/Cydral/Dlib-Transformer-extensions/commit/966c1789dd006aa68d8f78b777898264d59ca2f9)</sub>

## 18 novembre 2026

**Albireo 1.0.25 : modèles et mises à jour servis depuis un seul endroit, et briques d'ingénierie pour décodeurs hybrides (Mamba-3, attention différentielle)**
- *Albireo (service)* : les modèles se téléchargent uniquement depuis le hub Hugging Face, avec trois essais par segment, reprise des octets déjà reçus, et un arrêt explicite (« download_unavailable ») si une adresse ne publie plus son fichier, expliqué dans cinq langues.
- *Albireo (distribution)* : le catalogue signé, le flux de mises à jour et l'installateur sont lus dans un seul dossier du site de Cydral Technology, sans compte ni mot de passe ; les versions jusqu'à 1.0.24 doivent être mises à jour une fois à la main.
- *Albireo (catalogue)* : DeepSeek-R1 Distill Llama 8B rejoint le catalogue de modèles.
- *Moteur (Mamba-3, Tensor Product Attention, attention différentielle)* : le moteur sait désormais calculer la récurrence d'une couche Mamba-3 (avec un état copiable comme instantané d'une séquence), construire les requêtes/clés/valeurs factorisées de Tensor Product Attention et combiner les deux cartes de l'attention différentielle, le tout validé par des résultats de référence (210 tableaux) ; ces briques ne sont pas encore branchées au runtime.

➜ Cap : l'auteur verrouille la distribution (source unique, signée, sur son propre site) tout en préparant le moteur à accueillir des modèles hybrides au-delà des transformeurs classiques.

<sub>Commits : [e1a7f58](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e1a7f588802892ab10e44899df00ec35dcacfb68) [5fe0596](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5fe05967463a8afb481ba20fc8156ef6334555ec)</sub>

## 17 novembre 2026

**Détection des données personnelles : colonnes étiquetées, étiquettes de champ suivantes et lieu de naissance multilingue**
- *dlib/privacy (pii_detector)* : dans un tableau, l'intitulé d'une colonne de noms ou de lieux (« Prénom », « Ville ») prime désormais sur la lecture d'une ligne entière : « Sophie » après un numéro reste une personne, « Angers » sous « Ville » reste un lieu et non une adresse.
- *dlib/privacy (pii_detector)* : les mots qui ouvrent l'étiquette du champ suivant (« Née le : », « Geboren am: », « DOB: ») ne sont plus avalés dans le nom qui précède, quelle que soit la lecture d'un reconnaisseur externe.
- *dlib/privacy (lexiques)* : « born on » (date) et « born in » (lieu) rejoignent les étiquettes connues ; après une date de naissance (« Nato il: », « Nata il: », « Née le : »), un « à : » ou « a: » sur la ligne suivante ou après une tabulation est reconnu comme lieu de naissance (« a: Peschici »), et non comme destinataire.

➜ Cap : le projet affine sa pseudonymisation de documents structurés (tableaux, fiches, formulaires) et élargit sa couverture multilingue (français, italien, allemand, anglais), en rendant la détection plus fiable face aux erreurs des reconnaisseurs appris.

<sub>Commits : [f4b08f9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f4b08f942a52609d9844420fe129379c4f1d0376) [d653a76](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d653a7601e112960296e2af7e8d08bc1edb83ed2) [9a46c6f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/9a46c6f1ef64026051b07ec096dd9981d9071c8f) [cb26700](https://github.com/Cydral/Dlib-Transformer-extensions/commit/cb2670093daebb3483e2a9a54ce9a40bc9a7e084)</sub>

## 16 novembre 2026

**Réglage automatique du tagger de données personnelles et reconnaissance des étiquettes de colonnes en camelCase**
- *slm_document_anonymizer_ex (commande tune-tagger)* : on peut lancer une recherche automatique (via dlib::find_max_global()) du C, de la pénalité sur les entités manquées et de la taille du hachage des traits du tagger SVM (le modèle qui étiquette les mots). Chaque essai est noté sur un jeu de développement, seul et dans le détecteur complet, et l'outil affiche la ligne train-tagger optimale ; un journal --log permet de reprendre une recherche interrompue.
- *slm_document_anonymizer_ex (train-tagger)* : de nouvelles options --loss, --bits et --epsilon permettent de régler la pénalité sur les entités, la taille du hachage et la tolérance d'arrêt de l'entraînement.
- *dlib/privacy (pii_detector)* : les en-têtes de CSV, tableaux ou feuilles et les clés d'enregistrements écrits en camelCase ou en un seul mot (FirstName, DateOfBirth, ZIPCode, firstname) sont désormais compris comme first_name, et leurs colonnes sont typées (personne, date, lieu, téléphone, identifiant…).
- *dlib/privacy (pii_detector)* : quand un nom reconnu est en partie pris par une autre valeur (ex. « Venturi » vu comme ville ailleurs), ses autres mots restent remplacés s'ils ne sont pas tous des mots courants, si bien qu'un prénom ne reste plus lisible à côté d'un nom de famille lu comme ville.

➜ Cap : l'auteur passe d'un réglage manuel à un réglage mesuré et reproductible des modèles appris, tout en renforçant la fiabilité de l'anonymisation sur des données tabulaires réelles.

<sub>Commits : [7935358](https://github.com/Cydral/Dlib-Transformer-extensions/commit/79353583137a1935daf06e23889ce91d35114bdc)</sub>

## 15 novembre 2026

**Pas de nouveauté fonctionnelle** : correctif interne sous Windows dans le backend NPU de dlib. Les variables d'environnement (dont le dossier de cache) sont désormais lues directement dans le bloc de variables du processus, plutôt que dans la copie propre à chaque runtime C.

<sub>Commits : [810e816](https://github.com/Cydral/Dlib-Transformer-extensions/commit/810e8164f882a9489e6f4aa08318b1355df2680f) [c5b6a63](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c5b6a63e279a005b5a87f626e6575bcb093a7e96) [dd858d5](https://github.com/Cydral/Dlib-Transformer-extensions/commit/dd858d52d06252c95db56e9b6c524b680139a7a9) [bf34240](https://github.com/Cydral/Dlib-Transformer-extensions/commit/bf34240dddcb5bf2118bd963bf80463f2e4456c1) [37c6304](https://github.com/Cydral/Dlib-Transformer-extensions/commit/37c63045dd8644b532fb09b05a36b774f04cb5eb) [3bea372](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3bea3728ff784ba047c3ef4d0c296c1e3ea902b1)</sub>

## 13 novembre 2026

**Moteur Albireo : copies de poids stabilisées sur carte saturée, graphe OpenVINO complet et lecture plus rapide des quantifications K sur GPU**
- *Albireo (moteur GPU, tensor_backend)* : après un manque de mémoire sur la carte, les copies de poids restent plafonnées à ce qui a tenu, et ce plafond remonte seul quand la carte montre durablement de la marge, ce qui évite de recopier sans cesse les mêmes ~1,1 Go (cas mesuré : Mistral Small 3.2 24B sur 12 Go, 184 reprises sur un prompt de 6 888 tokens, 2,5 tokens/s).
- *Albireo (moteur OpenVINO)* : un modèle dense (llama, mistral, qwen, granite, phi3, y compris embeddings) tourne désormais comme un seul graphe OpenVINO, sur processeur ou carte graphique, avec réglage `graph` (auto, on, off), poids compressés en 4 ou 8 bits et cache mémoire-mappé pour ne garder les poids qu'une fois.
- *dlib (CUDA, GGUF)* : les produits matrice-vecteur pour les formats Q4_K et Q6_K utilisent un nouveau noyau où les 32 threads d'un warp (groupe de threads GPU) lisent les blocs de poids en accès contigus, avec un résultat identique quel que soit le nombre de tokens traités ensemble.
- *Albireo (statistiques et doc)* : les statistiques du périphérique exposent le plafond des copies (`card_cap_bytes`), documenté dans le README et l'API OpenAPI.
➜ Cap : l'auteur vise à faire tourner de gros modèles quantifiés de façon fluide sur du matériel modeste (portables à 12 Go, processeurs Intel), en traquant les ralentissements mémoire et en unifiant l'exécution via OpenVINO.

<sub>Commits : [b9c7ab2](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b9c7ab223bd121219e72fa455860e5e46f1694b2) [2b792c7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2b792c793a20913f2960ab87e9a22a796985a79a) [17853cc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/17853ccd3cf5856b95b8a229964a910fd162d1c3) [53ddfe4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/53ddfe400936a99f24d8d57e777d95f2aa6e30ff)</sub>

## 12 novembre 2026

**Covariance de vecteurs à oubli exponentiel dans dlib, moteur Albireo qui gère la mémoire de la carte graphique, modèle d'arrière-plan par défaut**
- *dlib (statistics)* : nouvelle classe `running_covariance_decayed` qui calcule en continu la moyenne, la covariance et la corrélation d'un flux de vecteurs en donnant moins de poids aux anciennes données (demi-vie réglable), avec sérialisation et résultats exactement symétriques.
- *Albireo (moteur)* : les copies de poids sur la carte graphique restent dans la mémoire réellement libre : le moteur relit cette mémoire toutes les 0,25 s, retire des copies si elle manque et les remet quand elle revient, ce qui évite de forcer le calcul sur le processeur (0,5 à 0,8 jeton/s observés sur un modèle 24B avec 12 Go).
- *Albireo (moteur)* : sous Windows, le garde des clés et valeurs compte les copies présentes sur la carte comme de la place disponible, ce qui évite de refuser un long prompt (6 000 jetons refusés à 4 096 positions auparavant).
- *Albireo (service)* : sans les modèles de l'installateur complet, le modèle de langage par défaut du catalogue, une fois installé, sert de modèle intégré pour les tâches de fond (titres, résumés, mémoire, descriptions d'images), et reste chargé.

➜ Cap : l'auteur rend l'exécution de gros modèles locaux robuste sur des cartes graphiques modestes et des installations allégées, tout en enrichissant dlib d'outils statistiques en flux continu.

<sub>Commits : [e7e7871](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e7e7871f22852247c7c56376538eac7db3142658) [ea411fb](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ea411fb85234c006f33eb155d01e596b8fdd830f) [322dc8f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/322dc8fe3f16ae57cce9bf706f301ef7da1e9db9) [a0abd20](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a0abd20dc76f6848f28e14117b7744b0fe641d2e)</sub>

## 11 novembre 2026

**Albireo 1.0.14 à 1.0.17, Pseudalis 1.0.11 : Mistral Small 3.2 et tool calls plus robustes, fenêtre de discussion au contexte du modèle, agent anti-boucle, anonymisation plus fine**

- *Albireo (moteur et catalogue)* : on peut installer Mistral Small 3.2 24B ; les appels d'outils de Mistral et Granite sont lus jusqu'au bout, même quand le code des arguments contient des guillemets non échappés ou des accolades ; Qwen3-VL 4B Instruct devient le modèle livré par défaut.
- *Albireo (GPU)* : les biais, les produits matrice-vecteur sur plusieurs tokens et l'attention répartie sur la carte tournent sans les moteurs précompilés de cuDNN (les couches de Qwen2.5 ne retombent plus sur le processeur), avec une lecture des poids plus rapide pour 2 à 8 tokens à la fois ; la garde mémoire des clés/valeurs ne compte plus les poids que la carte calcule, ce qui évite un faux « ne tient pas en mémoire » sur Mistral 24B.
- *Albireo (application web)* : la fenêtre d'une discussion prend tout le contexte du modèle, avec une barre de contexte et un résumé automatique des échanges anciens au-delà de la moitié ; les boutons Agent, Web et raisonnement profond suivent les capacités vérifiées de chaque modèle (Qwen2.5 Coder perd les outils) ; l'agent s'arrête s'il répète ses recherches et répond avec ce qu'il a ; tout effacer réinitialise aussi mémoire, nom et instructions globales.
- *Pseudalis (anonymisation)* : détection de numéros de médecins (LANR, BSNR, GMC, ordres), sécu espagnole, numéro NHS, fin de validité de carte (07/29), nationalités en italien, espagnol et allemand, et colonnes de sexe, de noms ou de villes déduites dans les CSV sans en-tête, avec moins de faux positifs sur le code et les chiffres.

➜ Cap : fiabiliser l'usage local de modèles de petite taille (outils, mémoire, contexte long) en validant chaque modèle un par un plutôt qu'en supposant ses capacités.

<sub>Commits : [2f67de2](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2f67de2537e690bb5b3f08012f7a7207f0b788e6) [325ad43](https://github.com/Cydral/Dlib-Transformer-extensions/commit/325ad43c105d389d121a83e70c126034f35ee587) [1a77523](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1a77523fa48a818e39e352fde26502dc140af932) [5a368fe](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5a368fef6ca41c79816867a22307dc55177113c8) [1a7f12a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1a7f12aaa2137a6373dca1d39f9a5bc82ed5f6bc) [40bd030](https://github.com/Cydral/Dlib-Transformer-extensions/commit/40bd03026e0bc235dde40b5bc21a6f38cf86c456) [05ec1d9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/05ec1d9ac3d480dabc1c228e54397853a4cd9ba5) [320ae18](https://github.com/Cydral/Dlib-Transformer-extensions/commit/320ae18f123db21ddab7a2d50a7ac669625a14c4) [5cdbb75](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5cdbb7518605d49d98aadf8a59fffd8b6989b24a) [781f550](https://github.com/Cydral/Dlib-Transformer-extensions/commit/781f550093e0ad7f1dfad2d20bf56970eb7fdba2) [ebda431](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ebda431fefa35f0af891d96fdba1bf3c62490e21)</sub>

## 10 novembre 2026

**Colonnes imposées dans les CSV, adresses IP IPv4/IPv6 mélangées et encodage Windows-1252 restitué à l'anonymisation de documents; prompts en entiers 8 bits et décodage spéculatif dans le moteur**
- *dlib (privacy, document_anonymizer)* : on peut nommer des colonnes de fichiers délimités (CSV, TSV) dont toutes les valeurs sont des données personnelles d'un type donné (nom, e-mail, identifiant, etc.) ; elles sont remplacées entières par un substitut, sans détection, même sous un titre, après une ligne `sep=;` d'Excel, ou dans un fichier à une seule colonne, et un texte sans extension CSV est lu comme tel si son en-tête et les deux lignes suivantes ont le même nombre de séparateurs.
- *dlib (pii_detector)* : `learn_value()` enregistre une valeur de type connu sans la lire, si bien que les autres cellules du fichier (un commentaire citant un client) la masquent aussi ; une cellule sans guillemets garde ses guillemets littéraux, et l'étiquette à gauche d'une cellule ne type plus un nom d'en-tête.
- *dlib (colonnes IP)* : une colonne de type IP accepte IPv4 et IPv6 mélangées ; chaque adresse reçoit le substitut de sa forme en gardant préfixe, crochets, port ou zone, et une écriture non canonique reçoit un code opaque pour la valeur entière, restituée à l'identique ; IPV4 et IPV6 sont refusés comme types de colonne (v1.0.10), seul IP existant.
- *dlib (encodage)* : le rapport indique l'encodage du fichier d'origine (`encoding`), et `set_ascii_windows_1252()` permet de restituer en Windows-1252 un CSV devenu ASCII pur après protection, au lieu de UTF-8.
- *engine (qkernels, sampler)* : les prompts de 8 tokens ou plus se calculent en entiers 8 bits pour les poids Q4_0, Q4_K, Q5_K, Q6_K (et Q8_0 avec VNNI), soit 230 contre 126 tokens/s sur Qwen3 0.6B avec AVX-VNNI ; le moteur propose aussi des brouillons de 0 à 6 tokens (4 par défaut) tirés des répétitions du contexte, vérifiés par échantillonnage spéculatif, pour écrire plusieurs tokens par étape. Le diff du moteur étant tronqué, la vérification et l'intégration complètes ne sont pas visibles.
➜ Cap : l'auteur rend l'anonymisation de fichiers structurés déterministe et réversible pour des exports de bases réels, et accélère en parallèle l'inférence CPU (prompts, décodage spéculatif).

<sub>Commits : [b2d9bf4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b2d9bf4a5effb3c0bbdf0f8f206aeabb9fbc76f1) [6d0115b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6d0115b19b4e21a820b4ccc24c497136069f02e4) [66646ac](https://github.com/Cydral/Dlib-Transformer-extensions/commit/66646ac29d9f0cdab11b123910712e4e5c6bb252) [d94702f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d94702f1ad3874034ad3d9a2de610d6be134adf7) [1c9318d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1c9318d5441c3d88abdd6d2d1fdeb643d597d0d0) [afa56f7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/afa56f764d1cffb011b7344b68eeb1902aef45af) [5408cbc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5408cbc6cdc015db9fadd675f142e5a4bd87368b) [686226f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/686226f631850ba3c199343634affa4dd13d0a02)</sub>

## 9 novembre 2026

**Attention paginée sur GPU pour la génération, et mémoire clés/valeurs rangée en pages (demi-précision ou 8 bits)**
- *dlib (tt::paged_kv_store, paged_kv_gather, paged_attention)* : on peut désormais stocker les clés et valeurs d'un décodeur dans des pages (blocs de positions consécutives), en demi-précision ou en entiers 8 bits (clés tournées pour mieux encaisser les valeurs extrêmes), puis calculer l'attention directement dessus, sur CPU ou CUDA, pour des têtes de 32 à 256 valeurs et plusieurs têtes de requête par tête de clé/valeur.
- *dlib (tt::rope_rows)* : nouvelle opération qui applique les positions rotatives (RoPE, encodage de position par rotation de paires de valeurs) à des lignes, en paires de type NeoX ou adjacentes, sur CPU et GPU.
- *dlib (CUDA)* : lors d'une génération d'une seule réponse, l'attention découpe les positions en tranches fusionnées ensuite, pour que la carte ne reste pas à moitié inactive ; les lancements de silu_multiply et rope_rows évitent aussi un calcul d'occupation payé à chaque couche.
- *dlib (détecteur de données personnelles)* : la précédence des canaux est précisée selon le code (motifs utilisateur et scanners validés d'abord, termes utilisateur au rang des valeurs de leur type), et les tests vérifient les clés de contrôle des cartes bancaires et des numéros de sécurité sociale, Corse comprise.
➜ Cap : l'auteur déporte toute la mémoire d'attention de la génération sur la carte graphique, avec un cache compressé en 8 bits, pour faire tourner des modèles plus longtemps sans repasser par le processeur.

<sub>Commits : [61da899](https://github.com/Cydral/Dlib-Transformer-extensions/commit/61da8998b90ecc17c887b54aba3c191b25582328) [725b9e9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/725b9e9f47b937563feb6dc35e6d1ce6cc139ba1) [ca9b33d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ca9b33dad84901e1498de027784d6f28713b8c17) [a939cfc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a939cfcea3cf81bb1ded2e10a727904b0a5ae3b4)</sub>

## 8 novembre 2026

**Moyenne glissante des poids pour l'entraînement des modèles de raisonnement, protection de documents sans balises, et contexte mémoire adapté pour le moteur d'inférence**
- *dlib (dnn)* : `visit_learnable_parameters()` parcourt tous les poids d'un réseau, y compris ceux des sous-réseaux internes (modules hrm, experts moe, etc.), et `parameter_average` en garde une moyenne exponentielle (une moyenne qui lisse les derniers pas d'entraînement), échangeable avec le réseau le temps d'une mesure et sérialisable.
- *exemples slm_hrm_sudoku / slm_hrm_arc_puzzle* : les mesures et les modèles sauvegardés lisent désormais cette moyenne (`--ema`, 0.999 par défaut, adaptée à la taille du lot), ce qui limite l'effondrement tardif sur petit jeu de données ; `--patience N` arrête l'entraînement sans meilleur taux, et l'ancien point de reprise n'est plus lisible.
- *dlib (privacy) / Pseudalis* : les documents (texte, Office, PDF) peuvent être protégés en écrivant des valeurs de remplacement à la place des balises (`set_untagged_text`), restaurées via un résolveur ; à la restauration sans l'original, les textes écrits à la place des images sont retirés (`set_picture_text_finder`) et comptés dans le rapport.
- *dlib (privacy) / détection* : les documents techniques sont mieux lus — versions de logiciels non prises pour des dates, produits, ports et références laissés intacts, domaines des e-mails signalés comme adresses web, ligatures PDF reconstituées.
- *Albireo* : le cache des clés et valeurs peut être stocké sur 8 bits (réglage `kv_type`), avec un contexte calé sur l'entraînement du modèle et borné par la mémoire disponible, et l'attention est répartie entre les threads pour la génération d'une seule réponse.

➜ Cap : l'auteur rend les entraînements sur petits jeux plus stables et rend son moteur local plus sobre en mémoire, tout en ancrant la protection de données dans l'usage réel (documents techniques, restauration sans original).

<sub>Commits : [75d4376](https://github.com/Cydral/Dlib-Transformer-extensions/commit/75d437663315168dfeec875a7821c67dfeea2f24) [0bf2814](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0bf281479a3645a9c6db9370a6ab99e6b958a902) [5c2d401](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5c2d401fda50058cff7aef12fb59a3ab2a89d977) [0503bcb](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0503bcb24783bc9fa597b13d3b3b93ab2e5ca5fd) [6e24fac](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6e24fac87c70489b321936788bab95a8a25a279e) [12f383f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/12f383f4d2c52893372a7c541c8bcf2ec161cf0d) [76188fb](https://github.com/Cydral/Dlib-Transformer-extensions/commit/76188fbf152802db149f8bbdd7a8e430c62620eb) [3cf725e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3cf725e5e195ef405a748f4b03f9399982b8d5fc) [fccf819](https://github.com/Cydral/Dlib-Transformer-extensions/commit/fccf819b05acaff503a11dae648649402b3ad669) [184ea00](https://github.com/Cydral/Dlib-Transformer-extensions/commit/184ea009370a2cd547bbd65d3f518279de2e2671)</sub>

## 6 novembre 2026

**Les modèles qui raisonnent avant de répondre sont bornés et protégés des boucles, la détection de données personnelles ignore les mots génériques, et un compresseur de texte est mesuré sur enwik9**
- *Albireo (moteur et formats de chat)* : un modèle « Thinking » (Qwen3, Qwen3-VL, Foundation-Sec-8B-Reasoning) peut répondre directement sans raisonner, ou avec un budget de raisonnement en tokens (`reasoning_budget`), le moteur écrivant lui-même la fin du raisonnement ; un raisonnement ou une réponse qui tourne en boucle est coupé (fin de réponse signalée « repetition »).
- *Albireo (échantillonnage et modèles)* : sans réglage de la requête, chaque famille de modèles reçoit les paramètres de génération conseillés par ses auteurs (température, top-p, top-k, pénalités) ; Foundation-Sec 1.1 8B et CyberSecQwen-4B sont pris en charge avec leurs gabarits de dialogue, et Qwen3-VL-30B-A3B-Thinking remplace Qwen3 8B et 30B A3B au catalogue.
- *Albireo (interface web)* : raisonnement profond, agent et accès web repartent désactivés dans chaque nouvelle discussion, qui garde ses propres réglages ; l'agent et le web dépendent du raisonnement profond pour les modèles qui raisonnent.
- *Albireo (couches sur carte)* : avant de lancer les couches d'un modèle sur la carte, un test supplémentaire sur 64 tokens vérifie les produits par tuiles, en plus du test sur 8 tokens.
- *Pseudalis (anonymisation, dlib)* : le détecteur laisse lisibles les mots génériques (rôles, produits, acronymes techniques, vocabulaire d'appels d'offres), ignore les identifiants de vulnérabilités publiques (CVE…), retrouve en majuscules l'acronyme qu'une organisation définit entre parenthèses, et rattache un nom lié à une personne par « et » même quand le modèle n'est que faiblement sûr ; l'application affiche en plus le texte protégé coloré par type de valeur.
- *Compresseur de tokens (exemples)* : mesure sur enwik9, 117 169 624 octets d'archive (0,937 bit par octet), restitués à l'octet près par un décompresseur de 7 Mo, environ 25 h dans chaque sens sur un seul cœur.

➜ Cap : l'auteur fiabilise l'exécution locale de modèles à raisonnement (budget, boucles, réglages fidèles aux auteurs) et affine l'anonymisation de documents professionnels multilingues, tout en chiffrant un compresseur par prédiction.

<sub>Commits : [6eceac7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6eceac7c7f0a40c2e02a5e5e0c812d5c866061e2) [d37150a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d37150a1aa337ee69805368cc2b6d6649ba08493) [c5cb00e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c5cb00e2a4a3caf2d556e3c0922d6542de3c0970) [3fdb96f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3fdb96f817635aa92f3a080beb2f47aa7177bb20) [4f433b7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4f433b7fee6cad8a81e0814e285e47b8a16f13a5) [f0f9f91](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f0f9f917f132129dfe6f543308410f7fa4e433e8) [8743fcd](https://github.com/Cydral/Dlib-Transformer-extensions/commit/8743fcd90874f9e503a43ed4350fb6b0bb55e15b)</sub>

## 5 novembre 2026

**Opérations sur poids quantifiés GGUF dans dlib (GPU ou CPU), et termes imposés dans le détecteur d'anonymisation**
- *dlib (tt::gguf_matvec, tt::gguf_dequantize)* : on peut multiplier des activations directement par une matrice de poids restée dans son format GGUF compressé (F32, F16, BF16, Q4/Q5/Q8, IQ4_NL, Q4_K, Q5_K, Q6_K), sur carte CUDA ou processeur, ou la convertir en flottants pour cuBLAS.
- *dlib (tt::rms_norm_rows, tt::silu_multiply)* : on dispose des briques d'une couche de décodeur (normalisation RMS, porte SwiGLU), donc d'une passe avant sur GPU sans quitter dlib.
- *pii_detector (dlib/privacy)* : on peut imposer une liste de termes (nom de projet, de contrat, de client) toujours remplacés par leur type avant toute autre détection, avec option de casse et d'accents, via l'option --terms de l'exemple d'anonymiseur.
- *pii_detector (dlib/privacy)* : les noms reliés par « et / and / y / e » ou « & » sont mieux gérés : deux organisations ou personnes accolées restent deux valeurs, et un nom coordonné (« Clifford & Chance », « Dupont et Martin ») est complété ou rattaché correctement.

➜ Cap : l'auteur rapproche l'exécution de modèles quantifiés au plus près du GPU (poids gardés compressés, couches entières sur la carte) tout en affinant la précision et le contrôle de l'anonymisation multilingue.

<sub>Commits : [be7fb7e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/be7fb7eb59c8f037ce6bb2de15076e7c404dc96c) [dda6f44](https://github.com/Cydral/Dlib-Transformer-extensions/commit/dda6f444ed70f8e1bb82a99280d410efda1325fa) [b6cc186](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b6cc186f3fcb52cec6ad50ea8ca9306ba5e5f3e4) [692152a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/692152a74aa3fc87eb01d2e97a794a1c5763b2fc) [18b54ed](https://github.com/Cydral/Dlib-Transformer-extensions/commit/18b54ed510a3e4b040ec28dc510620abd1552cb6) [ddfa30c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ddfa30c65aaf075a5de159195fa36c10a96b43df)</sub>

## 4 novembre 2026

**Détection des données personnelles étendue à l'italien, l'espagnol et l'allemand, en plus du français et de l'anglais**
- *Pseudalis (détecteur de données personnelles)* : on peut désormais repérer, dans des textes italiens, espagnols et allemands, les dates ("3 aprile 2024", "5 de mayo de 2024", "12. März 2024"), civilités (Sig.ra, Sra., Herrn), téléphones, plaques d'immatriculation, références de dossier et numéros de TVA vérifiés par clé de contrôle (partita IVA, CIF, USt-IdNr.).
- *Pseudalis (pseudonymisation)* : les dates de ces langues sont pseudonymisées puis restaurées à l'identique, car leur format (point, « de », « 1° ») est conservé dans la balise, de façon compatible avec les anciennes balises françaises et anglaises.
- *Pseudalis (détecteur de données personnelles)* : moins de faux positifs : les lois et sigles en majuscules (RGPD, DSGVO, ISO 27001), régions, formules de politesse et mots courants ne sont plus pris pour des personnes ou des lieux ; en revanche, les profils de réseaux sociaux sans « https:// » (« linkedin.com/in/… »), les formes juridiques à points (S.r.l., S.A.), l'étage et la porte d'une adresse espagnole et les services publics allemands avec leur ville sont reconnus.
- *Générateur de données synthétiques et exemple d'anonymiseur de documents* : le générateur produit par défaut des données d'entraînement dans les cinq langues, à parts égales, avec un découpage par langue possible ; les modèles d'étiquetage compilés dans l'exemple sont réentraînés dessus (100 000 exemples).

➜ Cap : l'auteur transforme un anonymiseur centré sur le français et l'anglais en outil européen multilingue, où les règles, les contrôles de validité et les modèles appris progressent ensemble langue par langue.

<sub>Commits : [44b1031](https://github.com/Cydral/Dlib-Transformer-extensions/commit/44b10310fc987140a6bdd0efca8e6b154a8bca76) [86788a5](https://github.com/Cydral/Dlib-Transformer-extensions/commit/86788a5260967edbf00818b415bb6d0e4f5115bc)</sub>

## 3 novembre 2026

**Pseudalis anonymise désormais aussi les noms de fichiers et les propriétés des documents, avec restauration, et Albireo choisit mieux son moteur de calcul**

- *Bibliothèque privacy (dlib)* : on peut remplacer noms de fichiers et valeurs sensibles par des substituts lisibles, sans balise visible (« Contrat Jean Dupont » devient « Contrat » suivi d'un faux nom, les dates sont décalées dans leur format), puis les restaurer grâce à une table de correspondance fournie par l'appelant (pseudonymizer::substitute, find_substitutes, anonymize_name/restore_name).
- *Documents Word/Excel/PowerPoint* : les propriétés (titre, auteur, société, etc.) sont anonymisées par substituts au lieu d'être laissées de côté ou balisées, et remises à l'identique à la restauration ; le rapport liste chaque substitut et sa balise.
- *PDF* : le titre, l'auteur, le sujet, les mots-clés et le créateur sont désormais lus, anonymisés et restaurés, alors qu'ils étaient auparavant supprimés (le PDF réécrit peut écrire un dictionnaire d'informations en UTF-16).
- *Albireo / Pseudalis (hors diff de code)* : d'après les messages de commit seulement, le moteur choisit automatiquement l'accélérateur (carte NVIDIA, NPU/GPU Intel), mesure les moteurs quand le service est inactif, retombe sur les sources officielles si l'espace de publication échoue, et gère Foundation-Sec 8B Reasoning ; Pseudalis remplace WinFsp par deux lecteurs sans pilote et traite des dossiers entiers, des fichiers texte de toute extension, et publie via GitHub.

➜ Cap : rendre la protection des données personnelles complète et réversible jusque dans les métadonnées et les noms de fichiers, tout en fiabilisant le déploiement local des modèles.

<sub>Commits : [d93f497](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d93f497283494ad2d61933c02afa3e5e716388d4) [d2590fc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d2590fc26b7af3cc6f8daa20e1310d3081a96fcc) [a1076dd](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a1076ddcf23d422b13059884f4b5b465ea5c8f3a) [4b68994](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4b68994b1e27ef01f86767713eda58d1a52afb8b) [5ed6b9a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5ed6b9ab2e64ceb7a6e3e4618e4b764ace9bd4f0) [314c498](https://github.com/Cydral/Dlib-Transformer-extensions/commit/314c498cde82c6998eda6c0e2f06861c5cc005c8) [20e40ad](https://github.com/Cydral/Dlib-Transformer-extensions/commit/20e40adfd30e4ab666a9152209880586a8791f1f) [22b0b29](https://github.com/Cydral/Dlib-Transformer-extensions/commit/22b0b291a3dd49b61cf43a5555116f1fea6f7166) [62b7c83](https://github.com/Cydral/Dlib-Transformer-extensions/commit/62b7c83f889033a37b761de900d80fb93c206633)</sub>

## 2 novembre 2026

**Anonymisation de PDF avec mise en page conservée, description des images, détection par la CPU et nouveau service Pseudalis**

- *Dlib (documents/privacy)* : un PDF anonymisé garde désormais ses pages (graphiques, tableaux, couleurs), le texte est redessiné en place avec des polices standard et les images deviennent des cases grises ; un « descripteur » d'images fourni par l'appelant peut y écrire un texte, aussi dans Word et PowerPoint, et l'option `--pdf-text-only` garde l'ancien mode texte seul.
- *Dlib (privacy)* : la détection d'informations personnelles lit les textes longs par morceaux, gère plusieurs appelants simultanés sur le modèle de spans, reconnaît les adresses coupées dans les cellules de tableaux et les prénoms lus à tort comme villes, et un module `pii_recognizers` réunit le chargement des modèles (tiny ou small) et leur combinaison avec l'étiqueteur.
- *Dlib (simd)* : `get_cpu_features()` détecte les extensions du processeur (SSE à AVX-512, VNNI, NEON), avec `DLIB_DISABLE_CPU_FEATURES` pour tester chaque chemin de code sur une même machine.
- *slm_tok_predictive_compressor_ex* : le compresseur choisit ses noyaux grâce à cette détection et gagne des noyaux AVX2 (produits d'octets pour poids ≤ 63, softmax, portes, normalisations), sans changer le format des archives.

➜ Cap : l'auteur transforme sa bibliothèque d'anonymisation en outil de protection de documents réels, avec fidélité visuelle, robustesse mémoire et service Windows, tout en optimisant le calcul portable sur le processeur.

Note : les commits mentionnent aussi des changements sur Albireo (téléchargements par lien public, recherche web Brave puis Wikipedia seule, brouillons, 100 étapes en mode agent) et sur Pseudalis, mais leur code ne figure pas dans le diff visible, donc je ne les détaille pas.

<sub>Commits : [9566ec3](https://github.com/Cydral/Dlib-Transformer-extensions/commit/9566ec3db35a581a4499790b06fea86806a4fb0e) [a4ab2a8](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a4ab2a8a90e5a236d18f0247ba8a338bbc3314e7) [1322db3](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1322db334f7473fc703a91b3fb849ae50ca57db0) [ad8a5af](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ad8a5af95baa189bb8791f57abcfb6ca966bb70c) [fced2ff](https://github.com/Cydral/Dlib-Transformer-extensions/commit/fced2fff8f31bca492cb389f9b57932987b6df96) [48391a9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/48391a91172be0c41aaa01dbc2885b65783a681d)</sub>

## 1er novembre 2026

**Lecture d'images, lecture à voix haute des réponses, recherche web, et un compresseur de texte bien plus fort**
- *Albireo (moteur et catalogue)* : les modèles peuvent désormais lire des images (PNG/JPEG) avec Qwen3-VL, EuroVLM (LLaVA-NeXT) et les modèles de la famille Pixtral (Ministral 3, Devstral Small 2) via leur fichier « projecteur » (la partie qui transforme l'image en jetons) ; le catalogue passe à 20 modèles signés, avec Qwen3-VL-4B-Thinking par défaut.
- *Albireo (formats de chat)* : nouveaux formats pour Granite 4.2, Phi-4-mini, EuroLLM et Foundation-Sec, et un modèle « toujours raisonneur » peut répondre sans raisonner quand on le demande.
- *Albireo (voix et web)* : un bouton lit chaque réponse à voix haute en six langues (synthétiseur SVOX Pico, isolé dans un programme sans privilèges) ; un bouton Web laisse le modèle chercher (Wikipédia, Brave, SearXNG) et lire des pages publiques, avec des garde-fous contre l'accès au réseau local.
- *Albireo (interface et installation)* : une réponse continue pendant qu'on consulte une autre discussion, les longues discussions sont résumées plus tôt, les téléchargements passent d'abord par un lien public pCloud, et l'installateur complet trop gros pour Windows (4 Gio) place ses modèles dans un fichier à côté.
- *dlib (lecteur GGUF, tokenizer, CUDA)* : les fichiers de modèle de plus de 2 Gio se chargent sous Windows, les fichiers GGUF endommagés ou truqués sont refusés (valeurs hors bornes, doublons), le tokenizer gère le pré-découpage GPT-4o, et le moteur CUDA compile sous Windows avec un stockage étendu qui gère les chemins Unicode et les volumes FAT.
- *dlib (compresseur de texte)* : le compresseur à jetons mélange 107 modèles de contexte avec un réseau de huit blocs et regroupe les pages d'un dump wiki par catégorie ; l'entraînement se fait par tranches du corpus et le format d'archive change (DLC4).
- *dlib (détection de données personnelles)* : un nom de famille en majuscules suivi d'un prénom (« LE FLOC'H Anne ») est reconnu comme une seule personne.
➜ Cap : l'auteur fait d'Albireo un assistant local complet (vision, voix, web) tout en durcissant la sécurité et en poussant la compression de texte par modèle de langage.

<sub>Commits : [b489696](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b4896962bb6340ea57033f5f7402c585ea29f921) [ce628ab](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ce628abcc8cbffc6785348e78c01c27054ce14e4) [2f389e6](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2f389e6c092d851152d5363aa00c0436ad3d3305) [45d6ac6](https://github.com/Cydral/Dlib-Transformer-extensions/commit/45d6ac633c2bbf0bc82a5f21ae52639f818ec1de) [aa754a0](https://github.com/Cydral/Dlib-Transformer-extensions/commit/aa754a0a99b4ee213eb15b6bcfc9805524e34820) [b56d062](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b56d062f4a55ec2e88cfc66d4fe434eabbe07b04) [ae0efb8](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ae0efb8b87f024b3c4f0157752e54f8f6ecbd903)</sub>
