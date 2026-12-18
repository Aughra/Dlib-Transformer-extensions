# Journal de Dlib-Transformer-extensions

Ce que [Cydral/Dlib-Transformer-extensions](https://github.com/Cydral/Dlib-Transformer-extensions) ajoute, jour par jour, du plus récent au plus ancien. Résumés rédigés par une IA à partir du code : à vérifier avant de s'y fier.

## Où va l'auteur

- **Une famille de petits modèles maison, entraînables de bout en bout.** Cygnus S (CPU) et M (GPU, mélange d'experts) sont désormais définis dans la bibliothèque. Depuis le 11 décembre, le dépôt passe de l'inférence à l'entraînement complet des architectures hybrides récentes (Mamba-3, experts routés, attention différentielle, couches « gated delta »), sur CPU comme sur GPU. Les modèles se distillent même depuis un professeur doté d'un autre tokenizer (le découpage du texte en unités).

- **L'apprentissage collaboratif et confidentiel devient un produit.** Albireo-Training passe en quelques semaines du prototype à un service Windows installable, avec un maître qui note chaque participant, un relais protégé contre les abus et une collecte de documents autonome en arrière-plan. La fédération (plusieurs machines qui entraînent ensemble) économise la bande passante par fragments. La confidentialité se renforce (bruit, budget cumulé entre sessions), et les dialogues synthétiques sont générés chez chaque étudiant pour que les documents privés ne quittent pas la machine.

- **Performance locale mesurée contre llama.cpp.** L'auteur réduit les coûts fixes (lancements GPU groupés ou rejoués en graphe, calcul entier sur 8 bits, noyaux AVX2, produit matriciel multithread) et répartit le calcul entre CPU et GPU selon des chronométrages réels. Il se compare ouvertement à llama.cpp, avec un retard GPU encore mesuré (161 contre 260 tokens/s en novembre).

- **Compatibilité et fiabilité plutôt que fonctions inédites.** Le relais suit les formats réels des fournisseurs (Foundry, Copilot, réponses Mistral en blocs typés, fichiers GGUF fusionnés). Les corrections portent sur des détails de production : gradients GPU, fichiers corrompus refusés avant allocation, mises à jour et désinstallation propres.

- **Données d'entraînement propres et protégées.** La détection de données personnelles s'étend aux secrets (mots de passe, clés, jetons) et génère des corpus avec valeurs fictives non réversibles. S'y ajoutent la lecture de documents Office et HTML, le filtrage de qualité et de langue, et le dédoublonnage MinHash. C'est la tendance la plus discrète, mais elle alimente tout le reste.

---

## Décembre 2026

**Cap du mois**

- **Une famille de petits modèles entraînables de bout en bout.** L'auteur fixe dans dlib deux modèles (`cygnus_s`, 37 M de paramètres pour processeur, et `cygnus_m`, 271 M avec « mélange d'experts » pour GPU) et cherche à entraîner des architectures hybrides récentes (couches Mamba-3, attention différentielle, experts routés), pas seulement à les faire tourner. Il y ajoute des accélérations AVX2/CUDA/NPU et des correctifs de gradients GPU pour que processeur et carte graphique donnent les mêmes résultats.

- **Un apprentissage collaboratif qui ménage les données privées.** La fédération (entraînement réparti où seules des mises à jour circulent) se renforce : envoi par fragments pour réduire la bande passante, bruit de confidentialité tiré d'un générateur cryptographique, budget de confidentialité cumulé entre sessions. Côté Albireo-Training, le maître note et exclut les participants peu fiables, et chaque étudiant génère localement ses dialogues de distillation, sans que les documents ne quittent sa machine.

- **Un produit Windows autonome, déployable et sûr.** Albireo-Training collecte désormais seul les documents en tâche de fond (25 % du processeur, pause selon chaleur ou énergie), choisit son accélérateur (AVX2, CUDA, NPU, OpenVINO) et se met à jour automatiquement. L'administration passe par une seule confirmation Windows, et la désinstallation efface aussi les discussions du navigateur. Le relais se protège (limites par adresse, quotas, refus des requêtes vides).

- **Distillation et données de meilleure qualité.** Un élève peut apprendre d'un professeur ayant un autre tokenizer (découpeur de texte), et les enseignants produisent des données synthétiques variées (paraphrases, conversations, paires de préférence). Un dédoublonnage MinHash de corpus et un chargement de fichiers qui refuse les données corrompues ou forgées fiabilisent l'entrée.

- **Compatibilité avec les formats et fournisseurs réels, en soutien.** Le relais gère Microsoft Foundry (Mistral Large 4), les réponses Mistral en blocs typés et les modèles llama.cpp refusionnés. C'est une tendance plus discrète : on suit le terrain plutôt que d'y ajouter des fonctions propres.

### 18 décembre 2026

**Petits modèles Cygnus S/M définis dans la bibliothèque, distillation entre tokenizers différents, fédération en flux par fragments, dédoublonnage de textes, et chargement de fichiers sérialisés durci**
- *dlib (modèles)* : `cygnus_s` (37 M de paramètres, fenêtre 256, pour processeur) et `cygnus_m` (271 M, mélange d'experts, fenêtre 1024, pour carte graphique) sont désormais définis une fois pour toutes (mélange de couches « delta » à mémoire bornée et d'attention, mémoire de n-grammes hachés), et les programmes d'entraînement de base et d'instruction les partagent via `--model s|m`, avec un fine-tuning qui ne note que les réponses.
- *dlib (distillation)* : un élève peut apprendre d'un professeur qui a un autre tokenizer, en comparant la probabilité que chacun donne aux mêmes morceaux de texte (`slm_distill_ex --record-chunks` puis `--train-chunks`, avec un tokenizer d'élève pris dans un autre GGUF).
- *slm_federated_ex* : la fédération peut fonctionner en flux (`--fragments`, `--mixing`) : chaque tour ne synchronise qu'un fragment des paramètres, ce qui réduit les octets échangés par tour.
- *dlib (données et calcul)* : signatures MinHash et index de quasi-doublons pour dédoublonner un corpus ; calcul de la perte et du gradient softmax par lignes en AVX2, CUDA et NPU, et noyaux AVX2 pour les réseaux delta.
- *dlib (sérialisation)* : la lecture de tableaux, matrices, tenseurs, images, tokenizers et couches de n-grammes refuse les fichiers corrompus ou forgés avant d'allouer la mémoire déclarée.

➜ Cap : l'auteur construit sa propre famille de petits modèles entraînables de bout en bout (processeur comme GPU), distillables depuis n'importe quel modèle, et entraînés de façon distribuée avec peu de bande passante, tout en rendant les entrées de fichiers fiables.

<sub>Commits : [0e8edc1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0e8edc1dd4398e65abe4a10ae49a1e6824c290d6)</sub>

### 14 décembre 2026

**Pas de nouveauté fonctionnelle** (mise à jour des en-têtes de copyright : nouvelle adresse de contact Cydral Technology et rétablissement de la mention de Davis E. King dans les fichiers issus de Dlib)

<sub>Commits : [f861f2e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f861f2ed87ace0be724439e841f5583bb8dd033f)</sub>

### 13 décembre 2026

**Collecte en arrière-plan des documents de l'élève, entraînement du tokenizer sans Albireo, relais qui refuse les requêtes vides**

- *Albireo-Training 0.11.0* : le service collecte désormais seul les documents d'un abonnement, dès son démarrage et tant qu'un administrateur ne l'arrête pas (relances périodiques, sur demande ou après un changement de politique ou de dossiers, reprise espacée après échec), en n'utilisant qu'une part limitée du processeur (25 % par défaut) et en se mettant en pause selon la chaleur, le disque ou l'économie d'énergie.
- *Albireo-Training 0.11.0* : le corpus reste utilisable pendant une passe de collecte, et l'élève intègre les nouveautés à son tour suivant ; l'état détaillé de la collecte (en cours, en pause, en échec, en attente d'un utilisateur connecté) est visible dans le statut et la fenêtre.
- *Albireo-Training 0.11.0* : un maître peut entraîner le tokenizer (le découpage du texte en unités) d'un modèle de base sur un dossier de son ordinateur, sans passer par Albireo ; le délai d'inactivité peut être nul, et la fenêtre s'ouvre plus grande, reprend le focus après une invite Windows et trace ses lignes dans le rail seul.
- *Albireo 1.1.7 (relais)* : le relais répond désormais 400 à une requête dont les messages ne contiennent ni texte ni image après filtrage des rôles et contenus qu'il ne transmet pas, au lieu d'envoyer une liste vide au moteur externe.

➜ Cap : l'auteur rend l'apprentissage de l'élève autonome et continu en tâche de fond, sans dépendre de l'usage de la machine, tout en durcissant les frontières du relais.

<sub>Commits : [ecb8541](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ecb854178bb8f55953a27da51650ff5056b89958) [7108b29](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7108b295ad7b90a3a2b7370b7fb4b4a9d030ff50)</sub>

### 12 décembre 2026

**Réouverture des modèles fusionnés par llama.cpp, lecture des réponses Mistral en blocs typés, Mistral Large 4 sur Foundry**
- *Moteur (chargement de modèles)* : on peut désormais charger un modèle que llama.cpp a refusionné en un seul fichier (par exemple Qwen2.5 Coder 7B du catalogue), alors que le service le laissait non chargé ; un `split.count` à 0 est lu comme un modèle en un seul morceau.
- *Relais (API compatible OpenAI)* : il lit maintenant les réponses des moteurs Mistral qui raisonnent, écrites sous forme de listes de blocs typés (texte, raisonnement), en flux comme en réponse entière, donc le raisonnement est conservé et le texte n'est plus perdu.
- *Microsoft Foundry* : Mistral Large 4 est disponible (contexte d'1 million de jetons, images, effort de raisonnement low/medium/high), et le raisonnement de Mistral Medium 3.5 peut être activé ou coupé ; une demande sans raisonnement envoie `reasoning_effort none`, ou le niveau le plus bas du modèle.
- *Application web* : l'export marque les questions issues des suggestions de l'écran d'accueil (origine « suggestion »), tant qu'elles n'ont pas été modifiées.

➜ Cap : le projet cherche à être compatible avec les formats réels des modèles et des fournisseurs (fichiers fusionnés, réponses structurées, catalogues cloud) plutôt qu'à ajouter des fonctions propres.

<sub>Commits : [0e9f343](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0e9f3432a3e1df1e20111c6922ca754b41c61aaa)</sub>

### 11 décembre 2026

**Entraînement des décodeurs hybrides des familles olala et qwen4 : couches Mamba-3, experts routés, attention différentielle et mise à jour géodésique, avec noyaux CPU/CUDA**
- *dlib (mamba3)* : on peut désormais entraîner une couche Mamba-3 (modèle à état de taille bornée, qui résume la séquence lue) sur des lots de séquences, avec points de contrôle d'état et gradient exact calculé par retour dans le temps, en plus de l'inférence qui existait déjà.
- *dlib (routed_experts)* : on peut entraîner un mélange d'experts où chaque jeton choisit ses experts (scores sigmoïde dans un espace latent, ou softmax sur les meilleurs), avec équilibrage de charge par une perte ou par un biais de sélection ajusté à chaque passe arrière.
- *dlib (differential_attention, geodesic_update)* : on peut entraîner l'attention d'olala (produits de tenseurs, décalage de jeton, têtes différentielles qui retranchent le bruit) et un état caché qui tourne sur une sphère au lieu d'être normalisé ; la couche squared_relu est aussi ajoutée.
- *dlib (hybrid_transformer)* : de nouvelles briques (latent_moe, token_moe, geodesic_block, geodesic_stack) permettent d'assembler un modèle olala ou qwen4 en alternant les types de couches, tout en restant entraînable ; les tests comparent les gradients à des différences finies.

➜ Cap : le dépôt passe de l'inférence de ces architectures hybrides récentes à leur entraînement complet, sur CPU comme sur GPU.

<sub>Commits : [2fe2859](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2fe285974c4690a1f8d8574f37d3e187441ce80f) [efe19a4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/efe19a466188cb4529d2a6e7ad2c0f1745bfe301) [5fece8d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5fece8d2d69ca4a8b81fc0cce8359f286466b077)</sub>

### 10 décembre 2026

**Correction des gradients des embeddings par couche sur GPU (CUDA)**
- *dlib (couche d'embeddings n-grammes)* : l'entraînement sur carte graphique additionne désormais correctement les gradients de tous les pas d'un lot qui lisent la même ligne de la table (n-gramme répété ou collision de hachage), au lieu d'en perdre une partie.
- *dlib (tt::embeddings_gradient)* : la fonction exige maintenant une fréquence supérieure à 1 pour tout indice répété, et sa documentation précise quelles mises à jour sont atomiques (c'est-à-dire sûres en cas d'écritures simultanées).

➜ Cap : l'auteur fiabilise l'entraînement GPU de ses modèles à base de n-grammes pour qu'il donne les mêmes résultats que sur processeur, plutôt que d'ajouter de nouvelles fonctions.

<sub>Commits : [c9cb31b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c9cb31b91a85f5e63768d08b654504ce54904eab)</sub>

### 9 décembre 2026

**Dlib apprend à construire des décodeurs hybrides de type Qwen4 (attention linéaire, connexions hyper, plongements de n-grammes) et Albireo 1.1.5 sert Qwen4 35B A3B sur processeur**
- *Dlib (couches)* : on peut désormais empiler des réseaux « gated delta » (attention linéaire à état qui oublie et écrit, avec convolution causale courte), des hyper-connexions (plusieurs flux résiduels mélangés avant chaque bloc), des plongements par couche de n-grammes hachés dans une grande table, et une porte sigmoïde pour l'expert partagé, avec entraînement, sauvegarde et état conservé en génération incrémentale.
- *Dlib (attention)* : l'attention à groupes de requêtes accepte une porte de sortie et une rotation de position partielle (seulement les premières valeurs de chaque tête), via `gated_gqa_attention`.
- *Dlib (calcul)* : les nouvelles opérations existent sur processeur et sur GPU CUDA, avec des tests comparant les deux et des vérifications de gradient.
- *Dlib (exemple et tokenizer)* : l'exemple `slm_hybrid_ex` entraîne et fait générer un petit modèle de caractères avec ces couches, et le tokenizer lit le pré-découpage `qwen4`.
- *Albireo (moteur)* : le moteur calcule Qwen4 35B A3B sur processeur à partir d'un fichier GGUF en trois parties, avec son format de conversation et son entrée au catalogue ; le diff de code fourni ne montre pas ce moteur, seulement le message de commit.

➜ Cap : l'auteur ajoute à Dlib les briques des architectures hybrides récentes, entraînables et pas seulement exécutables, pour que les modèles servis par Albireo puissent aussi s'étudier et se reproduire en local.

<sub>Commits : [565720f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/565720f68d34ead585f275136ce16cfdbfe48379) [0a50d8c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0a50d8c0700a9a9061d07204016d7dc48368943e) [1ef7191](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1ef71913482d2e78c3f80e544cf73dffb112b393)</sub>

### 7 décembre 2026

**Élévation Windows sans dialogue propre et désinstallation qui efface aussi les discussions du navigateur**
- *Albireo-Training (0.8.0)* : un changement d'administrateur est désormais appliqué par le programme élevé dès que l'on accepte l'invite Windows (UAC, la demande d'autorisation du système), sans dialogue ni bureau privé ; une question simple n'apparaît que pour supprimer des données ou mettre fin à une adhésion.
- *Albireo-Training (0.8.0)* : les onglets d'une section n'affichent plus de barre de défilement ; ils défilent latéralement (molette comprise) quand le zoom les fait déborder, avec l'onglet courant ramené dans la vue.
- *Albireo (1.1.5)* : la désinstallation supprime les discussions que les navigateurs de tous les comptes de l'ordinateur gardent pour l'application web (IndexedDB, stockage de cache, pour Edge, Chrome, Firefox et une dizaine d'autres), sauf si l'on choisit de conserver les données.
- *Albireo (1.1.5)* : les brouillons de l'application web sont stockés dans la base du navigateur plutôt que dans localStorage, et un onglet relit un brouillon modifié par un autre onglet.

➜ Cap : l'auteur resserre la sécurité et la maîtrise des données (consentement unique de Windows, effacement complet à la désinstallation) pour faire de ces applications locales des outils dignes de confiance sur un poste partagé.

<sub>Commits : [905d627](https://github.com/Cydral/Dlib-Transformer-extensions/commit/905d6270dcaa483fb5f8238ca9b9f6eb131a4857) [ead5d85](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ead5d856e716907a2a166aa19aa354e1a57d0631)</sub>

### 6 décembre 2026

**Calcul matriciel accéléré pour processeurs AVX2 dans dlib, moteurs GPU (NVIDIA, Intel), données synthétiques et confirmation des actions d'administrateur**

- *dlib (produit matriciel AVX2)* : un nouveau produit de matrices pour les processeurs AVX2/FMA/F16C (tt::gemm, activé par l'option de compilation DLIB_AVX2_GEMM, désactivée par défaut) répartit le calcul sur plusieurs threads, avec un gain annoncé de 8 à 21 fois sur deux cœurs par rapport au produit de dlib compilé pour les mêmes instructions ; le détecteur de processeur reconnaît aussi LZCNT et MOVBE.
- *Albireo-Training (moteurs de calcul)* : le worker charge désormais un moteur choisi dans le menu « Accélérateur » (automatique par défaut) : x64 générique, AVX2, carte NVIDIA via CUDA, NPU ou GPU Intel via OpenVINO, le service n'en retenant un que si l'appareil est présent et écartant un moteur défaillant.
- *Albireo-Training (données synthétiques)* : les enseignants génèrent paraphrases, continuations, textes à partir de notes, instructions variées et conversations, gardent le meilleur de plusieurs réponses avec des paires de préférence, et un schéma « fondation » peut faire apprendre ces textes à côté des documents, dans une part fixée par son maître.
- *Albireo-Training (documents et administration)* : les documents lus par un élève sont conservés entre sessions (30 jours, 4 jeux au maximum), le maître peut demander une relecture, la fenêtre tourne sans élévation et chaque changement d'administrateur est confirmé dans une boîte de dialogue élevée, chaque compte Windows enregistrant ses propres dossiers.

➜ Cap : le projet vise un entraînement local sur le matériel de chaque poste, qu'il exploite au mieux (CPU, GPU, NPU), en renforçant les données qui l'alimentent et la sécurité de son administration.

<sub>Commits : [f1b5509](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f1b5509a41113b438b327f689bcda1f7d501cb28) [d839fd3](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d839fd3aa975523031b4396597fe91c0d67c004c) [18c70bf](https://github.com/Cydral/Dlib-Transformer-extensions/commit/18c70bf0b5f2832cb1c5a77f33ee15bd5654945f) [c2352bc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c2352bc675a75535463e27c3b347fb3f4434099b) [f1aca1f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f1aca1f2f8d0e3ec6916e7c7cf6f2f54d8425221) [6ecb291](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6ecb291c31325c9bff1738ce9fc34ab1723c7895) [dcfd9bc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/dcfd9bcd861bbecb12b30b06b81881589c253092)</sub>

### 5 décembre 2026

**Albireo-Training : le maître note chaque membre, le relais se protège, une seule fenêtre unifiée et un installateur qui ne casse rien**

- *Maître (apprentissage fédéré)* : il note la contribution de chaque participant (fiabilité, validité, alignement des mises à jour) et peut exclure ceux sous un seuil (`min_contribution`), ainsi que ceux qui envoient des messages qu'aucun programme légitime ne produit (plus de 32 refus par heure).
- *Relais* : un portail avant la base limite les requêtes par adresse (débit, requêtes malformées, inscriptions, connexions simultanées), et un quota quotidien de transfert (`daily_transfer_mb`) s'applique au poste étudiant ; une boîte de messages non lus du maître est plafonnée à 64 par membre.
- *Fenêtre Windows* : une seule fenêtre (page WebView2 pilotée par un modèle portable) remplace les précédentes, en cinq langues, avec saisie guidée des valeurs et réglages de calcul pendant l'usage de l'ordinateur ; la protection traite une carte graphique utilisée par d'autres programmes comme une activité de l'utilisateur et se met en pause.
- *Installateur et mises à jour* : l'installateur embarque la fenêtre et les licences, vérifie contenu et dossiers avant toute modification, restaure l'état initial en cas d'échec, et le service se met à jour automatiquement (redémarrage, reprise, quotidien) en migrant les données locales avec export et rapport.

➜ Cap : le projet passe du prototype à un produit Windows déployable et durci, avec un apprentissage collaboratif qui mesure la qualité de chaque participant et se protège des abus.

<sub>Commits : [d4f7f8c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d4f7f8cbba18660f2775602d80c1dc12681c290a) [044ef4c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/044ef4c03654f8099bb904938bf4a2dbc9169b2e) [ea947ce](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ea947ceb644629308b72b8c4884fd66748286dc5) [7cfa85f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7cfa85f6e2774e96682b274349816660aaa69ac8) [c8f7914](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c8f7914a51a932b0d8d15ba391fc8a6b3e2eb273) [b4bc291](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b4bc291dd9db70362d1486b05f970716f371e329) [f6d8514](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f6d8514eae924f7efe0c357e36c7764dcfd6a4eb)</sub>

### 4 décembre 2026

**Relais vers Microsoft Foundry, distillation et fine-tuning avec dialogues générés localement par chaque étudiant**
- *Albireo (service relais)* : on peut désormais brancher un sixième fournisseur, Microsoft Foundry (Azure) : le relais liste les déploiements d'une ressource avec leurs modèles et leurs niveaux d'effort de raisonnement, et route les modèles Anthropic et les autres vers la bonne interface, avec la clé gardée liée à son adresse.
- *Albireo (barre système Windows)* : une page dédiée à Foundry AI permet de saisir l'adresse et la clé, de choisir un déploiement dans la liste, et reconnaît automatiquement les modèles vendus directement par Azure (GPT, o-series, DeepSeek, Mistral, etc.), y compris les versions affinées ; les boutons de connexion à GitHub Copilot suivent désormais l'état du jeton.
- *Albireo-Training* : dans une distillation, le maître liste des modèles « enseignants » et chaque étudiant écrit ses propres dialogues avec les modèles génératifs de son Albireo local, sans que le maître ne voie ni enseignant ni dialogue, et sans consommer de budget.
- *Albireo-Training* : le fine-tuning, les adaptateurs et les exports peuvent aussi utiliser des enseignants, qui écrivent des exemples (résumé, explication, questions, traduction, appels d'outils) sur des passages des documents locaux de l'étudiant, avec les politiques locales de confidentialité qui s'appliquent et un nettoyage des dialogues quand un document change.

➜ Cap : l'auteur ouvre le relais à d'autres clouds et pousse l'entraînement collaboratif vers des données synthétiques générées chez chaque participant, afin que les documents privés ne quittent jamais la machine.

<sub>Commits : [4234192](https://github.com/Cydral/Dlib-Transformer-extensions/commit/42341921a486ea0ca4f327327cf9e0da3833c45f) [6edab39](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6edab39dff430f72c16381bd804fc9128894d952) [1ed935b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1ed935bee0b8e82ca93a6a607aa5a517d9d2ac51) [253978c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/253978c82437b7bbc08049b79990474b1bb8be69)</sub>

### 3 décembre 2026

**Entraînement fédéré : compression par blocs, bruit de confidentialité par générateur au choix, cumul du budget de confidentialité entre sessions**
- *dlib (delta_encoder)* : on peut désormais n'envoyer que certains blocs de paramètres à chaque tour ; un bloc écarté ne part avec aucune valeur et sa part est reportée (« résidu » de compression) au prochain envoi qui le contient, ce qui permet d'entraîner un facteur puis l'autre en alternance.
- *dlib (privatize_delta)* : le bruit gaussien qui protège une mise à jour peut maintenant être tiré d'un générateur de son choix (par exemple cryptographique) au lieu du seul Mersenne Twister de dlib, dont la graine de 32 bits permettrait de retrouver et retirer le bruit.
- *dlib (privacy_accountant)* : on peut additionner le budget de confidentialité dépensé par deux séries de publications sur les mêmes données (par exemple deux sessions sur les documents d'un même ordinateur) avec `compose`.

➜ Cap : l'auteur renforce les briques de dlib pour un apprentissage fédéré à adaptateurs avec une confidentialité réellement tenue d'une session à l'autre, au-delà du simple calcul local.

<sub>Commits : [525429d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/525429d305bdc359381006ddd7eabce61c510abe) [c9bfc4d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c9bfc4d68b5361b45e12068413b72e080b6095cc) [1af7f3a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1af7f3a02da9fa3aace0765a98cd5b65b77691be) [1e1a45d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1e1a45d4fb302e6515e9499a43093dca4928945e)</sub>

### 2 décembre 2026

**Icône de zone de notification fiable après mise à jour, Albireo-Training livré en MVP, relais Copilot limité aux modèles du compte, adéquation modèle/matériel**

- *Pseudalis Community 1.1.2 / Albireo (icône)* : après une mise à jour posée par le service, l'icône redémarre sur le nouveau programme, dans chaque session utilisateur concernée, et remplace l'ancienne (qui gardait sinon l'ancienne version et sa fenêtre « À propos » jusqu'à fermeture), la version du fichier étant lue directement dans ses octets.
- *Albireo 1.1.1–1.1.2 (icône et fenêtre des modèles)* : l'icône clignote pendant que le service travaille et indique la version et l'étape de la mise à jour ; l'infobulle nomme le moteur d'inférence (ex. « OpenVINO (GPU) · prêt ») ; les modèles adaptés à la machine apparaissent en gras bleu, évalués selon la mémoire et, pour les mélanges d'experts, selon les paramètres actifs (renseignés dans le catalogue pour Olala 1.0 mini 7A1B et Qwen3-VL 30B A3B).
- *Relais GitHub Copilot* : il ne liste plus que les modèles du compte (plus de modèle « automatique », le modèle par défaut du compte le remplace) et signale un jeton refusé (401) en attendant une nouvelle connexion.
- *Albireo-Training (MVP)* : un maître par infrastructure, avec une identité dont l'empreinte est épinglée par les étudiants (succession et révocation possibles), admet lui-même ses étudiants ; on peut affiner un modèle à partir d'un export ou par adaptateurs de faible rang (LoRA/DoRA), et la norme d'écrêtage se règle toute seule selon les réponses des étudiants, avec une page d'observation en « constellation ».

➜ Cap : le projet fiabilise le déploiement sur poste (mises à jour, adéquation au matériel) tout en bâtissant un entraînement distribué où la confiance repose sur une identité cryptographique plutôt que sur des sessions publiques.

<sub>Commits : [d5e01c7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d5e01c773723b61c8c9be6b9546cb1a0a9dcebc3) [ed6bfa4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ed6bfa4cbb0108257923c2d6a03afde1b0141d2c) [01e5a2b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/01e5a2b03a2bedbeb109b89fca1bb3d791f6d9a3) [1a4e569](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1a4e569afc6b0de510695358052f6a12dc207067) [e8e6dc6](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e8e6dc699ffde73903bd626b6d4b6cc14439139d)</sub>

---

## Novembre 2026

**Cap du mois**

- **Vitesse d'inférence, surtout sur carte graphique, face à llama.cpp** : c'est la tendance la plus constante. L'auteur groupe les lancements GPU, fusionne la porte SwiGLU, passe aux produits en entiers 8 bits (`__dp4a`) et laisse le moteur chronométrer lui-même les variantes pour garder la plus rapide. Il se mesure à llama.cpp avec le même protocole (161 contre 260 tokens/s sur qwen2.5 1.5B).
- **Anonymisation (Pseudalis) de plus en plus complète et réaliste** : elle couvre cinq langues, les documents Office/PDF, les métadonnées, les secrets (mots de passe, clés) et les tableaux. Elle produit aussi des valeurs fictives plausibles et non réversibles pour fabriquer des corpus d'entraînement, et dispose d'un seuil de confiance réglable.
- **Entraînement collaboratif et boucle complète apprendre → exporter → servir** : l'entraînement fédéré (moyenne tronquée contre les participants fautifs, budget de confidentialité), les adaptateurs LoRA (petites matrices de correction) sur GGUF, l'écriture de GGUF et la distillation vers les modèles Cygnus sont réunis dans un produit Windows installable, Albireo-Training.
- **Ouverture aux architectures hybrides non-Transformer** : Mamba-3, attention différentielle et experts latents (Olala 1.0 mini) tournent désormais sur CPU et sur GPU, avec une conversion safetensors → GGUF vérifiée pour suivre rapidement les modèles publiés.
- **Albireo, assistant local et distribution maîtrisée** : fonctions de vision, de voix, de web et de raisonnement borné, catalogue signé filtré par version, mises à jour retentées automatiquement, et nouveau fournisseur Copilot dans le relais.

### 30 novembre 2026

**Albireo 1.1.0 génère plus vite sur carte graphique, Copilot rejoint le relais, Pseudalis règle sa sensibilité, Albireo-Training devient un produit installable**

- *Albireo (dlib/cuda, moteur)* : la génération d'un token multiplie désormais en nombres entiers (activations arrondies sur 8 bits, instruction `__dp4a` sur cartes compatibles) pour les formats Q4_0/1, Q5_0/1, Q8_0, Q4_K, Q5_K, Q6_K, avec repli sur le calcul en flottants ; le moteur chronomètre lui-même les variantes sur les premiers tokens et garde la plus rapide (réglable par `ALBIREO_INTEGER_PRODUCTS`).
- *Albireo (relais)* : on peut brancher un compte GitHub Copilot (connexion par « device flow », liste des modèles du compte, routes d'administration dédiées), et tous les profils de relais saisis sont conservés.
- *Albireo (mises à jour)* : une vérification de mise à jour qui échoue (site injoignable, réveil de veille avant le réseau) est retentée au bout de 15 min, avec un délai doublé à chaque échec, jusqu'à 6 h.
- *Pseudalis Community 1.1.1* : un seuil de confiance `min_confidence` (4 niveaux, 80 par défaut, réglable à chaud, via curseur web ou `--threshold` en ligne de commande) permet d'arbitrer entre fausses détections et données personnelles laissées en clair ; les secrets et les règles explicites gardent leur propre confiance.
- *Albireo-Training* : le composant devient un vrai produit Windows — services maître/élève avec reprise sur point de contrôle et valeurs chiffrées, distillation des modèles génératifs d'Albireo vers les modèles Cygnus (dialogues multilingues, jeton propre à la session), fenêtre refaite avec icônes, installeur/désinstalleur complet.

➜ Cap : l'auteur pousse l'inférence locale vers le calcul entier auto-calibré, élargit les fournisseurs du relais, et industrialise l'entraînement collaboratif et la confidentialité en produits Windows installables.

<sub>Commits : [3ee62c4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3ee62c4d97595bbe53dba04e3dc1b58e041899d6) [56f5c73](https://github.com/Cydral/Dlib-Transformer-extensions/commit/56f5c737916342746538e319fb249e26700890d8) [fe7657f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/fe7657fb627e545f1d2cc781f5fea53d47335903) [c3cb6c1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c3cb6c18236e5529f1a498a5aaf688762501e76d) [7651f78](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7651f78400fbe073b2b5475c86c6b0e0e023c5ad) [88384b0](https://github.com/Cydral/Dlib-Transformer-extensions/commit/88384b00b37519ba380ec5b6a050ca991a75ab45) [d446636](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d446636c78d6efab6c0b4f2f9cc531eeaa0eb512) [29f12ea](https://github.com/Cydral/Dlib-Transformer-extensions/commit/29f12eab4c8d1ebac5c919d1c677f48492060481) [3777e66](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3777e66cf6e9404c38dcbf45398d6796b0b51595) [90b3ff0](https://github.com/Cydral/Dlib-Transformer-extensions/commit/90b3ff074904b930a9768e569b97b66c9c399285)</sub>

### 29 novembre 2026

**Lecture de documents Office et HTML, filtrage de qualité des corpus, comptabilité de confidentialité et moyenne tronquée pour fédérer des modèles**
- *dlib (documents)* : on peut extraire le texte brut de fichiers Word, PowerPoint et Excel (paragraphes, notes, cellules) et de pages HTML (en ignorant scripts et menus), pour alimenter un corpus d'entraînement.
- *dlib (corpus)* : on peut écrire des corpus de documents, mesurer la qualité d'un texte (part de lettres, lignes ou séquences répétées) et identifier laquelle des 24 langues officielles de l'UE il utilise, afin de filtrer les données avant entraînement.
- *dlib (fédération)* : la consolidation des mises à jour de plusieurs modèles accepte une moyenne tronquée coordonnée par coordonnée (on écarte les valeurs extrêmes, ce qui limite l'effet d'un participant défaillant ou hostile) ; un comptable de confidentialité (Rényi) calcule le budget (epsilon, delta) dépensé, et une mise à jour d'envoi échoué peut être réintégrée dans l'encodeur au lieu d'être perdue.
- *dlib (réseaux, exemple slm_federated_ex)* : les mélanges d'experts gardent une même disposition de paramètres dès la première passe, ce qui permet de les fédérer ; l'exemple garde les poids quantifiés en mémoire (taille proche du fichier), exporte dans le type d'origine et offre une option `--trim`.

➜ Cap : le projet prépare l'entraînement fédéré de petits modèles sur des données réelles de documents, avec des garanties de robustesse face aux participants fautifs et de confidentialité chiffrée.

<sub>Commits : [9174229](https://github.com/Cydral/Dlib-Transformer-extensions/commit/91742295b485e439a4d00070377303d7d94c02d2)</sub>

### 28 novembre 2026

**Génération de corpus d'entraînement avec valeurs fictives plausibles, et protection plus fiable des champs Word et des textes issus de traitements de texte**
- *dlib/privacy (fictive_values)* : on peut désormais remplacer chaque donnée personnelle (noms, adresses, téléphones, IBAN, cartes, dates, secrets…) par une valeur fictive plausible de même type, langue et forme, tirée d'une clé de corpus, sans table de correspondance et de façon non réversible. Les variantes d'un même nom restent liées, et les valeurs reprennent des plages réservées à la fiction (téléphones, IBAN de test, domaines d'exemple, IP de documentation).
- *document_anonymizer* : accepte un « écrivain de valeurs » pour les formats texte, CSV et balisage : au lieu d'étiquettes ou de substituts, on obtient directement un texte réécrit avec des valeurs fictives (les formats Word, Excel, PowerPoint et PDF sont refusés dans ce mode).
- *Service (/v1/corpus)* : le service fabrique, écrit et supprime des corpus fictifs par lots (jusqu'à 256 textes ou 4 Mio), avec une clé protégée et effacée à la suppression, un jeton d'administration et un journal sans aucun texte ni valeur. Il refuse la restauration. L'interface web liste les appelants et le document OpenAPI décrit les sept routes.
- *ooxml_anonymizer / pii_detector* : les instructions de champs Word qui renvoient à un autre endroit du document (REF, PAGEREF, TOC, SEQ…) ne sont plus altérées, donc les renvois ne cassent plus ; les espaces insécables en bord de valeur sont ignorés, les restes d'une protection précédente ne sont plus pris pour un identifiant, et un identifiant en minuscules isolé dans une phrase n'est retenu que si le modèle de spans le confirme. Le détecteur de NIR accepte les mois 13 à 19, ce qui permet de reprotéger un texte écrit avec des valeurs fictives.

➜ Cap : l'auteur passe de la simple détection et pseudonymisation réversible à la production de jeux de données d'entraînement réalistes et non réversibles, tout en fiabilisant le traitement des documents Office réels.

<sub>Commits : [06c6d8e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/06c6d8ed8c6cb108de7f6b10cd3d1ed78ac3c91d)</sub>

### 27 novembre 2026

**Entraînement fédéré, écriture de fichiers GGUF, adaptateurs LoRA sur modèle GGUF et rejeu des lancements GPU en graphes**
- *dlib (entraînement fédéré)* : plusieurs « élèves » entraînent chacun une partie d'un texte, envoient des mises à jour compressées (avec report des erreurs) et des résumés de courbure, et un maître les fusionne par consensus de courbure, le pas étant validé par les réplicas ; l'exemple `slm_federated_ex` le démontre sur un petit modèle qui récite ensuite le texte entier.
- *dlib (GGUF)* : on peut désormais écrire un conteneur GGUF (`gguf_writer`, encodage F16/BF16/Q8_0) et y exporter un réseau entraîné (`export_gguf_weights`), puis le recharger dans le moteur d'exécution.
- *dlib (adaptateurs LoRA)* : `runtime_transformer` entraîne des adaptateurs LoRA/DoRA (petites matrices de correction) directement sur un modèle chargé depuis un GGUF, calcule la perte, les fusionne dans les poids et réécrit un GGUF fusionné.
- *dlib (CUDA)* : `tt::gguf_launch_graphs` enregistre une séquence de lancements GPU une fois, puis la rejoue en une seule soumission (utile sous Windows, où chaque lancement coûte cher), et `gguf_matvec_group` accepte les biais des projections Q/K/V, ce qui supprime trois lancements par couche pour les modèles qui en ont.

➜ Cap : l'auteur ferme la boucle entre apprendre (fédéré, LoRA), exporter en GGUF et servir en inférence, tout en rognant l'écart de vitesse GPU avec llama.cpp (161 contre 260 tokens/s mesurés sur qwen2.5 1.5B).

<sub>Commits : [ed97abd](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ed97abdf231d88dcaae2c745896a4d90844b8783) [ed14585](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ed14585006ce1964b373f8cd62249ef03679f3e1)</sub>

### 26 novembre 2026

**Calcul groupé des produits matrice-vecteur sur GPU et fusion de la porte SwiGLU, pour accélérer la génération token par token**
- *dlib (CUDA)* : `tt::gguf_matvec_group()` multiplie jusqu'à trois matrices quantifiées de même format et même largeur par les mêmes données en un seul lancement GPU (typiquement les requêtes, clés et valeurs d'une attention), avec des résultats identiques aux appels séparés.
- *dlib (CUDA)* : `tt::gguf_matvec_swiglu()` calcule en un seul lancement la partie « porte » du bloc feed-forward d'un token (silu(gate·x) × (up·x)), au lieu de deux produits suivis d'une multiplication ; sans CUDA, les fonctions retombent sur les versions existantes.
- *Albireo* : d'après le message de commit (les fichiers du moteur ne figurent pas dans le diff fourni), une couche de modèle dense passerait de 13 à 9 lancements GPU par token, et le choix automatique de l'arithmétique des longs produits serait chronométré sur la plus large matrice d'une couche, avec mémorisation de ce que le modèle ne supporte pas ; une demande de haute qualité de service sous Windows y est aussi décrite.

➜ Cap : l'auteur s'attaque au coût fixe des lancements GPU, qui domine la génération token par token, pour combler son retard sur llama.cpp sur carte graphique.

<sub>Commits : [6bf7f04](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6bf7f04e1629d3ee5c35393041f15657ef365a71)</sub>

### 23 novembre 2026

**Pas de nouveauté fonctionnelle** (correctif de compilation : le code CUDA des blocs GGUF, qui calcule sur carte graphique, se construit désormais avec le compilateur Microsoft sous Windows)

<sub>Commits : [ac9a836](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ac9a836f4ccb24cb341872f3bd45a521a0b814fc)</sub>

### 22 novembre 2026

**Albireo 1.0.28–1.0.29 : le processeur gagne des calculs vectorisés AVX2, la carte graphique traite les longs prompts et les couches Mamba-3 en un seul lancement**

- *dlib (AVX2)* : les activations (tanh, sigmoid, silu, gelu, mish, elu), le softmax et les produits sur poids quantifiés GGUF (formats de poids compressés des modèles) choisissent au démarrage une version écrite pour AVX2 (instructions vectorielles x86), sans exiger ce processeur : sur un cœur, tanh passe de 21,4 à 1,0 ns par valeur et Q4_K de 1,4 à 5,4 milliards de poids/s.
- *dlib (CUDA)* : de nouveaux produits multi-tokens existent (`gguf_gemm` avec trois précisions : simple, TF32 ou demi-précision, et `paged_attention_rows`), ainsi que `add_rms_norm_rows` et `rope_rows` en un seul lancement : un long prompt s'attend désormais sur la carte au lieu de repasser par le processeur.
- *dlib (Mamba-3)* : `mamba3_step` accepte T tokens d'une séquence en un seul appel, en un seul lancement GPU (au lieu de quatre) et sur CPU ; `geodesic_update` est parallélisé par bloc de 256 threads.
- *Albireo (runtime)* : le moteur chronomètre les couches de la carte face au processeur, ne garde sur la carte que les passes plus rapides ; un défaut où la carte reprenait des états périmés d'une séquence calculée par le processeur est corrigé ; `bench_runtime` et `bench_offload` reprennent le protocole de llama-bench (pp512, tg128) pour se comparer à llama.cpp.

➜ Cap : l'auteur cherche la performance de bout en bout, mesurée contre llama.cpp, en répartissant le calcul entre processeur et carte selon les mesures réelles plutôt qu'en supposant que la carte gagne toujours.

<sub>Commits : [7e9a096](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7e9a0963594c9e9e2cc920bca62779636a693321) [2dab890](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2dab89083f52ccd4cc0453547307efe1fb6f8854) [ebc12cd](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ebc12cdb04c36aedf7a94fcae73b212a316fbb04) [446370c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/446370cbbf7fdf3fdd9c5c9ab1be327c924d8300)</sub>

### 21 novembre 2026

**Un décodeur hybride tourne désormais entièrement sur carte CUDA, et la protection des données gagne un type SECRET (mots de passe, clés, jetons)**
- *dlib (outils tensoriels)* : on peut exécuter sur GPU les couches de mélange d'experts (routage, produit par experts choisis, activation ReLU au carré, mélange pondéré) avec les mêmes opérations sur processeur ou CUDA : `expert_routes`, `gguf_matvec_picked`, `squared_relu`, `mix_rows`.
- *Moteur d'inférence (runtime CPU/offload)* : un décodeur hybride (couches Mamba-3, experts, attention) peut être calculé sur la carte, états de séquence compris, avec repli automatique sur le processeur si la carte échoue ou diverge à la vérification ; le pool de threads et les produits de petites matrices sont aussi plus rapides.
- *Pseudalis / anonymiseur (dlib privacy)* : mots de passe, codes PIN, clés d'API, jetons et clés privées sont détectés par leur forme, leur clé, leur libellé ou le contexte, remplacés par un code qui ne révèle ni longueur ni type de caractères, puis restaurables ; les versions de logiciels ne sont plus prises pour des dates.
- *dlib (réseaux de neurones)* : une couche linéaire peut être élargie avec de nouvelles classes de sortie sans perdre ce qu'un modèle déjà entraîné savait (`widen_outputs`), ce qui permet de rajouter une étiquette et de poursuivre l'entraînement.

➜ Cap : l'auteur pousse l'inférence de modèles hybrides entièrement sur GPU avec garde-fous, tout en faisant de l'anonymisation un outil évolutif couvrant aussi les secrets techniques.

<sub>Commits : [aa9ca54](https://github.com/Cydral/Dlib-Transformer-extensions/commit/aa9ca546212d25b19869e1f36462f89a87890771) [af5c811](https://github.com/Cydral/Dlib-Transformer-extensions/commit/af5c8113dd56e7326d71178c7e84555922a5bbbc)</sub>

### 20 novembre 2026

**Génération plus rapide des petits passes (quelques jetons) pour les décodeurs hybrides et les mélanges d'experts, et catalogue filtré selon la version d'Albireo**
- *Moteur CPU (qkernels, runtime)* : plusieurs produits de matrices indépendants d'une même couche sont calculés dans une seule section parallèle du pool de threads (qk_matmul_group, résultats identiques bit à bit), ce qui ramène environ 800 sections par jeton à 260 pour Olala 1.0 mini 7A1B lors de la génération et des passes de moins de 8 jetons.
- *Mélanges d'experts (autres architectures)* : les portes et les premiers produits des experts, puis leurs seconds produits, sont groupés de la même façon ; les prompts longs gardent le calcul expert par expert.
- *Offload (CUDA, code hôte dlib)* : un groupe de produits est accepté par le périphérique quand il laisse tout au processeur sans rien mesurer ; sinon, retour au calcul produit par produit (OpenVINO ne groupe rien, car il mesure chaque produit).
- *Catalogue (Albireo)* : une entrée peut indiquer dans « since » la première version d'Albireo capable de servir son modèle ; une version plus ancienne ne le liste ni ne le télécharge, mais garde le catalogue signé complet pour que la version suivante après une mise à jour le retrouve (Olala 1.0 mini 7A1B : depuis 1.0.26).

➜ Cap : l'auteur réduit le coût de synchronisation des threads pour rendre la génération sur CPU plus fluide avec des modèles à experts, tout en préparant des mises à jour d'Albireo où les modèles du catalogue évoluent plus vite que les versions installées.

<sub>Commits : [7d775a1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7d775a1da6caf29c9cbfe03124c5ced3463d67e5)</sub>

### 19 novembre 2026

**Support d'Olala 1.0 mini (décodeur hybride Mamba-3 / attention différentielle / experts latents) et conversion des poids safetensors en GGUF**
- *dlib (moteur d'exécution, `runtime_transformer`)* : on peut désormais charger et faire tourner un modèle hybride de la famille olala depuis un fichier GGUF, token par token (couches Mamba-3 à états persistants, attention différentielle à clés/valeurs en produits tensoriels, experts dans un espace latent, mises à jour « géodésiques » du flux résiduel). Limites : le contexte ne glisse pas (`step()` lève une erreur quand la capacité est atteinte), pas de sauvegarde en archive, pas d'import dans le réseau gabarit.
- *dlib (tensor_tools, CPU et CUDA)* : deux nouvelles opérations, `geodesic_update` (rotation de l'état caché sur sa sphère vers la sortie d'un bloc) et `mamba3_step` (un pas de couche Mamba-3 multi-entrées/sorties), avec noyaux GPU vérifiés contre le CPU dans les tests.
- *dlib (GGUF et gabarits de chat)* : reconnaissance de l'architecture olala et de sa géométrie, nom lisible du format de quantification d'un fichier (`gguf_quantization_name`), et nouveau gabarit de chat « channels » (tours ChatML à canaux nommés, instructions lues dans le gabarit du modèle, réponse extraite du canal final).
- *slm_safetensors_to_gguf.py (outil autonome, numpy seul)* : on peut télécharger un checkpoint depuis Hugging Face (reprise, vérification SHA-256), le convertir en GGUF (f32, f16, bf16, q8_0, q6_k, q5_k_m, q4_k_m), puis vérifier, inspecter et comparer les fichiers ; les tenseurs que le format arrondirait à zéro sont gardés en BF16, et les variantes affinées (summarise, translate) sont gérées.

➜ Cap : l'auteur ouvre son moteur d'inférence aux architectures hybrides non-Transformer et fournit toute la chaîne, des poids ouverts au GGUF vérifié puis à l'exécution, pour pouvoir suivre rapidement les modèles publiés.

<sub>Commits : [966c178](https://github.com/Cydral/Dlib-Transformer-extensions/commit/966c1789dd006aa68d8f78b777898264d59ca2f9)</sub>

### 18 novembre 2026

**Albireo 1.0.25 : modèles et mises à jour servis depuis un seul endroit, et briques d'ingénierie pour décodeurs hybrides (Mamba-3, attention différentielle)**
- *Albireo (service)* : les modèles se téléchargent uniquement depuis le hub Hugging Face, avec trois essais par segment, reprise des octets déjà reçus, et un arrêt explicite (« download_unavailable ») si une adresse ne publie plus son fichier, expliqué dans cinq langues.
- *Albireo (distribution)* : le catalogue signé, le flux de mises à jour et l'installateur sont lus dans un seul dossier du site de Cydral Technology, sans compte ni mot de passe ; les versions jusqu'à 1.0.24 doivent être mises à jour une fois à la main.
- *Albireo (catalogue)* : DeepSeek-R1 Distill Llama 8B rejoint le catalogue de modèles.
- *Moteur (Mamba-3, Tensor Product Attention, attention différentielle)* : le moteur sait désormais calculer la récurrence d'une couche Mamba-3 (avec un état copiable comme instantané d'une séquence), construire les requêtes/clés/valeurs factorisées de Tensor Product Attention et combiner les deux cartes de l'attention différentielle, le tout validé par des résultats de référence (210 tableaux) ; ces briques ne sont pas encore branchées au runtime.

➜ Cap : l'auteur verrouille la distribution (source unique, signée, sur son propre site) tout en préparant le moteur à accueillir des modèles hybrides au-delà des transformeurs classiques.

<sub>Commits : [e1a7f58](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e1a7f588802892ab10e44899df00ec35dcacfb68) [5fe0596](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5fe05967463a8afb481ba20fc8156ef6334555ec)</sub>

### 17 novembre 2026

**Détection des données personnelles : colonnes étiquetées, étiquettes de champ suivantes et lieu de naissance multilingue**
- *dlib/privacy (pii_detector)* : dans un tableau, l'intitulé d'une colonne de noms ou de lieux (« Prénom », « Ville ») prime désormais sur la lecture d'une ligne entière : « Sophie » après un numéro reste une personne, « Angers » sous « Ville » reste un lieu et non une adresse.
- *dlib/privacy (pii_detector)* : les mots qui ouvrent l'étiquette du champ suivant (« Née le : », « Geboren am: », « DOB: ») ne sont plus avalés dans le nom qui précède, quelle que soit la lecture d'un reconnaisseur externe.
- *dlib/privacy (lexiques)* : « born on » (date) et « born in » (lieu) rejoignent les étiquettes connues ; après une date de naissance (« Nato il: », « Nata il: », « Née le : »), un « à : » ou « a: » sur la ligne suivante ou après une tabulation est reconnu comme lieu de naissance (« a: Peschici »), et non comme destinataire.

➜ Cap : le projet affine sa pseudonymisation de documents structurés (tableaux, fiches, formulaires) et élargit sa couverture multilingue (français, italien, allemand, anglais), en rendant la détection plus fiable face aux erreurs des reconnaisseurs appris.

<sub>Commits : [f4b08f9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f4b08f942a52609d9844420fe129379c4f1d0376) [d653a76](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d653a7601e112960296e2af7e8d08bc1edb83ed2) [9a46c6f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/9a46c6f1ef64026051b07ec096dd9981d9071c8f) [cb26700](https://github.com/Cydral/Dlib-Transformer-extensions/commit/cb2670093daebb3483e2a9a54ce9a40bc9a7e084)</sub>

### 16 novembre 2026

**Réglage automatique du tagger de données personnelles et reconnaissance des étiquettes de colonnes en camelCase**
- *slm_document_anonymizer_ex (commande tune-tagger)* : on peut lancer une recherche automatique (via dlib::find_max_global()) du C, de la pénalité sur les entités manquées et de la taille du hachage des traits du tagger SVM (le modèle qui étiquette les mots). Chaque essai est noté sur un jeu de développement, seul et dans le détecteur complet, et l'outil affiche la ligne train-tagger optimale ; un journal --log permet de reprendre une recherche interrompue.
- *slm_document_anonymizer_ex (train-tagger)* : de nouvelles options --loss, --bits et --epsilon permettent de régler la pénalité sur les entités, la taille du hachage et la tolérance d'arrêt de l'entraînement.
- *dlib/privacy (pii_detector)* : les en-têtes de CSV, tableaux ou feuilles et les clés d'enregistrements écrits en camelCase ou en un seul mot (FirstName, DateOfBirth, ZIPCode, firstname) sont désormais compris comme first_name, et leurs colonnes sont typées (personne, date, lieu, téléphone, identifiant…).
- *dlib/privacy (pii_detector)* : quand un nom reconnu est en partie pris par une autre valeur (ex. « Venturi » vu comme ville ailleurs), ses autres mots restent remplacés s'ils ne sont pas tous des mots courants, si bien qu'un prénom ne reste plus lisible à côté d'un nom de famille lu comme ville.

➜ Cap : l'auteur passe d'un réglage manuel à un réglage mesuré et reproductible des modèles appris, tout en renforçant la fiabilité de l'anonymisation sur des données tabulaires réelles.

<sub>Commits : [7935358](https://github.com/Cydral/Dlib-Transformer-extensions/commit/79353583137a1935daf06e23889ce91d35114bdc)</sub>

### 15 novembre 2026

**Pas de nouveauté fonctionnelle** : correctif interne sous Windows dans le backend NPU de dlib. Les variables d'environnement (dont le dossier de cache) sont désormais lues directement dans le bloc de variables du processus, plutôt que dans la copie propre à chaque runtime C.

<sub>Commits : [810e816](https://github.com/Cydral/Dlib-Transformer-extensions/commit/810e8164f882a9489e6f4aa08318b1355df2680f) [c5b6a63](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c5b6a63e279a005b5a87f626e6575bcb093a7e96) [dd858d5](https://github.com/Cydral/Dlib-Transformer-extensions/commit/dd858d52d06252c95db56e9b6c524b680139a7a9) [bf34240](https://github.com/Cydral/Dlib-Transformer-extensions/commit/bf34240dddcb5bf2118bd963bf80463f2e4456c1) [37c6304](https://github.com/Cydral/Dlib-Transformer-extensions/commit/37c63045dd8644b532fb09b05a36b774f04cb5eb) [3bea372](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3bea3728ff784ba047c3ef4d0c296c1e3ea902b1)</sub>

### 13 novembre 2026

**Moteur Albireo : copies de poids stabilisées sur carte saturée, graphe OpenVINO complet et lecture plus rapide des quantifications K sur GPU**
- *Albireo (moteur GPU, tensor_backend)* : après un manque de mémoire sur la carte, les copies de poids restent plafonnées à ce qui a tenu, et ce plafond remonte seul quand la carte montre durablement de la marge, ce qui évite de recopier sans cesse les mêmes ~1,1 Go (cas mesuré : Mistral Small 3.2 24B sur 12 Go, 184 reprises sur un prompt de 6 888 tokens, 2,5 tokens/s).
- *Albireo (moteur OpenVINO)* : un modèle dense (llama, mistral, qwen, granite, phi3, y compris embeddings) tourne désormais comme un seul graphe OpenVINO, sur processeur ou carte graphique, avec réglage `graph` (auto, on, off), poids compressés en 4 ou 8 bits et cache mémoire-mappé pour ne garder les poids qu'une fois.
- *dlib (CUDA, GGUF)* : les produits matrice-vecteur pour les formats Q4_K et Q6_K utilisent un nouveau noyau où les 32 threads d'un warp (groupe de threads GPU) lisent les blocs de poids en accès contigus, avec un résultat identique quel que soit le nombre de tokens traités ensemble.
- *Albireo (statistiques et doc)* : les statistiques du périphérique exposent le plafond des copies (`card_cap_bytes`), documenté dans le README et l'API OpenAPI.
➜ Cap : l'auteur vise à faire tourner de gros modèles quantifiés de façon fluide sur du matériel modeste (portables à 12 Go, processeurs Intel), en traquant les ralentissements mémoire et en unifiant l'exécution via OpenVINO.

<sub>Commits : [b9c7ab2](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b9c7ab223bd121219e72fa455860e5e46f1694b2) [2b792c7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2b792c793a20913f2960ab87e9a22a796985a79a) [17853cc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/17853ccd3cf5856b95b8a229964a910fd162d1c3) [53ddfe4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/53ddfe400936a99f24d8d57e777d95f2aa6e30ff)</sub>

### 12 novembre 2026

**Covariance de vecteurs à oubli exponentiel dans dlib, moteur Albireo qui gère la mémoire de la carte graphique, modèle d'arrière-plan par défaut**
- *dlib (statistics)* : nouvelle classe `running_covariance_decayed` qui calcule en continu la moyenne, la covariance et la corrélation d'un flux de vecteurs en donnant moins de poids aux anciennes données (demi-vie réglable), avec sérialisation et résultats exactement symétriques.
- *Albireo (moteur)* : les copies de poids sur la carte graphique restent dans la mémoire réellement libre : le moteur relit cette mémoire toutes les 0,25 s, retire des copies si elle manque et les remet quand elle revient, ce qui évite de forcer le calcul sur le processeur (0,5 à 0,8 jeton/s observés sur un modèle 24B avec 12 Go).
- *Albireo (moteur)* : sous Windows, le garde des clés et valeurs compte les copies présentes sur la carte comme de la place disponible, ce qui évite de refuser un long prompt (6 000 jetons refusés à 4 096 positions auparavant).
- *Albireo (service)* : sans les modèles de l'installateur complet, le modèle de langage par défaut du catalogue, une fois installé, sert de modèle intégré pour les tâches de fond (titres, résumés, mémoire, descriptions d'images), et reste chargé.

➜ Cap : l'auteur rend l'exécution de gros modèles locaux robuste sur des cartes graphiques modestes et des installations allégées, tout en enrichissant dlib d'outils statistiques en flux continu.

<sub>Commits : [e7e7871](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e7e7871f22852247c7c56376538eac7db3142658) [ea411fb](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ea411fb85234c006f33eb155d01e596b8fdd830f) [322dc8f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/322dc8fe3f16ae57cce9bf706f301ef7da1e9db9) [a0abd20](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a0abd20dc76f6848f28e14117b7744b0fe641d2e)</sub>

### 11 novembre 2026

**Albireo 1.0.14 à 1.0.17, Pseudalis 1.0.11 : Mistral Small 3.2 et tool calls plus robustes, fenêtre de discussion au contexte du modèle, agent anti-boucle, anonymisation plus fine**

- *Albireo (moteur et catalogue)* : on peut installer Mistral Small 3.2 24B ; les appels d'outils de Mistral et Granite sont lus jusqu'au bout, même quand le code des arguments contient des guillemets non échappés ou des accolades ; Qwen3-VL 4B Instruct devient le modèle livré par défaut.
- *Albireo (GPU)* : les biais, les produits matrice-vecteur sur plusieurs tokens et l'attention répartie sur la carte tournent sans les moteurs précompilés de cuDNN (les couches de Qwen2.5 ne retombent plus sur le processeur), avec une lecture des poids plus rapide pour 2 à 8 tokens à la fois ; la garde mémoire des clés/valeurs ne compte plus les poids que la carte calcule, ce qui évite un faux « ne tient pas en mémoire » sur Mistral 24B.
- *Albireo (application web)* : la fenêtre d'une discussion prend tout le contexte du modèle, avec une barre de contexte et un résumé automatique des échanges anciens au-delà de la moitié ; les boutons Agent, Web et raisonnement profond suivent les capacités vérifiées de chaque modèle (Qwen2.5 Coder perd les outils) ; l'agent s'arrête s'il répète ses recherches et répond avec ce qu'il a ; tout effacer réinitialise aussi mémoire, nom et instructions globales.
- *Pseudalis (anonymisation)* : détection de numéros de médecins (LANR, BSNR, GMC, ordres), sécu espagnole, numéro NHS, fin de validité de carte (07/29), nationalités en italien, espagnol et allemand, et colonnes de sexe, de noms ou de villes déduites dans les CSV sans en-tête, avec moins de faux positifs sur le code et les chiffres.

➜ Cap : fiabiliser l'usage local de modèles de petite taille (outils, mémoire, contexte long) en validant chaque modèle un par un plutôt qu'en supposant ses capacités.

<sub>Commits : [2f67de2](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2f67de2537e690bb5b3f08012f7a7207f0b788e6) [325ad43](https://github.com/Cydral/Dlib-Transformer-extensions/commit/325ad43c105d389d121a83e70c126034f35ee587) [1a77523](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1a77523fa48a818e39e352fde26502dc140af932) [5a368fe](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5a368fef6ca41c79816867a22307dc55177113c8) [1a7f12a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1a7f12aaa2137a6373dca1d39f9a5bc82ed5f6bc) [40bd030](https://github.com/Cydral/Dlib-Transformer-extensions/commit/40bd03026e0bc235dde40b5bc21a6f38cf86c456) [05ec1d9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/05ec1d9ac3d480dabc1c228e54397853a4cd9ba5) [320ae18](https://github.com/Cydral/Dlib-Transformer-extensions/commit/320ae18f123db21ddab7a2d50a7ac669625a14c4) [5cdbb75](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5cdbb7518605d49d98aadf8a59fffd8b6989b24a) [781f550](https://github.com/Cydral/Dlib-Transformer-extensions/commit/781f550093e0ad7f1dfad2d20bf56970eb7fdba2) [ebda431](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ebda431fefa35f0af891d96fdba1bf3c62490e21)</sub>

### 10 novembre 2026

**Colonnes imposées dans les CSV, adresses IP IPv4/IPv6 mélangées et encodage Windows-1252 restitué à l'anonymisation de documents; prompts en entiers 8 bits et décodage spéculatif dans le moteur**
- *dlib (privacy, document_anonymizer)* : on peut nommer des colonnes de fichiers délimités (CSV, TSV) dont toutes les valeurs sont des données personnelles d'un type donné (nom, e-mail, identifiant, etc.) ; elles sont remplacées entières par un substitut, sans détection, même sous un titre, après une ligne `sep=;` d'Excel, ou dans un fichier à une seule colonne, et un texte sans extension CSV est lu comme tel si son en-tête et les deux lignes suivantes ont le même nombre de séparateurs.
- *dlib (pii_detector)* : `learn_value()` enregistre une valeur de type connu sans la lire, si bien que les autres cellules du fichier (un commentaire citant un client) la masquent aussi ; une cellule sans guillemets garde ses guillemets littéraux, et l'étiquette à gauche d'une cellule ne type plus un nom d'en-tête.
- *dlib (colonnes IP)* : une colonne de type IP accepte IPv4 et IPv6 mélangées ; chaque adresse reçoit le substitut de sa forme en gardant préfixe, crochets, port ou zone, et une écriture non canonique reçoit un code opaque pour la valeur entière, restituée à l'identique ; IPV4 et IPV6 sont refusés comme types de colonne (v1.0.10), seul IP existant.
- *dlib (encodage)* : le rapport indique l'encodage du fichier d'origine (`encoding`), et `set_ascii_windows_1252()` permet de restituer en Windows-1252 un CSV devenu ASCII pur après protection, au lieu de UTF-8.
- *engine (qkernels, sampler)* : les prompts de 8 tokens ou plus se calculent en entiers 8 bits pour les poids Q4_0, Q4_K, Q5_K, Q6_K (et Q8_0 avec VNNI), soit 230 contre 126 tokens/s sur Qwen3 0.6B avec AVX-VNNI ; le moteur propose aussi des brouillons de 0 à 6 tokens (4 par défaut) tirés des répétitions du contexte, vérifiés par échantillonnage spéculatif, pour écrire plusieurs tokens par étape. Le diff du moteur étant tronqué, la vérification et l'intégration complètes ne sont pas visibles.
➜ Cap : l'auteur rend l'anonymisation de fichiers structurés déterministe et réversible pour des exports de bases réels, et accélère en parallèle l'inférence CPU (prompts, décodage spéculatif).

<sub>Commits : [b2d9bf4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b2d9bf4a5effb3c0bbdf0f8f206aeabb9fbc76f1) [6d0115b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6d0115b19b4e21a820b4ccc24c497136069f02e4) [66646ac](https://github.com/Cydral/Dlib-Transformer-extensions/commit/66646ac29d9f0cdab11b123910712e4e5c6bb252) [d94702f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d94702f1ad3874034ad3d9a2de610d6be134adf7) [1c9318d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1c9318d5441c3d88abdd6d2d1fdeb643d597d0d0) [afa56f7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/afa56f764d1cffb011b7344b68eeb1902aef45af) [5408cbc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5408cbc6cdc015db9fadd675f142e5a4bd87368b) [686226f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/686226f631850ba3c199343634affa4dd13d0a02)</sub>

### 9 novembre 2026

**Attention paginée sur GPU pour la génération, et mémoire clés/valeurs rangée en pages (demi-précision ou 8 bits)**
- *dlib (tt::paged_kv_store, paged_kv_gather, paged_attention)* : on peut désormais stocker les clés et valeurs d'un décodeur dans des pages (blocs de positions consécutives), en demi-précision ou en entiers 8 bits (clés tournées pour mieux encaisser les valeurs extrêmes), puis calculer l'attention directement dessus, sur CPU ou CUDA, pour des têtes de 32 à 256 valeurs et plusieurs têtes de requête par tête de clé/valeur.
- *dlib (tt::rope_rows)* : nouvelle opération qui applique les positions rotatives (RoPE, encodage de position par rotation de paires de valeurs) à des lignes, en paires de type NeoX ou adjacentes, sur CPU et GPU.
- *dlib (CUDA)* : lors d'une génération d'une seule réponse, l'attention découpe les positions en tranches fusionnées ensuite, pour que la carte ne reste pas à moitié inactive ; les lancements de silu_multiply et rope_rows évitent aussi un calcul d'occupation payé à chaque couche.
- *dlib (détecteur de données personnelles)* : la précédence des canaux est précisée selon le code (motifs utilisateur et scanners validés d'abord, termes utilisateur au rang des valeurs de leur type), et les tests vérifient les clés de contrôle des cartes bancaires et des numéros de sécurité sociale, Corse comprise.
➜ Cap : l'auteur déporte toute la mémoire d'attention de la génération sur la carte graphique, avec un cache compressé en 8 bits, pour faire tourner des modèles plus longtemps sans repasser par le processeur.

<sub>Commits : [61da899](https://github.com/Cydral/Dlib-Transformer-extensions/commit/61da8998b90ecc17c887b54aba3c191b25582328) [725b9e9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/725b9e9f47b937563feb6dc35e6d1ce6cc139ba1) [ca9b33d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ca9b33dad84901e1498de027784d6f28713b8c17) [a939cfc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a939cfcea3cf81bb1ded2e10a727904b0a5ae3b4)</sub>

### 8 novembre 2026

**Moyenne glissante des poids pour l'entraînement des modèles de raisonnement, protection de documents sans balises, et contexte mémoire adapté pour le moteur d'inférence**
- *dlib (dnn)* : `visit_learnable_parameters()` parcourt tous les poids d'un réseau, y compris ceux des sous-réseaux internes (modules hrm, experts moe, etc.), et `parameter_average` en garde une moyenne exponentielle (une moyenne qui lisse les derniers pas d'entraînement), échangeable avec le réseau le temps d'une mesure et sérialisable.
- *exemples slm_hrm_sudoku / slm_hrm_arc_puzzle* : les mesures et les modèles sauvegardés lisent désormais cette moyenne (`--ema`, 0.999 par défaut, adaptée à la taille du lot), ce qui limite l'effondrement tardif sur petit jeu de données ; `--patience N` arrête l'entraînement sans meilleur taux, et l'ancien point de reprise n'est plus lisible.
- *dlib (privacy) / Pseudalis* : les documents (texte, Office, PDF) peuvent être protégés en écrivant des valeurs de remplacement à la place des balises (`set_untagged_text`), restaurées via un résolveur ; à la restauration sans l'original, les textes écrits à la place des images sont retirés (`set_picture_text_finder`) et comptés dans le rapport.
- *dlib (privacy) / détection* : les documents techniques sont mieux lus — versions de logiciels non prises pour des dates, produits, ports et références laissés intacts, domaines des e-mails signalés comme adresses web, ligatures PDF reconstituées.
- *Albireo* : le cache des clés et valeurs peut être stocké sur 8 bits (réglage `kv_type`), avec un contexte calé sur l'entraînement du modèle et borné par la mémoire disponible, et l'attention est répartie entre les threads pour la génération d'une seule réponse.

➜ Cap : l'auteur rend les entraînements sur petits jeux plus stables et rend son moteur local plus sobre en mémoire, tout en ancrant la protection de données dans l'usage réel (documents techniques, restauration sans original).

<sub>Commits : [75d4376](https://github.com/Cydral/Dlib-Transformer-extensions/commit/75d437663315168dfeec875a7821c67dfeea2f24) [0bf2814](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0bf281479a3645a9c6db9370a6ab99e6b958a902) [5c2d401](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5c2d401fda50058cff7aef12fb59a3ab2a89d977) [0503bcb](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0503bcb24783bc9fa597b13d3b3b93ab2e5ca5fd) [6e24fac](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6e24fac87c70489b321936788bab95a8a25a279e) [12f383f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/12f383f4d2c52893372a7c541c8bcf2ec161cf0d) [76188fb](https://github.com/Cydral/Dlib-Transformer-extensions/commit/76188fbf152802db149f8bbdd7a8e430c62620eb) [3cf725e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3cf725e5e195ef405a748f4b03f9399982b8d5fc) [fccf819](https://github.com/Cydral/Dlib-Transformer-extensions/commit/fccf819b05acaff503a11dae648649402b3ad669) [184ea00](https://github.com/Cydral/Dlib-Transformer-extensions/commit/184ea009370a2cd547bbd65d3f518279de2e2671)</sub>

### 6 novembre 2026

**Les modèles qui raisonnent avant de répondre sont bornés et protégés des boucles, la détection de données personnelles ignore les mots génériques, et un compresseur de texte est mesuré sur enwik9**
- *Albireo (moteur et formats de chat)* : un modèle « Thinking » (Qwen3, Qwen3-VL, Foundation-Sec-8B-Reasoning) peut répondre directement sans raisonner, ou avec un budget de raisonnement en tokens (`reasoning_budget`), le moteur écrivant lui-même la fin du raisonnement ; un raisonnement ou une réponse qui tourne en boucle est coupé (fin de réponse signalée « repetition »).
- *Albireo (échantillonnage et modèles)* : sans réglage de la requête, chaque famille de modèles reçoit les paramètres de génération conseillés par ses auteurs (température, top-p, top-k, pénalités) ; Foundation-Sec 1.1 8B et CyberSecQwen-4B sont pris en charge avec leurs gabarits de dialogue, et Qwen3-VL-30B-A3B-Thinking remplace Qwen3 8B et 30B A3B au catalogue.
- *Albireo (interface web)* : raisonnement profond, agent et accès web repartent désactivés dans chaque nouvelle discussion, qui garde ses propres réglages ; l'agent et le web dépendent du raisonnement profond pour les modèles qui raisonnent.
- *Albireo (couches sur carte)* : avant de lancer les couches d'un modèle sur la carte, un test supplémentaire sur 64 tokens vérifie les produits par tuiles, en plus du test sur 8 tokens.
- *Pseudalis (anonymisation, dlib)* : le détecteur laisse lisibles les mots génériques (rôles, produits, acronymes techniques, vocabulaire d'appels d'offres), ignore les identifiants de vulnérabilités publiques (CVE…), retrouve en majuscules l'acronyme qu'une organisation définit entre parenthèses, et rattache un nom lié à une personne par « et » même quand le modèle n'est que faiblement sûr ; l'application affiche en plus le texte protégé coloré par type de valeur.
- *Compresseur de tokens (exemples)* : mesure sur enwik9, 117 169 624 octets d'archive (0,937 bit par octet), restitués à l'octet près par un décompresseur de 7 Mo, environ 25 h dans chaque sens sur un seul cœur.

➜ Cap : l'auteur fiabilise l'exécution locale de modèles à raisonnement (budget, boucles, réglages fidèles aux auteurs) et affine l'anonymisation de documents professionnels multilingues, tout en chiffrant un compresseur par prédiction.

<sub>Commits : [6eceac7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6eceac7c7f0a40c2e02a5e5e0c812d5c866061e2) [d37150a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d37150a1aa337ee69805368cc2b6d6649ba08493) [c5cb00e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c5cb00e2a4a3caf2d556e3c0922d6542de3c0970) [3fdb96f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3fdb96f817635aa92f3a080beb2f47aa7177bb20) [4f433b7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4f433b7fee6cad8a81e0814e285e47b8a16f13a5) [f0f9f91](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f0f9f917f132129dfe6f543308410f7fa4e433e8) [8743fcd](https://github.com/Cydral/Dlib-Transformer-extensions/commit/8743fcd90874f9e503a43ed4350fb6b0bb55e15b)</sub>

### 5 novembre 2026

**Opérations sur poids quantifiés GGUF dans dlib (GPU ou CPU), et termes imposés dans le détecteur d'anonymisation**
- *dlib (tt::gguf_matvec, tt::gguf_dequantize)* : on peut multiplier des activations directement par une matrice de poids restée dans son format GGUF compressé (F32, F16, BF16, Q4/Q5/Q8, IQ4_NL, Q4_K, Q5_K, Q6_K), sur carte CUDA ou processeur, ou la convertir en flottants pour cuBLAS.
- *dlib (tt::rms_norm_rows, tt::silu_multiply)* : on dispose des briques d'une couche de décodeur (normalisation RMS, porte SwiGLU), donc d'une passe avant sur GPU sans quitter dlib.
- *pii_detector (dlib/privacy)* : on peut imposer une liste de termes (nom de projet, de contrat, de client) toujours remplacés par leur type avant toute autre détection, avec option de casse et d'accents, via l'option --terms de l'exemple d'anonymiseur.
- *pii_detector (dlib/privacy)* : les noms reliés par « et / and / y / e » ou « & » sont mieux gérés : deux organisations ou personnes accolées restent deux valeurs, et un nom coordonné (« Clifford & Chance », « Dupont et Martin ») est complété ou rattaché correctement.

➜ Cap : l'auteur rapproche l'exécution de modèles quantifiés au plus près du GPU (poids gardés compressés, couches entières sur la carte) tout en affinant la précision et le contrôle de l'anonymisation multilingue.

<sub>Commits : [be7fb7e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/be7fb7eb59c8f037ce6bb2de15076e7c404dc96c) [dda6f44](https://github.com/Cydral/Dlib-Transformer-extensions/commit/dda6f444ed70f8e1bb82a99280d410efda1325fa) [b6cc186](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b6cc186f3fcb52cec6ad50ea8ca9306ba5e5f3e4) [692152a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/692152a74aa3fc87eb01d2e97a794a1c5763b2fc) [18b54ed](https://github.com/Cydral/Dlib-Transformer-extensions/commit/18b54ed510a3e4b040ec28dc510620abd1552cb6) [ddfa30c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ddfa30c65aaf075a5de159195fa36c10a96b43df)</sub>

### 4 novembre 2026

**Détection des données personnelles étendue à l'italien, l'espagnol et l'allemand, en plus du français et de l'anglais**
- *Pseudalis (détecteur de données personnelles)* : on peut désormais repérer, dans des textes italiens, espagnols et allemands, les dates ("3 aprile 2024", "5 de mayo de 2024", "12. März 2024"), civilités (Sig.ra, Sra., Herrn), téléphones, plaques d'immatriculation, références de dossier et numéros de TVA vérifiés par clé de contrôle (partita IVA, CIF, USt-IdNr.).
- *Pseudalis (pseudonymisation)* : les dates de ces langues sont pseudonymisées puis restaurées à l'identique, car leur format (point, « de », « 1° ») est conservé dans la balise, de façon compatible avec les anciennes balises françaises et anglaises.
- *Pseudalis (détecteur de données personnelles)* : moins de faux positifs : les lois et sigles en majuscules (RGPD, DSGVO, ISO 27001), régions, formules de politesse et mots courants ne sont plus pris pour des personnes ou des lieux ; en revanche, les profils de réseaux sociaux sans « https:// » (« linkedin.com/in/… »), les formes juridiques à points (S.r.l., S.A.), l'étage et la porte d'une adresse espagnole et les services publics allemands avec leur ville sont reconnus.
- *Générateur de données synthétiques et exemple d'anonymiseur de documents* : le générateur produit par défaut des données d'entraînement dans les cinq langues, à parts égales, avec un découpage par langue possible ; les modèles d'étiquetage compilés dans l'exemple sont réentraînés dessus (100 000 exemples).

➜ Cap : l'auteur transforme un anonymiseur centré sur le français et l'anglais en outil européen multilingue, où les règles, les contrôles de validité et les modèles appris progressent ensemble langue par langue.

<sub>Commits : [44b1031](https://github.com/Cydral/Dlib-Transformer-extensions/commit/44b10310fc987140a6bdd0efca8e6b154a8bca76) [86788a5](https://github.com/Cydral/Dlib-Transformer-extensions/commit/86788a5260967edbf00818b415bb6d0e4f5115bc)</sub>

### 3 novembre 2026

**Pseudalis anonymise désormais aussi les noms de fichiers et les propriétés des documents, avec restauration, et Albireo choisit mieux son moteur de calcul**

- *Bibliothèque privacy (dlib)* : on peut remplacer noms de fichiers et valeurs sensibles par des substituts lisibles, sans balise visible (« Contrat Jean Dupont » devient « Contrat » suivi d'un faux nom, les dates sont décalées dans leur format), puis les restaurer grâce à une table de correspondance fournie par l'appelant (pseudonymizer::substitute, find_substitutes, anonymize_name/restore_name).
- *Documents Word/Excel/PowerPoint* : les propriétés (titre, auteur, société, etc.) sont anonymisées par substituts au lieu d'être laissées de côté ou balisées, et remises à l'identique à la restauration ; le rapport liste chaque substitut et sa balise.
- *PDF* : le titre, l'auteur, le sujet, les mots-clés et le créateur sont désormais lus, anonymisés et restaurés, alors qu'ils étaient auparavant supprimés (le PDF réécrit peut écrire un dictionnaire d'informations en UTF-16).
- *Albireo / Pseudalis (hors diff de code)* : d'après les messages de commit seulement, le moteur choisit automatiquement l'accélérateur (carte NVIDIA, NPU/GPU Intel), mesure les moteurs quand le service est inactif, retombe sur les sources officielles si l'espace de publication échoue, et gère Foundation-Sec 8B Reasoning ; Pseudalis remplace WinFsp par deux lecteurs sans pilote et traite des dossiers entiers, des fichiers texte de toute extension, et publie via GitHub.

➜ Cap : rendre la protection des données personnelles complète et réversible jusque dans les métadonnées et les noms de fichiers, tout en fiabilisant le déploiement local des modèles.

<sub>Commits : [d93f497](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d93f497283494ad2d61933c02afa3e5e716388d4) [d2590fc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d2590fc26b7af3cc6f8daa20e1310d3081a96fcc) [a1076dd](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a1076ddcf23d422b13059884f4b5b465ea5c8f3a) [4b68994](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4b68994b1e27ef01f86767713eda58d1a52afb8b) [5ed6b9a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5ed6b9ab2e64ceb7a6e3e4618e4b764ace9bd4f0) [314c498](https://github.com/Cydral/Dlib-Transformer-extensions/commit/314c498cde82c6998eda6c0e2f06861c5cc005c8) [20e40ad](https://github.com/Cydral/Dlib-Transformer-extensions/commit/20e40adfd30e4ab666a9152209880586a8791f1f) [22b0b29](https://github.com/Cydral/Dlib-Transformer-extensions/commit/22b0b291a3dd49b61cf43a5555116f1fea6f7166) [62b7c83](https://github.com/Cydral/Dlib-Transformer-extensions/commit/62b7c83f889033a37b761de900d80fb93c206633)</sub>

### 2 novembre 2026

**Anonymisation de PDF avec mise en page conservée, description des images, détection par la CPU et nouveau service Pseudalis**

- *Dlib (documents/privacy)* : un PDF anonymisé garde désormais ses pages (graphiques, tableaux, couleurs), le texte est redessiné en place avec des polices standard et les images deviennent des cases grises ; un « descripteur » d'images fourni par l'appelant peut y écrire un texte, aussi dans Word et PowerPoint, et l'option `--pdf-text-only` garde l'ancien mode texte seul.
- *Dlib (privacy)* : la détection d'informations personnelles lit les textes longs par morceaux, gère plusieurs appelants simultanés sur le modèle de spans, reconnaît les adresses coupées dans les cellules de tableaux et les prénoms lus à tort comme villes, et un module `pii_recognizers` réunit le chargement des modèles (tiny ou small) et leur combinaison avec l'étiqueteur.
- *Dlib (simd)* : `get_cpu_features()` détecte les extensions du processeur (SSE à AVX-512, VNNI, NEON), avec `DLIB_DISABLE_CPU_FEATURES` pour tester chaque chemin de code sur une même machine.
- *slm_tok_predictive_compressor_ex* : le compresseur choisit ses noyaux grâce à cette détection et gagne des noyaux AVX2 (produits d'octets pour poids ≤ 63, softmax, portes, normalisations), sans changer le format des archives.

➜ Cap : l'auteur transforme sa bibliothèque d'anonymisation en outil de protection de documents réels, avec fidélité visuelle, robustesse mémoire et service Windows, tout en optimisant le calcul portable sur le processeur.

Note : les commits mentionnent aussi des changements sur Albireo (téléchargements par lien public, recherche web Brave puis Wikipedia seule, brouillons, 100 étapes en mode agent) et sur Pseudalis, mais leur code ne figure pas dans le diff visible, donc je ne les détaille pas.

<sub>Commits : [9566ec3](https://github.com/Cydral/Dlib-Transformer-extensions/commit/9566ec3db35a581a4499790b06fea86806a4fb0e) [a4ab2a8](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a4ab2a8a90e5a236d18f0247ba8a338bbc3314e7) [1322db3](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1322db334f7473fc703a91b3fb849ae50ca57db0) [ad8a5af](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ad8a5af95baa189bb8791f57abcfb6ca966bb70c) [fced2ff](https://github.com/Cydral/Dlib-Transformer-extensions/commit/fced2fff8f31bca492cb389f9b57932987b6df96) [48391a9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/48391a91172be0c41aaa01dbc2885b65783a681d)</sub>

### 1er novembre 2026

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

---

## Octobre 2026

**Cap du mois**

- **Produit local autonome (tendance la plus forte)** : l'auteur fait passer son travail d'une bibliothèque à un service complet : Albireo, avec serveur HTTPS compatible OpenAI, modèles Qwen3 fournis, installeur, mises à jour signées, partage du GPU entre modèles et application web avec mémoire des discussions. Le tout tourne sur un PC ordinaire, hors ligne.

- **Exploiter tout le matériel d'un PC grand public** : les opérations tensorielles de dlib sont routées vers le NPU (puce d'IA du processeur) et le GPU Intel via OpenVINO, chaque opération allant là où elle est mesurée la plus rapide, avec des noyaux CPU entiers (AVX-512, VNNI) qui donnent des résultats identiques. Le dernier ajout rend ces choix lisibles (`npu::unavailable_reason`).

- **Compresseur de texte livré comme outil** : le compresseur prédictif (réseau Transformer + modèles de contexte + codage arithmétique) gagne un tokenizer plus fin, des tables d'embeddings entraînées par le solveur et un réseau embarqué dans l'en-tête. L'auteur élague ce qui n'abaisse pas la taille des archives et vise les benchmarks de référence (enwik8/enwik9).

- **Outils concrets de confidentialité** : l'anonymiseur remplace de façon réversible les données personnelles de fichiers Word, Excel, PowerPoint, PDF et texte, puis les restaure avec la seule clé. Il devient multilingue (une quarantaine de pays), décale les dates vers le passé et existe en exécutable Windows autonome.

- **Reproduire fidèlement des résultats publiés (tendance en retrait)** : le modèle de raisonnement hiérarchique (HRM) est entraîné et évalué comme la référence sur Sudoku et ARC (supervision de chaque segment, vote entre variantes, notation stricte incluant la taille de la grille). Ce chantier est très actif jusqu'à mi-octobre, puis disparaît des entrées récentes.

### 31 octobre 2026

**Diagnostic de l'accélération NPU et lecture plus sûre des fichiers de modèles GGUF**
- *dlib (NPU)* : on peut désormais demander pourquoi un accélérateur a été écarté (`npu::unavailable_reason`) : « aucun périphérique NPU », message d'échec d'un plugin OpenVINO, runtime non démarré ou build sans NPU ; la même information apparaît aussi dans le rapport texte sous « missing ».
- *dlib (lecteur GGUF)* : un fichier de modèle GGUF endommagé est refusé avec une erreur claire au lieu de provoquer d'énormes allocations : nombres d'entrées et tailles de tableaux bornés d'après la taille réelle du fichier, alignement invalide rejeté, valeurs flottantes hors limites converties sans comportement indéfini.

➜ Cap : l'auteur rend le moteur local plus robuste face aux fichiers de modèles douteux et plus transparent sur le choix du matériel d'accélération (NPU, OpenVINO).

<sub>Commits : [81377e7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/81377e76567077605aa5d825a2c417e1b4a4481d)</sub>

### 30 octobre 2026

**Albireo partage le GPU entre modèles, lit les longs prompts bien plus vite, embarque ses propres modèles et gagne une mémoire des discussions**

- *Moteur (engine)* : plusieurs modèles se partagent la mémoire de l'appareil et un modèle inactif est déchargé une fois ses requêtes servies ; l'attention par tuiles (calcul par blocs de 64 tokens) réduit une question de projet de 228 s à 80 s sur deux cœurs, et de nouveaux moteurs CPU (AVX-512, AVX-VNNI) accélèrent les modèles quantifiés.
- *Modèles intégrés* : Albireo fournit ses propres Qwen3-1.7B et Qwen3-Embedding-0.6B, vérifiés et convertis à la compilation, installés avec l'installeur complet (mise à jour sur place possible) ; ils prennent en charge par défaut toute fonction sans modèle choisi et le travail de fond (titres, résumés) sans raisonnement.
- *Service (host)* : le serveur répond dès l'ouverture du port (état « starting », erreurs 503 avec Retry-After) au lieu d'échouer pendant un démarrage lent ; les conversations qui commencent par le même texte partagent leur cache, et le mot de passe du proxy est stocké à part.
- *Application web* : mémoire des discussions (hors privées), titres écrits par le modèle, fenêtre de recherche dans projets et discussions, export d'une réponse, suppression d'une question, compression des vieux échanges en résumé quand le contexte déborde, et pièces jointes limitées à ce que lit le modèle (image ou son refusés sinon).

➜ Cap : Albireo devient un produit local autonome et robuste — modèles fournis, installation et mise à jour propres, exécution rapide sur CPU ordinaire, avec une application web qui retient et organise les conversations.

<sub>Commits : [4abc6e9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4abc6e960054597f666afe392288d2d28e4f63be) [b3e676f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b3e676faf81440b7f062579d49dbce08742cba59) [b680be7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b680be7bd779a10cb7a05d09d403719fe2a4cc32)</sub>

### 29 octobre 2026

**Albireo : service Windows pour faire tourner des modèles de langage quantifiés en local, avec serveur HTTP(S) intégré à dlib**

- *Albireo* : on peut désormais faire tourner des modèles quantifiés (pesés en moins de bits) sur une machine Windows, via un service local en HTTPS à l'interface compatible OpenAI, avec moteurs CPU, AVX2, OpenVINO (NPU/GPU) et CUDA, calcul groupé de plusieurs clients, icône de notification, installeur, mises à jour signées et application web hors ligne en cinq langues.
- *dlib/external (httplib, Mbed TLS, SQLite)* : un projet dlib peut lier la cible `dlib::httplib` pour faire client et serveur HTTP/HTTPS, et SQLite (avec recherche plein texte FTS5) est désormais compilé dans dlib sans dépendance système.
- *dlib/data_io (GGUF)* : le lecteur de fichiers de modèles GGUF accepte le format BF16 et peut lire un fichier mappé en mémoire sans copie, avec contrôle des tailles de l'en-tête pour rejeter les fichiers corrompus.
- *dlib/tokenizer* : le découpage de texte (pré-tokenisation) reproduit exactement celui des familles gpt2, llama3, Qwen et Mistral (tekken), avec classes Unicode et normalisation NFC pour Qwen, et expose de quoi diffuser une génération token par token.

➜ Cap : l'auteur passe d'une bibliothèque de modèles à un produit local complet, installable et hors ligne, où l'inférence quantifiée sert d'API compatible OpenAI sur le poste de l'utilisateur.

<sub>Commits : [48f1b14](https://github.com/Cydral/Dlib-Transformer-extensions/commit/48f1b149cddf972eaf9a5b1b1248aa08b925a994) [186472a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/186472a73ddac15b719a1c3f1495da6533134f14) [6cfad58](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6cfad588dd5401635900ddf133847c3766d914e5)</sub>

### 26 octobre 2026

**Compresseur prédictif embarqué : nouveau réseau de quatre blocs, entraîné avec un tokenizer par classes de caractères et majuscules repliées**
- *slm_tok_predictive_compressor_ex* : le programme embarque désormais un réseau de quatre blocs de largeur 256, entraîné sur du texte encyclopédique et quantifié sur 6 bits (poids stockés en entiers de 6 bits pour réduire la taille), à la place de l'ancien modèle intégré.
- *slm_tok_predictive_compressor_ex* : le tokenizer (le découpage du texte en unités) coupe aux frontières de classes de caractères et replie les majuscules, ce qui change le vocabulaire utilisé à la compression.
- *slm_tok_predictive_compressor_ex* : la table d'embeddings (la représentation numérique de chaque unité) a été déplacée par le solveur durant l'entraînement, selon le message de commit ; le diff tronqué ne permet pas de le vérifier.

➜ Cap : l'auteur fait de ce compresseur un outil autonome dont le modèle appris est livré compilé dans l'en-tête (paquet passé de 4,52 à 4,84 Mo), en améliorant conjointement le découpage du texte et le réseau.

<sub>Commits : [1d23672](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1d2367267e169b7d511aaa4f65c891748f03b455)</sub>

### 25 octobre 2026

**Le compresseur de texte à réseau de neurones passe à 8 blocs, gagne un réglage de fin de décroissance du taux d'apprentissage, et la table d'embeddings est vérifiée sous tous les solveurs**

- *slm_tok_predictive_compressor_ex* : le réseau (un transformeur, modèle de langage) a désormais 8 blocs au lieu de 4 par défaut, et l'option `--min-rate` fixe où s'arrête la décroissance en cosinus du taux d'apprentissage (fraction du taux maximal, 0,1 par défaut) ; une reprise d'entraînement suit le calendrier donné par les options courantes, depuis l'étape atteinte.
- *dlib/dnn (embeddings_)* : un nouveau test entraîne la table d'embeddings (vecteurs associés aux jetons) sous sgd, adam, adamw et adam_atan2, et vérifie qu'un multiplicateur de taux d'apprentissage nul la gèle, ce que la documentation énonce désormais.
- *Intel MKL / CMake (Windows)* : la copie de la DLL OpenMP de MKL est rattachée à la cible dlib là où elle est créée, ce qui évite l'échec de configuration quand les tests ajoutent dlib plusieurs fois ; les variables d'environnement de la mémoire étendue sont lues via `_dupenv_s` avec MSVC.
- *slm_cygnus_foundation_ex* : les échantillons de la vérification du tokenizer sont écrits en octets UTF-8, donc identiques quel que soit le jeu de caractères de la machine sous MSVC.

➜ Cap : l'auteur élague les pistes qui n'apportent rien (les indices de correspondance ont été retirés car ils n'abaissaient pas l'archive) pour miser sur un réseau plus profond et un entraînement mieux réglé, tout en fiabilisant le portage Windows.

<sub>Commits : [94de647](https://github.com/Cydral/Dlib-Transformer-extensions/commit/94de64796e21c602b324ba0d5b797b982136d85e) [d72fbf3](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d72fbf39ba39e4cfca0c3c5af4c615d760f18d85) [8535d5b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/8535d5be76faef0141dc94504d78fb11aa374804) [4cdf44b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4cdf44b5c9ed6365e93066a81b84be434d085313)</sub>

### 24 octobre 2026

**Tables d'embeddings entraînées par le solveur, couche d'indices (hints) pour les modèles, compresseur de texte nettement enrichi, et routage des calculs vers le NPU et le GPU Intel**
- *dlib/dnn (embeddings_)* : la table d'embeddings (un vecteur par jeton) est désormais un vrai paramètre de la couche, entraîné par le solveur (Adam, etc.) selon le planning du réseau, au lieu d'un pas fixe interne ; le format de sérialisation est inchangé.
- *dlib/dnn (hinted_embeddings_)* : nouvelle couche où chaque position porte un jeton et un indice (un second jeton accompagné d'un niveau de confiance), avec une projection et des portes apprises ; elle démarre comme un embedding classique et apprend ce que chaque niveau d'indice apporte (CPU et CUDA, gradients vérifiés par tests).
- *bpe_tokenizer* : nouvelle segmentation `character_classes` qui coupe aussi aux frontières lettres/chiffres/autres octets, pour qu'un mot garde les mêmes jetons malgré la ponctuation ou le balisage collés à lui.
- *slm_tok_predictive_compressor_ex* : compresseur de texte plus puissant (20 modèles de contexte à historiques de bits, plus de mélangeurs, biais de sortie du réseau appris en codant, produits matriciels entiers exacts avec noyaux AVX-512 VNNI/AVX-VNNI/AVX2 donnant les mêmes archives), avec options `--segmentation` et `--fold-capitals`, nouveau format d'archive DLC3, et un mode `SLM_HINTS=1` (désactivé par défaut) où le réseau reçoit en indice le jeton prédit par un modèle de répétition.
- *dlib/cuda (routage NPU/OpenVINO)* : les opérations tenseur sont maintenant réparties sur tous les appareils d'inférence du processeur (NPU et GPU Intel par défaut, liste réglable avec `DLIB_NPU_DEVICE`) ; chaque forme s'exécute là où elle a été mesurée la plus rapide, avec un traçage détaillé (`DLIB_NPU_VERBOSE=3`) et un exemple qui chronomètre chaque appareil.
➜ Cap : l'auteur pousse vers un modèle de langage compact qui absorbe des signaux extérieurs (indices de répétition, adaptation en cours de codage) pour la compression, tout en exploitant tout le matériel d'une machine ordinaire (NPU, GPU intégré, instructions entières du CPU).

<sub>Commits : [1eb9bc6](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1eb9bc69ed474f564ae71881b26de2128a4eda8f) [2a534f2](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2a534f20b7ffddc63d07d7f5a4c050f2274c2497) [6c9b9d4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6c9b9d42057d1dbc499e7cf7621a95750c147275) [1cd46e1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1cd46e1234fc0d4c70c98cdd67c9e1b9a9d71be2) [bfde9c8](https://github.com/Cydral/Dlib-Transformer-extensions/commit/bfde9c8aabd0fcc7fcbbbfd5583c4583da35ff4a) [73d3b40](https://github.com/Cydral/Dlib-Transformer-extensions/commit/73d3b40bbc18ad483a07a4f408b1cc6cf873c9d3) [ecf8e24](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ecf8e24d0e8dcf01f44b921edb914181edb0f0de)</sub>

### 23 octobre 2026

**Les opérations tensorielles de dlib s'exécutent désormais sur un NPU (puce d'IA du processeur) détecté au lancement, via OpenVINO**
- *dlib (module NPU, option `DLIB_USE_NPU`)* : un programme existant envoie ses produits de matrices, convolutions, softmax, normalisations et pertes vers le NPU sans changer son code ; chaque forme d'opération est chronométrée sur la puce et sur le processeur, et va là où elle est la plus rapide.
- *dlib (poids résidents)* : les poids d'un modèle sont convertis une seule fois et gardés sur la puce tant que leur tenseur n'est pas réécrit, ce qui rend l'inférence token par token (une ligne à la fois) intéressante sur NPU.
- *dlib (précision)* : quand le NPU calcule en demi-précision, les opérations qui ne doivent pas arrondir (optimiseur, embeddings, seuils) restent sur le processeur, et `npu::exact_scope` force le calcul exact en simple précision ; le compresseur prédictif et la détection de données personnelles l'utilisent pour que le résultat ne dépende pas du matériel.
- *Build et exemple* : `DLIB_BACKENDS` (CPU, CPU/NPU, CPU/NPU/CUDA) choisit les accélérateurs à compiler, et le nouvel exemple `slm_npu_offload_ex` mesure l'accélération primitive par primitive et sur un entraînement de petit transformer ; `DLIB_NPU_DEVICE=CPU` permet d'essayer le tout sans NPU.

➜ Cap : l'auteur vise l'exécution de ses modèles de langage sur les NPU des PC grand public, sans réécrire le code ni perdre la reproductibilité des résultats.

<sub>Commits : [48e5941](https://github.com/Cydral/Dlib-Transformer-extensions/commit/48e5941f836d05ec2f5aeddd62253ba2053c35e8) [8efe230](https://github.com/Cydral/Dlib-Transformer-extensions/commit/8efe230d1e1ab53fb2bd910e471cd4de4767ebc4)</sub>

### 20 octobre 2026

**Anonymisation de documents : dates partielles protégées, détection de noms et d'organisations élargie, build Windows autonome ; reprise d'entraînement avec nouvelle durée**

- *Anonymiseur de documents (dates)* : les mois avec année ("mars 2022", "03/2022") et les années qui datent un fait ("en 2019", lignes de CV) sont désormais détectés et décalés, et toutes les dates sont reculées dans le passé, jamais dans le futur, ce qui évite de trahir le décalage secret.
- *Anonymiseur de documents (détection)* : meilleure reconnaissance des noms avec apostrophe ou particule ("Le Floc'h", "LE FLOC'H Yann"), des organisations de une quarantaine de pays, des départements entre parenthèses, des références contenant une année ("INC-2026-0147") et des dossiers médicaux (termes médicaux écartés). Les particules de noms sont maintenant chiffrées pour ne pas révéler la langue du nom.
- *Anonymiseur de documents (build)* : l'option `-DANONYMIZER_ESSENTIALS_ONLY=1` produit un exécutable Windows statique (MinGW-w64, console UTF-8) limité à protéger, restaurer et scanner.
- *Compresseur prédictif de tokens* : reprendre un entraînement avec un autre `--steps` suit désormais la courbe d'apprentissage de cette nouvelle longueur depuis l'étape atteinte, et le réseau par défaut embarqué (4 blocs de largeur 256, quantifiés sur 6 bits, entraîné sur du texte encyclopédique) remplace le réseau de démonstration.

➜ Cap : l'auteur transforme l'anonymiseur en outil livrable à des non-développeurs (exécutable Windows, reconnaissance multi-pays) tout en rendant l'entraînement du compresseur extensible en cours de route.

<sub>Commits : [f2ed2d9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f2ed2d951a89c140659731e011a251973fd86a3c) [f8edad0](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f8edad05e8b1f99d38b04c680908c35ee09534ea) [66ab43d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/66ab43dbab4f47f4f85f95499d9ab029920f8b20) [0aa459a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0aa459a491fae9b75a428f2921107064831a7a1f)</sub>

### 19 octobre 2026

**Évaluation ARC par vote entre variantes, et compresseur de texte à tokeniseur et réseau compilés dans le programme**
- *arc_agi.h / slm_hrm_arc_puzzle_ex* : on peut désormais mesurer le modèle de raisonnement sur ARC comme la référence : chaque tâche existe en plusieurs variantes (une des 8 symétries du carré + une permutation des couleurs), leurs réponses sont ramenées à la tâche d'origine puis votées, et le programme rapporte les tâches résolues en 1 et en 2 essais.
- *build_arc_dataset.py* : le constructeur de données fabrique ces variantes comme la référence (une tirage par tâche, nom du puzzle consignant symétrie et couleurs, décalage aléatoire des paires d'entraînement dans la fenêtre, jeu d'évaluation jamais déplacé), accepte le corpus ConceptARC, et écrit un fichier de noms et la disposition de la référence en flux, sans tout charger en mémoire.
- *bpe_tokenizer* : le tokeniseur BPE (fusions d'octets en sous-mots) apprend ses fusions par segments distincts, donc bien plus vite sur de gros textes, avec un mode « espace en préfixe » qui raccourcit les séquences de prose de plus d'un quart, et permet d'exporter/réimporter sa table de fusions.
- *slm_tok_predictive_compressor_ex* : le compresseur de texte est entièrement refondu : le réseau Transformer prédit chaque bit d'octet, mélangé à des modèles de contexte adaptatifs puis codé en arithmétique, avec un calcul déterministe (noyaux AVX2/FMA choisis à l'exécution) ; tokeniseur et poids quantifiés sont compilés dans un en-tête, et deux macros produisent un codec seul ou un décompresseur seul ; un script récupère et vérifie (taille, MD5) les corpus de référence enwik8/enwik9.

➜ Cap : l'auteur cherche à reproduire fidèlement des protocoles de référence mesurables (score ARC publié, benchmark de compression de texte) pour comparer ses modèles à des chiffres publiés.

<sub>Commits : [deb06ce](https://github.com/Cydral/Dlib-Transformer-extensions/commit/deb06ce1b4a18736fbc9ed6a01907e851fa443ca) [cb97f14](https://github.com/Cydral/Dlib-Transformer-extensions/commit/cb97f14481cf0c222f064feac1972a0b15542de4)</sub>

### 18 octobre 2026

**Entraînement fidèle à la référence pour le raisonnement HRM (Sudoku, ARC), anonymiseur de documents plus précis et plus international, XML restitué à l'octet près**

- *dlib (couche puzzle_embeddings)* : on peut désormais conditionner un réseau sur un identifiant de puzzle appris, dont la table de lignes est mise à jour par descente de signe creuse (seules les lignes citées par le lot bougent, sans état d'optimiseur), sur CPU comme sur GPU.
- *dlib (hrm_transformer_config, unit_rms_norm)* : on peut choisir la structure « reference » du modèle de raisonnement hiérarchique (HRM : deux modules récurrents) : blocs post-norme avec normalisation RMS sans paramètre, SwiGLU sans biais, états initiaux et poids tirés en loi normale tronquée. La couche d'attention ne stocke plus les biais QKV que si elle en porte.
- *Exemples Sudoku et ARC* : on entraîne le HRM comme la référence : emplacements relancés un à un, toutes les passes supervisées, tête d'arrêt apprise, Adam-atan2 ; pour un autre lot que 768, les réglages sont convertis par la règle de la racine carrée, et les fichiers modèle sont écrits sans l'état des solveurs.
- *dlib (couche de calcul adaptatif, exemples GQA/distillation)* : les réseaux de transition et les experts de mélange s'entraînent désormais avec les réglages de l'optimiseur du trainer, transmis via network_context.
- *Anonymiseur de documents* : le XML anonymisé se restaure à l'octet près (y compris les sections CDATA) ; il reconnaît environ quarante pays, des prénoms et organisations du monde entier, les surnoms, les codes postaux étrangers et les références de dossiers ; les fragments parasites des reconnaisseurs appris sont fusionnés ou écartés. Le générateur de corpus équilibre français et anglais et ajoute des phrases neutres, et l'entraînement affiche la perte par fenêtre et sur un jeu de développement fixe.

➜ Cap : l'auteur cherche à reproduire fidèlement les résultats publiés du HRM dans dlib, tout en faisant de l'anonymiseur un outil de confidentialité multilingue prêt à l'emploi, avec ses reconnaisseurs appris compilés dans le programme.

<sub>Commits : [5fada5b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5fada5b171f5aa28197526aa4c3d6e3279db96e1) [51a99cd](https://github.com/Cydral/Dlib-Transformer-extensions/commit/51a99cd45d1051ee05ccbf4b92bc7489c414111c) [db866ee](https://github.com/Cydral/Dlib-Transformer-extensions/commit/db866ee5216112e85a9a09140645a95702e7760e) [d74507f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d74507f44ccc8b1faedf60978328ed0382e32886) [e37dcf5](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e37dcf517dca10bfb640eb627dd51afd3cb5e05f)</sub>

### 17 octobre 2026

**Anonymisation et restauration réversibles de documents Word, Excel, PowerPoint, PDF et texte, et entraînement d'un modèle de raisonnement hiérarchique sur Sudoku-Extreme**
- *dlib/privacy (avec crypto, zip, documents)* : on peut désormais remplacer les données personnelles (noms, adresses, IBAN, dates, IP, etc.) de fichiers DOCX, XLSX, PPTX, PDF et texte par des balises chiffrées qui conservent le format (un IBAN reste valide, les dates gardent leurs intervalles), puis les restaurer avec la seule clé, sans table de correspondance.
- *slm_document_anonymizer_ex* : un programme en ligne de commande (anonymize/restore) applique cela à des lots de fichiers, avec des modèles de détection appris (étiqueteur SVM et petit transformeur sur octets) qui peuvent être compilés dans l'exécutable, et un générateur de données synthétiques pour les entraîner.
- *slm_hrm_sudoku_ex* : on peut entraîner et évaluer un modèle de raisonnement hiérarchique (HRM, deux modules récurrents) sur Sudoku-Extreme comme la référence, avec arrêt adaptatif entraîné par la perte et supervision de chaque passe, en s'appuyant sur le nouvel optimiseur Adam-atan2 (sans epsilon) et la perte stablemax (softmax stabilisé numériquement).
- *dlib dnn (network_context, hrm_, moe_)* : les sous-réseaux gérés en interne suivent désormais l'algorithme et les réglages de l'entraîneur, et l'état du HRM peut être réinitialisé échantillon par échantillon ; produits matriciels et softmax par plan sont aussi regroupés en un seul appel GPU.

➜ Cap : l'auteur ajoute une couche d'outils concrets (protection des données avant passage par un LLM) tout en rapprochant son HRM de la reproduction fidèle des résultats de la recherche, sur une seule machine.

<sub>Commits : [4ab0925](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4ab0925d799f84145ef135c6aa375b4aa3cd2820) [b8425a8](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b8425a8cbc0c93b0bbc30d2559584dd9016c8064) [700416b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/700416b541a75fc42b16c9080ceb12fed19a6b32) [abbd290](https://github.com/Cydral/Dlib-Transformer-extensions/commit/abbd2904d044e3a839ca12b1cfc1ff623c75b750) [842ba76](https://github.com/Cydral/Dlib-Transformer-extensions/commit/842ba76a815a387a2b15b8557169ef38fa57c199) [f902720](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f90272037eb13f322958bd0f6e9467472f734708) [5a96b0e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5a96b0e818a7b3f8f871141b7872c33d973d1efe) [f093763](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f093763faf4f7c0019657eac76a2f3e12aac5778) [c1acaa7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c1acaa7301ca1b55117fb9027c1136c8fe508828)</sub>

### 16 octobre 2026

**Supervision profonde (chaque segment entraîné) pour le réseau hiérarchique, et boucle d'arrêt externe corrigée**
- *slm_hrm_arc_puzzle_ex (option `--segments N`)* : on peut désormais faire passer chaque lot par N segments de récurrence, chacun étant une étape d'entraînement à part entière qui reprend là où la précédente s'est arrêtée, au lieu de ne superviser que le dernier ; l'évaluation lance autant de segments et rapporte aussi le résultat après un seul segment, pour séparer l'apport de l'entraînement de celui des passes supplémentaires.
- *Couche hiérarchique (transformer.h)* : l'état reporté d'un segment à l'autre inclut maintenant les dernières mises à jour L et H qui ont produit la réponse, comme dans la référence ; le segment suivant repart donc de l'état de sa propre réponse et non d'un cran en arrière.
- *Boucle d'arrêt externe (Q-learning)* : la récompense est désormais moyennée sur tout le lot (et non sur le premier exemple seul), la course entre l'entraîneur et la remise à zéro de l'état reporté est supprimée, et les statistiques (étapes moyennes, récompense) se remettent à zéro à chaque période, pour des chiffres par époque.
- *Pénalité de « réflexion » (ponder cost)* : elle est maintenant appliquée aux couches adaptatives, y compris à l'intérieur des deux modules du réseau hiérarchique, et le nombre moyen de segments utilisés s'affiche à chaque évaluation.

➜ Cap : l'auteur rapproche son entraînement de la méthode publiée (supervision à chaque segment) pour mesurer ce que le raisonnement itératif apporte réellement sur les puzzles ARC.

<sub>Commits : [542b73c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/542b73cdea9e947d60ce9de26225e032c26f9ca8)</sub>

### 13 octobre 2026

**Rapport de proximité des réponses ARC : grilles justes à 90, 95 et 99 % des cellules, avec nature des dernières erreurs**

- *slm_hrm_arc_puzzle_ex (évaluation ARC)* : l'évaluation affiche désormais combien de grilles sont correctes à 90 %, 95 % et 99 % de leurs cellules, et pas seulement le nombre de grilles exactes, qui reste à zéro tant que le modèle n'est pas parfait.
- *slm_hrm_arc_puzzle_ex (diagnostic d'erreurs)* : pour les grilles à moins de 1 % d'erreur, l'exemple distingue les positions fausses qui sont des marqueurs de fin (taille de grille mal estimée d'une ligne ou colonne) de celles qui sont des couleurs (cellule mal prédite), ce qui indique s'il faut corriger la structure ou la précision.

➜ Cap : l'auteur cherche à mesurer la progression du modèle sur ARC (puzzles de raisonnement abstrait) avant qu'il ne résolve des grilles exactement, afin de savoir quoi régler ensuite, par exemple un taux d'apprentissage décroissant.

<sub>Commits : [d668567](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d66856785927b5adbc59006454ef3b9f29c76e2f)</sub>

### 12 octobre 2026

**Diagnostic des copies GPU périmées sans copie hôte dans la mémoire étendue**
- *Mémoire étendue (dlib/cuda)* : en cas de copie sur GPU trouvée périmée sans copie en mémoire hôte, chacun des huit premiers cas est décrit sur stderr (identifiant du bloc, taille, niveau de stockage, épinglage, état de sauvegarde), ce qui permet de savoir quel tenseur a perdu son contenu.
- *Statistiques de mémoire étendue* : le nombre total de ces cas est désormais compté, exposé dans les statistiques et affiché dans leur rapport.
- *Exemple ARC (slm_hrm_arc_puzzle_ex)* : quand la mémoire étendue est active, l'exemple signale en fin d'exécution tout compteur non nul, avec un avertissement invitant à la prudence sur les chiffres de la session.

➜ Cap : l'auteur traque un bug rare de perte de contenu des blocs en mémoire étendue (déchargement GPU/hôte/disque) et se dote d'outils d'observation pour en trouver la cause avant de la corriger.

<sub>Commits : [1fa30ee](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1fa30ee2957f05a81da1e9af3b75c7d0eab276ab)</sub>

### 4 octobre 2026

**Les puzzles ARC sont désormais notés sur la seule réponse, avec une marque de fin de grille et un vocabulaire de 12 jetons**
- *Préparation des données ARC (dlib, `arc_agi.h` et `build_arc_dataset.py`)* : chaque grille est écrite avec un marqueur de fin sur la ligne sous elle et la colonne à sa droite, ce qui inscrit sa taille dans la séquence ; les couleurs passent à 2–11 (0 = remplissage, 1 = fin).
- *Décodage des grilles* : la taille d'une grille prédite se lit désormais grâce à ces marqueurs, et non plus en devinant l'étendue d'après les cases colorées ; une case sans couleur à l'intérieur vaut -1 et compte comme fausse.
- *Entraînement (`slm_hrm_arc_puzzle_ex`)* : le remplissage et l'identifiant du puzzle reçoivent une étiquette « à ignorer » (valeur 2³⁰, au-delà de tout jeton d'entrée), de sorte que la perte (l'erreur minimisée à l'entraînement) ne note que la réponse, sans jamais sauter une case parce que la question y était vide.
- *Évaluation et récompense* : la grille n'est « exacte » que si chaque case et chaque marqueur sont justes (taille comprise), et la précision par case ne compte plus le vide, qui gonflait le score (70 % sans aucune grille juste).

➜ Cap : l'auteur rend la mesure sur ARC plus honnête et plus stricte, en exigeant que le modèle trouve aussi la taille de sa réponse, ce qui prépare des comparaisons fiables avec les résultats de référence.

<sub>Commits : [11f5ab1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/11f5ab15f76e737cc53f5164e1adc57ecf865690) [d39ff01](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d39ff0138ef803232c4291a39b1fcacbd947b0f8)</sub>

---

## Septembre 2026

**Cap du mois**

- **Reproduire et comprendre ARC avec un modèle de raisonnement récurrent (HRM)** : la quasi-totalité des entrées récentes tourne autour de cet exemple (protocole de référence, 22 M puis 8,6 M de paramètres, corpus augmentés, évaluation sans fuite, mesure périodique, meilleur modèle conservé). Quand l'apprentissage plafonne, l'auteur isole la cause avec un réseau témoin dense, une normalisation qui stabilise la récurrence et des taux d'apprentissage séparés.

- **Sortir du « mot suivant »** : l'attention bidirectionnelle (chaque position voit toutes les autres) devient activable, car une réponse entière produite d'un coup l'exige. La bibliothèque s'ouvre ainsi à des tâches de type puzzle, pas seulement au texte.

- **Calcul adaptatif appris** : un contrôleur d'arrêt par Q-learning (apprendre la valeur de s'arrêter contre continuer) décide combien de passes faire, utilisable avec tout modèle récurrent. Il est comparé en quatre modes (aucun, externe, interne, les deux), avec une récompense par cellules pour donner un signal d'apprentissage plus tôt, et une exécution de l'arrêt sur GPU.

- **Entraîner plus gros que la carte graphique** : la mémoire étendue (tenseurs repartis entre VRAM, mémoire hôte et disque, préchargement par détection des cycles d'accès) est devenue active par défaut. L'auteur la fiabilise (plantage CUDA corrigé, garde-fous sur la vitesse du disque) et mesure chaque transfert inutile.

- **Fiabilité et rigueur de mesure** : les checkpoints enregistrent désormais dimensions et options, et un modèle incompatible est refusé avec un message clair (au prix des anciens checkpoints). Le tokenizer multilingue (chinois, japonais) reçoit aussi un réglage guidé par des mesures.

### 29 septembre 2026

**Attention bidirectionnelle activable dans les transformers, avec contrôle strict de compatibilité des checkpoints**
- *Couche d'attention GQA (dlib)* : un interrupteur « causal » (activé par défaut) permet de retirer le masque qui empêche une position de voir les suivantes ; chaque position peut alors dépendre de toutes les autres, ce qu'exige un modèle qui produit une réponse entière d'un seul coup plutôt que mot après mot.
- *Configuration HRM (modèle hiérarchique à deux étages de couches)* : le choix causal ou bidirectionnel se transmet à toute la pile de couches, dans le réseau principal comme dans le témoin dense ; seule l'attention « unifiée » en tient compte.
- *Sauvegarde des modèles* : un checkpoint enregistre désormais les dimensions de la couche et ses options (têtes, normalisation QK, causalité) ; au chargement, un modèle incompatible est refusé avec un message qui nomme la différence, au lieu d'échouer plus tard dans le calcul. Les anciens checkpoints ne sont plus lisibles : il faut réentraîner.
- *Exemple ARC (puzzles de grilles colorées)* : il tourne en attention bidirectionnelle, de sorte qu'une case de la réponse peut dépendre de n'importe quelle case de la question, par exemple pour un retournement vertical, impossible sous masque causal.

➜ Cap : l'auteur étend la bibliothèque, conçue pour la prédiction du mot suivant, vers des modèles qui résolvent une tâche entière en une passe, et verrouille la fiabilité de la sauvegarde.

<sub>Commits : [5aeba9a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5aeba9a91df9be79d91482d9bbb3297f6314835e) [a062e70](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a062e70ee08f29c101d89aea87bfafccd6b5c57b)</sub>

### 27 septembre 2026

**Stabilisation du réseau récurrent HRM et ajout d'un réseau témoin dense pour l'exemple ARC**
- *transformer_config (HRM)* : chaque module H et L se termine désormais par une normalisation RMS (remise à l'échelle du signal), ce qui empêche l'état transporté d'un cycle à l'autre d'exploser (mesuré de 2 à 320989 en six cycles) et permet donc d'empiler davantage de cycles.
- *slm_hrm_arc_puzzle_ex* : l'option `--dense` remplace la couche hiérarchique par une pile droite de huit blocs de même largeur, pour comparer et savoir si la récurrence est en cause quand l'apprentissage plafonne.
- *slm_hrm_arc_puzzle_ex* : `--embedding-rate` (100 par défaut) donne à l'embedding des identifiants de puzzle son propre taux d'apprentissage, et `--anneal` réactive la baisse automatique du taux, désormais coupée par défaut. L'évaluation se fait sur une copie du réseau, sans toucher à l'état de l'entraînement, et une seule taille de table d'embedding (262144 lignes) remplace les deux précédentes.
- *extended_memory / gpu_data* : un bloc périmé sur le GPU sans copie côté hôte n'est plus recopié depuis un pointeur nul (ce qui faisait planter CUDA) ; un avertissement unique signale le cas. La recherche de cycles d'accès ralentit après plusieurs échecs, et l'extension est silencieuse sauf avec `--verbose`.

➜ Cap : l'auteur cherche à comprendre pourquoi l'apprentissage ARC plafonne, en corrigeant les défauts du réseau récurrent et en se donnant un témoin contrôlé pour isoler la cause, tout en fiabilisant la mémoire étendue GPU.

<sub>Commits : [a8e0453](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a8e0453d4fbf00ea6c307f290ce164d44255da41) [db68200](https://github.com/Cydral/Dlib-Transformer-extensions/commit/db68200cd76472bd62f2c674432986e848cc446e) [f87e468](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f87e4684799050e8d94bd94b7abbd1ccd2e8d386)</sub>

### 12 septembre 2026

**Entraînement ARC plus léger, suivi en direct et mémoire GPU étendue activée par défaut**
- *slm_hrm_arc_puzzle_ex* : le réseau passe à une largeur de 320 (8,6 M de paramètres contre 22,1 M), ce qui rend l'étape d'entraînement 2,6 fois plus rapide et permet de comparer quatre configurations à un coût raisonnable.
- *slm_hrm_arc_puzzle_ex* : de nouvelles options `--report-every` (une ligne tous les N pas : perte, pas/s, minutes restantes) et `--steps-per-epoch` (raccourcir une époque pour que la mesure sur données de test et la sauvegarde du meilleur modèle arrivent à intervalle atteignable) ; l'affichage détaille aussi combien de fois chaque module tourne par passe.
- *slm_hrm_arc_puzzle_ex* : un modèle enregistré avec une autre largeur ou profondeur est désormais refusé avec un message clair (au lieu d'une erreur obscure dans une couche d'attention).
- *mémoire GPU étendue (dlib/cuda)* : elle est maintenant active par défaut (désactivable avec `--no-extended-memory`), avec un budget calculé automatiquement (mémoire libre moins 15 %) ; les statistiques comptent les restaurations par origine (disque, miroir en mémoire hôte) et celles de blocs jamais sauvegardés, donc des transferts à vide.

➜ Cap : l'auteur cherche à faire tourner des comparaisons longues d'un modèle de raisonnement sur ARC sur une seule carte, en rognant la largeur et en mesurant précisément les transferts mémoire pour éliminer le gaspillage.

<sub>Commits : [42844fe](https://github.com/Cydral/Dlib-Transformer-extensions/commit/42844fefdcaabe54797a674fd5659cb6cb151261) [94d9d5f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/94d9d5f6a8d07903f75f56a1418a1dd48c7e45c2)</sub>

### 11 septembre 2026

**L'exemple HRM sur ARC passe à la configuration de référence (22 M de paramètres) et s'entraîne sur un corpus augmenté, avec mesure périodique et conservation du meilleur modèle**

- *slm_hrm_arc_puzzle_ex* : le réseau passe à 4 couches par module, largeur 512, 8 têtes d'attention (2 têtes clé-valeur) et 2 cycles, soit 22,1 M de paramètres contre 27 M dans la publication de référence, avec une boucle externe de 16 segments par défaut au lieu de 8.
- *slm_hrm_arc_puzzle_ex* : une époque tire désormais une seule variante par tâche (via l'index de groupes) au lieu des ~2 millions d'exemples d'un corpus augmenté 300 fois ; l'option `--all-examples` rétablit le passage complet.
- *slm_hrm_arc_puzzle_ex* : tous les N époques (`--eval-every`, 5 par défaut), le modèle est évalué sur un échantillon du jeu de test (`--eval-samples`, 2000) ; le meilleur est sauvegardé en `.best` et rechargé pour la mesure finale complète, sur la précision par cellule.
- *slm_hrm_arc_puzzle_ex* : le taux d'apprentissage n'est plus réduit automatiquement (patience réglable via `--patience`, très élevée par défaut), car le tirage changeant d'une époque à l'autre faisait croire à un plateau.

➜ Cap : l'auteur prépare une reproduction à l'échelle du papier de référence sur ARC, avec un protocole de mesure fiable pour comparer proprement différentes configurations.

<sub>Commits : [8ff3189](https://github.com/Cydral/Dlib-Transformer-extensions/commit/8ff3189e83aac28bc989b82722346a7fbc21c683) [e79b6d4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e79b6d4489736d0d748b58b9e8e4eb88a01c45f6)</sub>

### 8 septembre 2026

**Corpus complémentaires pour les puzzles ARC, récompense par cellules pour l'arrêt adaptatif, et nommage correct des puzzles à l'évaluation**
- *build_arc_dataset.py* : on peut ajouter un ou plusieurs corpus supplémentaires (option `--extra-corpus`, par exemple ConceptARC rangé en sous-dossiers, ou l'entraînement d'une version ultérieure d'ARC) à l'entraînement ; les tâches déjà présentes dans l'évaluation, repérées par nom ou par empreinte de leurs exemples, sont écartées pour éviter toute fuite, et leur nombre est consigné.
- *dlib (jeu de données ARC)* : chaque exemple peut être désigné par l'identifiant réel de son puzzle (`identifier_of`) et non par sa position ; sous le protocole de référence les deux diffèrent, et la taille de la table d'embeddings se calcule désormais sur le plus grand identifiant.
- *slm_hrm_arc_puzzle_ex* : la tête d'arrêt apprise est maintenant consultée pendant l'évaluation (le nombre moyen de segments utilisés est affiché), et l'option `--reward` choisit entre grille exacte (mesure publiée) et fraction de cellules justes (défaut), qui donne un signal d'apprentissage avant qu'une grille soit exacte ; le mode d'arrêt `both` devient sélectionnable.
- *dlib (arrêt adaptatif)* : la fonction de cibles `q_halting` vérifie que chaque pas contient bien deux valeurs.

➜ Cap : l'auteur resserre son banc d'essai ARC sur le protocole de référence publié (960 tâches, évaluation sans fuite, identifiants cohérents) tout en rendant l'arrêt adaptatif réellement entraînable et utilisé.

<sub>Commits : [393e40b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/393e40b3a39f8e3f91754689056c78d5ae4798ee) [6bec22d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6bec22d68d56ea6e7800cb4d613af1cba00911af) [bb70788](https://github.com/Cydral/Dlib-Transformer-extensions/commit/bb70788a2eaf474e2f8a5376d98c94281425690d) [4a626bf](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4a626bf6fab69c2d477f1743c6ed1a829ca800b8)</sub>

### 7 septembre 2026

**Pas de nouveauté fonctionnelle** (ajustement de mise en forme d'un rapport : tableau de capacité adapté à la largeur de colonne et reformulation du texte du rapport de résidence)

<sub>Commits : [cf5964f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/cf5964f12daa1e98c8386a5d2e574b516fc16cf9)</sub>

### 6 septembre 2026

**Contrôleur d'arrêt appris (Q-learning), exemple ARC-AGI à identifiant de puzzle et arrêt comparé en quatre modes**
- *dlib/dnn (adaptive_halting)* : un nouveau contrôleur `q_halting_controller` décide combien de passes un modèle récurrent doit faire. Une petite tête apprend la valeur de s'arrêter contre celle de continuer, selon une récompense fournie par l'appelant (réponse juste ou non).
- *Couche HRM (modèle à récurrence hiérarchique)* : on peut piloter la récurrence de l'extérieur, car l'état est reporté d'un forward à l'autre (`set_carry_state`, `reset_state`). Plusieurs passes forment ainsi une seule chaîne de raisonnement plus longue. L'initialisation de l'état se fait désormais directement sur GPU (`broadcast_row`), sans aller-retour par l'hôte.
- *Configuration HRM et comptage* : `hrm_transformer_config` accepte une taille de sortie distincte de celle de la table d'embeddings (`output_vocab_size`), pour ne pas payer une tête de la taille de tous les identifiants. Le compteur de paramètres voit enfin le réseau de transition interne de la couche adaptative, auparavant ignoré (mauvais nom de méthode).
- *ARC-AGI (données + exemple)* : un script Python `build_arc_dataset.py` prépare ARC au format du protocole de référence (fenêtre fixe de 900 cellules, identifiant de puzzle appris, augmentations, protocoles « reference » et « held-out »), avec lecteur et décodeur C++. Le nouvel exemple `slm_hrm_arc_puzzle_ex` met en concurrence quatre modes d'arrêt (aucun, externe, interne, les deux) sur les mêmes données.

➜ Cap : l'auteur cherche à reproduire les résultats publiés du raisonnement hiérarchique sur ARC pour les comparer honnêtement, et à tester où placer le calcul adaptatif (autour du modèle ou dedans), en ouvrant l'arrêt appris à tout modèle récurrent.

<sub>Commits : [277c260](https://github.com/Cydral/Dlib-Transformer-extensions/commit/277c26008367be5c32f90f35b5abcc1858a6bc05) [73cb783](https://github.com/Cydral/Dlib-Transformer-extensions/commit/73cb7837426a826b40ce61ff1590af1e5ce63c02) [146a836](https://github.com/Cydral/Dlib-Transformer-extensions/commit/146a836b6ae14b84c1a2a9347e45502ae9f8bd95) [a9fb301](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a9fb301b1f0069b99396135dfe7b07c9dededdeb) [606e3b4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/606e3b427b70354bf9e0ad0d3fc433cf634c7eab)</sub>

### 5 septembre 2026

**Mémoire étendue pour l'entraînement, arrêt adaptatif exécuté sur GPU, et variantes explicites de reshape pour les têtes d'attention**
- *Mémoire étendue (extended_memory)* : on peut activer `--extended-memory` dans les exemples Cygnus (pré-entraînement, instruct) et HRM/ARC-AGI pour faire tourner un modèle dont les données dépassent la carte graphique, avec options `--vram-budget`, `--vram-store` (ou `none`), `--host-limit` et un bilan des blocs en fin de run ; le système refuse désormais de démarrer si le volume de stockage est trop lent (moins de 100 Mo/s) et plafonne la mémoire hôte épinglée au lieu de l'épuiser.
- *dlib (calcul adaptatif, ACT)* : la machine à états d'arrêt (quand chaque position cesse de calculer) et l'accumulation des gradients passent sur GPU via quatre nouvelles opérations (`act_mark_active`, `act_update_halting`, `act_gather_final_state`, `act_accumulate_output_grad`), avec équivalents CPU ; la config transformer accepte `use_act` pour construire le même réseau sans ACT.
- *dlib (couches)* : `split_heads_to` et `merge_heads_to` rendent explicite la découpe/fusion en têtes d'attention, au lieu de laisser `reshape_to` la deviner d'après les formes (risque de permutation silencieuse).
- *slm_extended_memory_ex* : l'exemple peut comparer entraînement et génération avec ou sans ACT (`--no-act`) pour isoler le trafic mémoire dû à la couche ACT de celui du gestionnaire ; le diagnostic indique aussi le nombre de threads alimentant la trace d'accès.

➜ Cap : l'auteur vise à entraîner des modèles bien plus gros que la mémoire de la carte, en rendant le mécanisme sûr (garde-fous, diagnostics) et mesurable.

<sub>Commits : [3c08a29](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3c08a2985be0aa6a13a5155940791d1ff48e5150) [c63fb58](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c63fb58faa7231788b17ace01b3b89078aba2b3b) [b39e0ad](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b39e0adcf7181d87691485ae3d776a6d5fc50870) [b59ecff](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b59ecfff436453bad97ba155d7c107a1246cf3b0) [b991d9f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b991d9fb5250e6574d0c58d4f69ba39618fec19b) [045a7da](https://github.com/Cydral/Dlib-Transformer-extensions/commit/045a7dac9372de796e5d5750aa2431d61a94a12f) [198e91e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/198e91e1914d5bc2852b98cba5fb0855134765d4)</sub>

### 4 septembre 2026

**Pas de nouveauté fonctionnelle** (réglage de taille d'un exemple et fichiers de modèles binaires)

L'exemple `slm_enwiki_train_ex.cpp` (mélange d'experts construit à partir de couches élémentaires) réduit sa largeur de 228 à 180 et son vocabulaire de 1000 à 800 entrées. Le modèle sérialisé passe ainsi d'environ 207 Mo à environ 89 Mo, ce qui évite de le couper en deux archives. Les fichiers de modèles et le vocabulaire du tokenizer sont aussi touchés, mais leur contenu binaire n'est pas visible dans le diff, donc je ne peux pas en dire plus.

<sub>Commits : [f24d694](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f24d694b11bf946905a26abd3411a6e89ff25233) [130c2f9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/130c2f9acaa1cc2d7e5f336eb1414b2dddc132c9)</sub>

### 3 septembre 2026

**Pas de nouveauté fonctionnelle** (régénération du point de contrôle binaire du modèle de langage au niveau caractère, après une optimisation interne du calcul de multiplication ; aucun changement de code visible dans le diff)

<sub>Commits : [32745eb](https://github.com/Cydral/Dlib-Transformer-extensions/commit/32745eb323f78a32947d40709ce209374add53be) [83fada9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/83fada9704accb596a058077e61c5d50e0b55ff1)</sub>

### 2 septembre 2026

**Mémoire étendue : un réseau peut désormais occuper plus de mémoire que la carte GPU n'en possède**
- *dlib (CUDA)* : on peut activer au démarrage un sous-système qui ne garde en VRAM qu'une partie des tenseurs sous un budget fixé, le reste attendant en mémoire hôte ou dans un fichier disque mappé (le « store »), sans changer le code du réseau.
- *dlib (CUDA)* : le programme repère de lui-même le cycle d'accès des blocs (les mêmes blocs revenant dans le même ordre à chaque pas), ce qui lui permet de précharger ce qui arrive et d'évincer le bloc dont le prochain usage est le plus lointain, au lieu du simple « moins récemment utilisé ».
- *dlib (CUDA)* : lors d'une éviction, un « fingerprint » (empreinte calculée sur la carte) détecte qu'un bloc n'a pas changé et évite de le réécrire ; le seuil de taille minimale à partir duquel cela vaut le coup est désormais déduit des mesures de la run elle-même (ou fixé via `--fingerprint-min`).
- *slm_extended_memory_ex* : nouvel exemple d'un transformer à attention groupée (GQA) lancé en entraînement ou en génération avec un budget inférieur à la taille du modèle, avec statistiques de trafic, liste des blocs et comparaison avec le mode standard (`--off`).

➜ Cap : l'auteur cherche à faire tourner des modèles plus gros que la VRAM disponible, en traitant la résidence mémoire comme une décision du runtime pilotée par des mesures.

<sub>Commits : [13557cd](https://github.com/Cydral/Dlib-Transformer-extensions/commit/13557cdb00bcac17673f51a2f5b40b48d37c17e7) [ee8f2cd](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ee8f2cd1da169305a39601907c486e9c34e94f08)</sub>

### 1er septembre 2026

**Le réducteur de corpus pour tokenizer découpe désormais les écritures denses (chinois, japonais) en séquences de 4 caractères maximum**

- *slm_bpe_corpus.py* : on peut préparer un corpus multilingue réduit qui conserve des caractères voisins pour le chinois et le japonais, ce qui permet à l'entraînement BPE (fusion des paires de symboles les plus fréquentes) de former des tokens de deux à trois caractères au lieu de rester proche d'un caractère par token.

➜ Cap : l'auteur règle son prétraitement par des mesures sur des corpus multilingues complets (le japonais perdait un tiers avec le découpage caractère par caractère) pour obtenir un tokenizer de bonne qualité dans toutes les langues, pas seulement en alphabet latin.

<sub>Commits : [d94b6ee](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d94b6ee11ffc7deec575fc341d47be822e385d66) [1a6a0d1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1a6a0d11adb32f93b25619e2d8629d1f51bb5e9b)</sub>

---

## Août 2026

**Cap du mois**

- **Un tokenizer multilingue chiffré équitablement.** L'auteur dimensionne tout son modèle autour de son propre vocabulaire (24 576 entrées) et mesure la couverture de chaque langue en caractères par token (un token est un morceau de texte) plutôt qu'en octets, ce qui évite de pénaliser le japonais ou le cyrillique. Il corrige aussi la réduction de corpus pour le chinois et le japonais, même si les proportions CJK s'écartent encore de la source sans explication.

- **Une chaîne complète « compresser, distiller, prouver ».** Il élague des modèles publiés en supprimant les blocs les moins utiles, répare la perte par distillation (le petit modèle imite le grand), puis compare le résultat à sept petits modèles publiés (Qwen, SmolLM2, Llama 3.2, etc.) sur des benchmarks standard, avec des références datées et sourcées.

- **Des évaluations plus honnêtes et des garde-fous contre les erreurs silencieuses.** La précision mesure maintenant la prédiction du dernier token, pas tout le vecteur de cibles. Les pertes sont calculées sur des fenêtres réservées, et le chargement échoue explicitement si la forme du réseau ne correspond pas ou si l'index vient d'un autre modèle.

- **Un modèle de fondation plus grand, pensé pour la capacité à faible coût.** Cygnus passe d'environ 4 à 18 couches, avec un contexte de 1024 tokens (contre 300) et un mélange d'experts : ~269 M de paramètres stockés, mais 151 M actifs à l'inférence. Des checkpoints de référence, dont une variante GQA (plusieurs têtes d'attention partagent clés et valeurs), sont publiés pour comparer les architectures ; l'affirmation « un quart des paramètres » n'est pas vérifiable dans le diff.

- **La recherche sémantique locale comme second axe.** Avec un exemple d'embeddings (texte transformé en vecteurs), la bibliothèque indexe des dossiers de documents et retrouve les passages proches d'une question. Elle accepte des questions de toute longueur et passe à l'échelle des gros index par pré-filtrage sur des empreintes binaires au-delà de 50 000 passages.

### 30 août 2026

**Tokenizer multilingue plus fiable sur le chinois et le japonais, et mesure de précision corrigée dans les exemples**

- *slm_bpe_corpus.py* : la réduction de corpus pour entraîner un tokenizer BPE (découpage en sous-mots) coupe désormais kana et caractères Han un par un, au lieu d'avaler une phrase entière comme une seule unité. On peut donc réduire un corpus multilingue sans le gonfler de millions d'unités vues une seule fois. L'auteur note que les proportions des caractères CJK s'écartent encore de la source, sans explication pour l'instant.
- *slm_advanced_train_ex, slm_advanced_gqa_train_ex, slm_transformer_configs_ex* : la précision de contrôle compare maintenant la prédiction au dernier token de la fenêtre, et non plus à tout le vecteur de cibles. L'exemple affiche « Next-token accuracy », le chiffre qui compte pour reconstruire le texte, et le seuil de 99,9 % a de nouveau un sens.
- *models/* : des checkpoints sont ajoutés au dépôt (modèles caractères et tokens, vocabulaires, et une variante GQA, où plusieurs têtes d'attention partagent les mêmes clés et valeurs). Les commits annoncent que la variante GQA reconstruit le même corpus avec un quart des paramètres et une fenêtre double. Le diff ne permet pas de vérifier ce chiffre, car les fichiers sont binaires.

➜ Cap : l'auteur prépare des tokenizers multilingues et rend ses évaluations plus rigoureuses, tout en publiant des checkpoints de référence pour comparer les architectures, notamment GQA.

<sub>Commits : [ca3b4fb](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ca3b4fbbc1d812d11cfc2e4bb841de7fea667113) [4534be7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4534be7c1da89457300b1e75de765579ddda188d)</sub>

### 29 août 2026

**Le contrôle du tokenizer mesure désormais la couverture d'une langue en caractères par token, et se lance seul**
- *slm_cygnus_foundation_ex (vérification du tokenizer)* : on obtient un verdict comparable d'une langue à l'autre, car le rapport est calculé en caractères par token (seuils : 3 et plus = bien couvert, moins de 2 = sous-servi), au lieu des octets qui avantageaient mécaniquement les écritures lourdes comme le japonais ou le cyrillique ; les octets par token restent affichés en colonne complémentaire.
- *slm_cygnus_foundation_ex (ligne de commande)* : l'option `--check-tokenizer` s'exécute désormais seule, sans `--build-tokenizer` ni `--train`, et figure dans l'aide d'utilisation.

➜ Cap : l'auteur cherche à rendre le modèle réellement multilingue et à pouvoir chiffrer équitablement le coût de chaque langue dès l'étape du tokenizer, avant tout entraînement.

<sub>Commits : [c11abbf](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c11abbfe839f515830ef52e58fc1cb8ad2e2a168)</sub>

### 28 août 2026

**Un modèle plus gros, un indexeur sémantique et une boîte à outils Python pour préparer, élaguer, distiller et évaluer des modèles**
- *Cygnus (fondation et instruct)* : le modèle passe d'environ 4 couches à 18 couches (640 dimensions, contexte de 1024 jetons, vocabulaire de 24 576 entrées), et une option `--check-tokenizer` mesure le coût du tokenizer par langue (octets par jeton, sur 7 écritures, code et Markdown) avec un test d'aller-retour.
- *slm_embed_ex* : nouvel exemple qui transforme du texte en vecteurs avec un modèle d'embedding GGUF, indexe un dossier de .txt/.md (découpage avec chevauchement, préfixes requête/document) et répond à une question par les passages les plus proches. L'index refuse un autre modèle que celui qui l'a construit et passe à un pré-filtrage par empreintes binaires au-delà de 50 000 passages.
- *slm_distill_ex* : l'entraînement mesure désormais une perte sur des fenêtres réservées (avant et pendant l'apprentissage), et l'enregistrement du professeur garde ses poids décompressés ; les élèves sont nommés « Dlib-SLM-largeurxcouches ».
- *Outils Python (slm_tools)* : on peut désormais constituer un corpus de tokenizer multi-sources puis le réduire à une version qui donne les mêmes fusions, préparer des corpus NIST et CVE, élaguer un modèle en profondeur avec récupération par distillation, générer un corpus par distillation de séquences depuis des modèles locaux, affiner en LoRA/DoRA, et comparer à une référence llama.cpp, des scores publiés ou une image test (perte, vision, benchmark).
- *Plateforme* : les exemples forcent la console Windows en UTF-8, et `sync_examples.sh` vérifie que les deux copies des exemples ne divergent pas.

➜ Cap : l'auteur passe d'un petit modèle de démonstration à une chaîne complète et vérifiable (tokenizer multilingue, élagage de modèles publiés, recherche sémantique), en comparant chaque étape à des implémentations de référence.

<sub>Commits : [f6af2e1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f6af2e1156032a40350b49eeeeb9bf23f6b1c147) [ef3cf69](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ef3cf69222a1dd742b22ccfb22426c3b6833e622) [49067f8](https://github.com/Cydral/Dlib-Transformer-extensions/commit/49067f83c4b8c8370b399d6f28be75772ad0ffbd) [f1d035f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f1d035f2e9005d6e052295d26600c40a1507a2e5) [5f214d1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5f214d1cda82f129575d0b3163f18fc7a89966c0) [7786ded](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7786dedc98baae244cc7aa79fd8812ded8ac095b) [db602b8](https://github.com/Cydral/Dlib-Transformer-extensions/commit/db602b80f4734792f58ba9535bab348480741f33)</sub>

### 27 août 2026

**Nouvelle topologie du modèle Cygnus : plus grand, plus profond, contexte étendu à 1024 tokens**
- *slm_cygnus_foundation_ex* : on peut désormais entraîner un modèle de fondation Cygnus dimensionné pour son propre vocabulaire (24 576 entrées au lieu de 5 850), avec 18 couches, une largeur de 640 et un contexte de 1024 tokens (au lieu de 300), soit un réseau étroit et profond avec des têtes d'attention de dimension 64.
- *slm_cygnus_foundation_ex* : le mélange d'experts (4 experts, 2 activés par token) stocke environ 269 M de paramètres mais n'en active que 151 M à l'inférence ; la capacité n'est payée qu'en mémoire, pas en calcul.
- *slm_cygnus_instruct_ex* : le programme d'instruction reprend exactement la même topologie, de sorte qu'un modèle de fondation se charge dans le bon réseau ; en cas de différence de forme, la désérialisation échoue explicitement au lieu de dégrader l'entraînement en silence.

➜ Cap : l'auteur passe d'un petit modèle de démonstration à un modèle de ~100 M de paramètres actifs dont chaque dimension est choisie en fonction de son propre tokenizer, plutôt qu'héritée d'un modèle publié.

<sub>Commits : [3bd7ca0](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3bd7ca013e72debafae7c194821afd64b9ae309c)</sub>

### 26 août 2026

**Distillation de petits modèles plus fiable et mesurable, banc d'essai face aux modèles publiés, et vérification du modèle derrière un index d'embeddings**

- *slm_prune_distill.py* : on peut distiller (transférer le savoir d'un grand modèle « professeur » vers un petit « élève » élagué) sur un mélange de corpus, avec une option `--multilingual` (anglais dominant plus huit langues) et des conversations d'instruction rendues avec le gabarit de chat du professeur ; la perte ignore désormais le remplissage (padding), l'évaluation est tenue à l'écart de l'entraînement, les lots sont lus en flux, le tokenizer est copié tel quel, le tirage est reproductible (`--seed`) et un Ctrl-C arrête proprement en sauvegardant l'élève.
- *slm_prune_distill.py* : l'élève est nommé d'après sa géométrie (`Dlib-SLM-largeurxcouches`), et son dossier en est dérivé automatiquement ; ce nom est écrit dans la config du modèle.
- *slm_benchmark.py* : on peut évaluer un modèle (ARC, HellaSwag, WinoGrande, PIQA, MMLU, via lm-eval) et le placer dans un tableau face à sept petits modèles publiés (Qwen, SmolLM2, Llama 3.2, Gemma 2, Phi-3), dont les chiffres de référence sont datés et sourcés dans un fichier JSON ; taille de lot fixe par défaut, et les erreurs de mémoire n'interrompent plus toute la série.
- *slm_distill_ex / slm_embed_ex* : l'entraînement C++ mesure maintenant une perte sur des fenêtres réservées (avant et après chaque époque), et l'indexation d'embeddings stocke une « empreinte » du modèle (une phrase fixe encodée) pour refuser une requête faite avec un autre modèle même au tokenizer identique ; les passages démarrent sur un début de mot, et les poids sont déquantifiés une seule fois, ce qui accélère indexation et enregistrement.

➜ Cap : l'auteur passe de « on sait distiller » à « on sait prouver que le petit modèle est bon », avec évaluation honnête, comparaison publique et garde-fous contre les erreurs silencieuses.

<sub>Commits : [2caee99](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2caee99bee319d534a571e35f0bf89f54c348014) [470106b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/470106bf0917f45afabe2503ab798dfb6e9153c2) [f12dbf9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f12dbf950d6594e0caa86c33271e5835d6bf1a36) [4330765](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4330765f7019eb44d462d17aa4b75e92439b04c1) [0b9e941](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0b9e941a758ac4151cec61be6bda9dd836b252a9) [fee7ae7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/fee7ae7bffb0f07c3683eaee1e954c28b532f898) [062bf63](https://github.com/Cydral/Dlib-Transformer-extensions/commit/062bf63293c0b34f1def9b03bbc2ead1daff1287) [3110513](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3110513e7ba91e29e655092b37264f38500d77fe) [85a7189](https://github.com/Cydral/Dlib-Transformer-extensions/commit/85a718903e15432ceb7f8e7363c59d0d80e40081)</sub>

### 25 août 2026

**Élagage en profondeur avec distillation d'un modèle, et recherche sémantique qui accepte toute longueur de question et tient sur de gros index**
- *slm_prune_distill.py* : on peut réduire un modèle de langage en supprimant les blocs les moins influents (ceux qui modifient le moins leur entrée), puis réparer la perte par distillation (le petit modèle imite le grand) ; le résultat reste un modèle ordinaire de sa famille, convertible en GGUF et lisible par la bibliothèque.
- *slm_prune_distill.py* : l'outil gère les modèles à couches hétérogènes (attention alternée), sauvegarde un tokenizer rechargeable, ajuste le taux d'apprentissage selon les pas d'optimisation réels, et annonce clairement le périphérique utilisé (avertissement si le GPU est introuvable) avec un suivi de vitesse dès les premiers pas.
- *slm_embed_ex* : une question de n'importe quelle longueur est découpée en morceaux et chaque passage est noté sur son meilleur morceau, au lieu d'être tronquée en silence.
- *slm_embed_ex* : au-delà de 50 000 passages, la recherche présélectionne des candidats par signature angulaire de 256 bits (comparaison rapide), puis les classe exactement par similarité cosinus ; l'option `--min-chunk` écarte les fragments trop courts à l'indexation sans pénaliser les questions brèves.

➜ Cap : l'auteur construit une chaîne complète « compresser un modèle, le convertir, le faire tourner et l'exploiter » avec sa bibliothèque, tout en préparant la recherche sémantique à passer à l'échelle de gros corpus.

<sub>Commits : [165e165](https://github.com/Cydral/Dlib-Transformer-extensions/commit/165e165b80dee84a00570c710e5c754271ac1ca2) [f9b11c9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f9b11c9e31d4eb4ab9c5f1cb719b4dfe39069d82) [9e8e3ba](https://github.com/Cydral/Dlib-Transformer-extensions/commit/9e8e3bac310eb03223ac6514f68fced40e3eea00)</sub>

### 24 août 2026

**Modèles d'embedding : transformer du texte en vecteurs, indexer des documents et les interroger**
- *runtime_transformer / lecture GGUF* : un modèle d'embedding (décodeur sans projection vers le vocabulaire) peut désormais être chargé, son dernier état caché est accessible, et le type de regroupement (« pooling », manière de réduire les positions en un seul vecteur : moyenne, premier ou dernier token) déclaré par le fichier est lu et affiché.
- *slm_embed_ex* : nouvel exemple en trois modes : indexer un dossier de .txt/.md (découpage en passages avec chevauchement), interroger l'index pour retrouver les passages les plus proches d'une question, ou calculer des vecteurs et leur similarité cosinus pour des textes donnés.
- *slm_embed_ex* : gère les préfixes « Query: » / « Document: » propres à la recherche, la troncature des vecteurs (Matryoshka, on garde les premières dimensions), et refuse un index construit avec un autre modèle.
- *Entraînement (correctifs)* : le tampon GPU des cibles de la perte est réaligné (évite une erreur « misaligned address »), et le gradient d'attention est remis à zéro avant écriture (évite des mises à jour parasites au premier pas).

➜ Cap : au-delà de la génération de texte, la bibliothèque s'ouvre à la recherche sémantique locale (RAG, retrieval-augmented generation), en réutilisant le même décodeur et les mêmes conteneurs GGUF.

<sub>Commits : [d03942a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d03942ae620d7bb9fa0290d1fd120281f0300c6b) [e5db488](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e5db48851196dd9e05d2c26a760a101550a9fe3c) [f367ec4](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f367ec47894f86ffbe72cf4e0f8577898eb9e964)</sub>

---

## Juillet 2026

**Cap du mois**

- **Chaîne complète de cycle de vie des modèles, dans dlib seul** : importer des modèles ouverts (GGUF, le format de poids de llama.cpp), les adapter (LoRA/DoRA, qui n'entraînent qu'une petite fraction des poids), les distiller (un petit modèle « élève » apprend d'un grand « enseignant ») puis les servir. Chaque étape est vérifiée contre des références (llama.cpp, PyTorch), avec des archives uniques et des pertes contrôlées.

- **Le multimodal devient natif** : la tour de vision (l'encodeur d'images) est désormais une partie du réseau dlib, entraînable de bout en bout, et même seule sur CIFAR-10, y compris sans étiquettes (Barlow Twins). Le texte seul laisse place à des modèles qui décrivent des images, servis via un endpoint de chat unique.

- **Du test en console à un service utilisable** : un serveur de chat compatible OpenAI, avec interface web, réglages d'échantillonnage par requête et un seul code pour les deux moteurs (dynamique et compilé). L'objectif est de brancher les outils existants et de servir des modèles variés en local.

- **Couverture élargie des familles de modèles** : Llama, Qwen2/3 (dont normalisation des têtes d'attention), Mixtral et Granite MoE (mélange d'experts), SmolVLM, avec détection automatique du format de chat. Le moteur à architecture lue à l'exécution devient le chemin principal, le réseau compilé restant limité aux modèles denses.

- **Fiabilisation en continu** : refus d'écrire des poids contenant des NaN, correction du taux d'apprentissage dans LoRA, pertes masquées par position, vérifications de cohérence du calcul incrémental. L'auteur traque systématiquement les écarts avec les implémentations de référence.

### 31 juillet 2026

**Distillation d'un modèle élève (plus petit) à partir d'un modèle enseignant, plus vision, LoRA et service de chat, avec des corrections de loss**

- *distillation (slm_distill_ex, loss_distillation_per_token, distillation_traces)* : on peut désormais choisir la forme d'un petit modèle, enregistrer une fois pour toutes les prédictions d'un grand modèle sur son propre corpus (fichier de « traces »), puis entraîner l'élève dessus, en mélangeant plusieurs enregistrements et en reprenant après interruption. L'élève s'entraîne à la fois sur le texte et sur la distribution de probabilités de l'enseignant.
- *slm_sequence_distill.py* : un script Python produit un corpus question/réponse à partir des réponses de modèles locaux (filtre refus, boucles, textes trop courts), utilisable pour le fine-tuning.
- *slm_gguf_import_ex / slm_gguf_runtime_ex* : un modèle multimodal (décodeur + tour de vision) peut être converti en une seule archive, décrit une image, et servi par HTTP avec images jointes via un service de chat commun aux deux programmes ; `--show-tokens` compare la tokenisation.
- *slm_lora_finetune_ex, slm_vit_classify_ex, slm_vit_ssl_ex* : fine-tuning LoRA/DoRA en deux étapes (connaissances puis tâche) ; un transformeur de vision s'entraîne de zéro sur CIFAR-10, avec ou sans étiquettes (Barlow Twins).

➜ Cap : l'auteur construit une chaîne complète de cycle de vie des modèles (importer, adapter, distiller, servir, y compris en vision) entièrement dans dlib, avec des mesures comparables aux outils de référence (lissage d'étiquettes désactivé par défaut, cibles de loss explicites par position).

<sub>Commits : [f6dda2b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f6dda2b5612cea2233c90538396baab6297569ca) [9139a7a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/9139a7a8f47aef9f26a3da87fca3ca2740e005ed) [3c40b46](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3c40b4684020f3148a8497474593c92f765f781e) [15d7bc8](https://github.com/Cydral/Dlib-Transformer-extensions/commit/15d7bc87523c35d6470255ce5fc496c65e951bb3) [2e65e5c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2e65e5ca723141621d9fdb738a530c5dacb30609) [85e5ef2](https://github.com/Cydral/Dlib-Transformer-extensions/commit/85e5ef272c3cd9aa9dc8f6b19a60ab2e3e91a19f)</sub>

### 30 juillet 2026

**Un endpoint de chat unique pour deux moteurs, et un garde-fou contre l'enregistrement de poids corrompus**
- *chat_service (dlib/server)* : on peut désormais décrire un serveur de chat au format OpenAI (API de discussion standard) qui sert un ou plusieurs modèles, avec température imposée, mode déterministe (génération gloutonne, toujours le mot le plus probable) et trace du prompt, et qui accepte une image par tour via une URL de données intégrée (data URL).
- *chat_service (dlib/server)* : le même code de service fonctionne avec le moteur à forme dynamique ou avec un réseau compilé depuis un en-tête généré, au lieu de deux endpoints à maintenir séparément (ici seule l'interface documentée est ajoutée, l'implémentation n'apparaît pas dans le diff).
- *slm_lora_finetune_ex* : le fine-tuning LoRA (adaptation légère du modèle par petites matrices) applique maintenant le taux d'apprentissage courant à chaque pas, au lieu d'une valeur fixée au départ, ce qui corrige les sous-réseaux qui restaient au taux initial pendant que le reste décroissait.
- *slm_lora_finetune_ex* : l'exemple refuse d'écrire l'archive de sortie si la dernière perte vaut NaN ou l'infini, préserve l'archive saine d'origine et suggère de baisser le taux d'apprentissage ou la taille de lot.

➜ Cap : l'auteur prépare un service d'inférence multimodal unifié et fiabilise la chaîne de fine-tuning pour qu'elle serve de base à des applications de chat réelles.

<sub>Commits : [15f6b0c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/15f6b0c070db001edaf0b1368fe5d9afe5dede1e)</sub>

### 29 juillet 2026

**Perte par position pilotée par les étiquettes, archive de modèle partagée, et deux tours de vision transformer entraînables sur CIFAR-10**
- *loss_cross_entropy_per_token (dlib)* : la perte lit désormais une colonne de cibles par échantillon au lieu de déduire les cibles des tokens d'entrée, ce qui permet enfin un vrai fine-tuning masqué (prompt et padding ignorés) ; un helper convertit les anciens jeux « un label par échantillon » et les exemples existants sont migrés.
- *model_archive (dlib)* : un format d'archive unique (réseau, tokenizer, bloc de normalisation d'image) sert à la conversion, au fine-tuning LoRA et à un nouveau `--probe-logits` sur archive ; les erreurs de format ou de vision sont explicites et l'archive réécrite est relue pour vérification.
- *vision_transformer_config (dlib)* : la couche d'entrée devient un paramètre, donc le même tour sert de backbone d'images autonome ; deux nouveaux exemples l'entraînent sur CIFAR-10, en classification supervisée et en auto-supervisé (Barlow Twins, sans étiquettes, évalué par plus proches voisins).
- *slm_lora_finetune_ex / slm_eval_loss.py* : le fine-tuning LoRA mesure la perte avant entraînement, masque le padding gauche dans l'attention et expose le lissage d'étiquettes ; un script PyTorch donne la perte de référence du modèle source pour comparer.
➜ Cap : fiabiliser le fine-tuning de modèles importés (perte vérifiable contre une référence, format d'archive unique) tout en faisant du tour de vision un composant réutilisable, entraînable sans légendes avant son branchement multimodal.

<sub>Commits : [6c2e25b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6c2e25be4f39619a4da72af3980ae884990e6fa4)</sub>

### 27 juillet 2026

**Un modèle de langage multimodal tout-en-un : la tour de vision (l'encodeur d'images) devient une partie du réseau Dlib, avec import, archive, service HTTP et outils de fine-tuning**

- *dlib/dnn (vision_transformer, modality_fusion)* : on peut déclarer un encodeur d'images (patchs, positions apprises, attention, « pixel shuffle » qui regroupe des patchs voisins) comme type de réseau compilé, puis l'insérer dans un décodeur de texte via une couche de fusion ; les vecteurs d'image écrasent les positions réservées par le prompt, et le gradient peut redescendre jusqu'à l'encodeur. La tour seule sert aussi de base pour classification ou embeddings d'images (`image_embedding`, `classifier`).
- *dlib/data_io + slm_gguf_import_ex* : avec `--mmproj`, on importe depuis un fichier GGUF (format de poids de modèles) le décodeur et la tour de vision ; `--convert` écrit une archive unique autonome (poids, tokenizer, normalisation des pixels), puis `--image` décrit une photo et `--serve` expose le modèle en HTTP. L'exemple `slm_vision_tower_ex` vérifie que la tour compilée donne exactement les mêmes valeurs que l'encodeur dynamique.
- *dlib/server (chat_service)* : un même service de chat (images en base64 incluses) sert désormais les deux moteurs, dynamique et compilé, au lieu de deux implémentations parallèles.
- *slm_tools (Python)* : scripts pour préparer des corpus NIST et CVE, affiner par LoRA/DoRA (adaptation légère des poids) et comparer à llama.cpp ou Transformers (chat, vision, image de test) ; correctifs au passage : gradient de softmax non initialisé, compteur de pas Adam manquant (NaN à la première mise à jour), epsilon du layer_norm réglable.

➜ Cap : faire de l'import de modèles ouverts un modèle multimodal unique, entraînable de bout en bout et vérifié contre des implémentations de référence.

<sub>Commits : [ece9e25](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ece9e25e187d6451e4f7bd76d1cea8ef7fcbedde) [b5de8ad](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b5de8ad2f08c01b20fb43b52bf55bbf466742ee0) [bfcc928](https://github.com/Cydral/Dlib-Transformer-extensions/commit/bfcc9283083b109a6e91bc5e93fc7cb53d464c09)</sub>

### 25 juillet 2026

**Le serveur compatible OpenAI sait désormais recevoir des images dans une conversation et les faire « voir » au modèle**
- *slm_gguf_runtime_ex (mode --serve)* : la nouvelle option `--vision` charge un fichier « projecteur » (le module qui transforme une image en vecteurs compréhensibles par le modèle) ; le serveur accepte alors des images jointes en JPEG, PNG ou BMP, encodées en base64 dans la requête.
- *slm_gguf_runtime_ex (mode --serve)* : les vecteurs de l'image sont injectés directement aux positions réservées dans le texte, au lieu de passer par des mots ; avant cela, l'image était simplement remplacée par une note disant que le modèle ne voit pas.
- *slm_gguf_runtime_ex (mode --serve)* : des garde-fous explicites : refus des URL distantes (seules les images intégrées sont acceptées), vérification que le projecteur correspond bien au modèle, et message clair si l'image est ignorée ou issue d'un tour précédent (seule l'image du dernier message est prise en compte).
➜ Cap : l'auteur fait passer son moteur de modèle de langage local du texte seul au multimodal (texte + image), tout en restant dans un service de chat simple et sans état.

<sub>Commits : [ec9166a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ec9166ae830e5d184d340d28befd069cac2a9271)</sub>

### 24 juillet 2026

**Fine-tuning par adaptateurs étendu aux couches feed-forward, tokeniseur BPE aligné sur GPT-4, et premier modèle multimodal (SmolVLM) capable de décrire une image**

- *Fine-tuning LoRA/DoRA (adaptateurs de bas rang, qui n'entraînent qu'une petite fraction des poids)* : on peut désormais adapter aussi les projections feed-forward (option `--lora-targets` avec la lettre `f`), avec une borne de largeur (`--lora-max-width`) qui écarte la tête de sortie sur le vocabulaire, et le nouvel exemple `slm_lora_finetune_ex` enchaîne deux étapes (corpus de connaissances puis questions-réponses) avec validation, rapport mémoire et fusion des adaptateurs avant l'écriture du modèle.
- *Tokeniseur BPE octet (découpage du texte en jetons)* : le pré-découpage suit désormais l'alternance de règles de la famille GPT-4 (espace de tête collé au mot, retours à la ligne groupés), ce qui corrige un gonflement de plus de 10 % sur du markdown ; l'option `--show-tokens` permet de comparer la segmentation avec llama.cpp.
- *Moteur d'exécution GGUF (vision)* : on peut charger la tour de vision d'un modèle multimodal (fichier `mmproj`), vérifier la cohérence de sa géométrie, encoder une image et injecter les vecteurs obtenus à des positions réservées du prompt (`set_input_embeddings`) ; vérifié sur SmolVLM-256M, qui décrit correctement une image de test.
- *Modèles de conversation* : le format idefics3 (SmolVLM/Idefics) est géré, avec ses marqueurs d'image, mais en vue unique seulement, sans découpage en recadrages.

➜ Cap : l'auteur veut qu'une même bibliothèque importe, affine et exécute des modèles ouverts, texte comme image, en vérifiant chaque étape contre les implémentations de référence.

<sub>Commits : [3cbe055](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3cbe0558df002eb47bc707b5e185da5cfb8092ad) [3158760](https://github.com/Cydral/Dlib-Transformer-extensions/commit/315876075dafab42f71dbad8662c18279607d58d) [cc615bf](https://github.com/Cydral/Dlib-Transformer-extensions/commit/cc615bfbc32f6ca27dccdde73b9986bff98a6768) [2ad3de3](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2ad3de3a55eed37ed46fbbdc5cd2f4d95f17725f) [d1a7164](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d1a7164d66053bbaeffdb84925f88cea51cb9c08)</sub>

### 23 juillet 2026

**Fine-tuning de modèles par adaptateurs LoRA/DoRA, avec préparation des corpus et création des jeux d'entraînement**

- *dnn (couche d'attention fusionnée, outils de réseau)* : on peut greffer sur les projections Q et V des adaptateurs LoRA ou DoRA (de petites matrices à bas rang qui apprennent seules, le modèle de base restant gelé), les activer, les fusionner dans les poids ou les retirer, et mesurer la part réellement entraînable du réseau ; le modèle adapté reproduit exactement son modèle de base avant le premier pas d'optimisation.
- *slm_gguf_import_ex* : un modèle open-weight importé depuis GGUF (format de fichier de modèles quantifiés) peut être adapté en ligne de commande (`--lora-rank`, `--lora-method`, `--lora-alpha`, `--lora-targets`), avec un rapport du nombre de paramètres entraînables.
- *data_io et dnn/finetuning_data* : lecture de corpus au format à marqueurs, tokenisation de documents bruts ou de paires question/réponse via le gabarit de conversation du modèle (le même prompt qu'à l'inférence), fenêtres causales ou à prompt masqué (seule la réponse est notée), découpage entraînement/validation reproductible et profil des longueurs.
- *Scripts Python d'exemple* : deux scripts téléchargent et nettoient un corpus NIST (alignement de connaissances) et un jeu de questions-réponses sur les CVE (failles de sécurité) pour alimenter les deux étapes de fine-tuning.

➜ Cap : le dépôt construit une chaîne complète de spécialisation d'un modèle open-weight existant (import, adaptation légère, corpus de domaine) plutôt que de seulement entraîner de petits modèles depuis zéro.

Note : le moteur runtime applique désormais le facteur d'échelle d'attention au produit des scores ; les archives runtime de modèles QK-Norm créées avant ce changement doivent être reconverties.

<sub>Commits : [80fcd59](https://github.com/Cydral/Dlib-Transformer-extensions/commit/80fcd5981d60a7afe7964c281d8c75324ed3bdc3) [a1a5f89](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a1a5f893555056472b82c28253920bf2e8ca9596) [41c8942](https://github.com/Cydral/Dlib-Transformer-extensions/commit/41c8942065752c2e924dab54c72e983fbd5975bc) [3c29b16](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3c29b16cd25ddaac0c2853c23f0442fa6bac0258) [85125df](https://github.com/Cydral/Dlib-Transformer-extensions/commit/85125dff417aa1b84767432a8eaed4a2700cfdf5) [8b4b01c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/8b4b01cd05272e9614638686708316e340bf9202)</sub>

### 22 juillet 2026

**Chat servi et chat interactif partagent désormais un seul moteur de génération, avec réglages d'échantillonnage par requête et import de modèles à QK-Norm corrigé**
- *dlib/dnn/text_generation.h* : une bibliothèque réutilisable (échantillonneur, assemblage du flux de tokens selon le gabarit de chat, boucle de génération avec arrêt, annulation et flux propre sans retour en arrière) permet à n'importe quelle interface de dialogue de produire exactement les mêmes réponses ; l'exemple expose aussi `--max-tokens` et `--trace-prompt` (affiche le prompt reconstruit, les ids et l'échantillonnage retenu) en chat comme en service.
- *server_chat / interface web* : l'API compatible OpenAI accepte `top_k`, `min_p` et `repeat_penalty` ; la fenêtre de réglages de l'interface propose ces surcharges (vides = préréglages du modèle) ainsi que des boutons « Reset settings » et « Reset database », et un prompt système vide est simplement omis.
- *chat_template / import GGUF* : le gabarit chatml injecte le prompt système canonique quand il est vide, le nom du modèle sert d'indice pour détecter Guanaco, le gabarit Granite est reconnu, et noms de fichiers et espaces de noms générés partent du nom de modèle nettoyé ; l'import vérifie en plus la dimension de tête, le QK-Norm et le ratio du réseau feed-forward avant de reprendre les poids.
- *transformer / gemm / chargeur GGUF* : les modèles à QK-Norm (normalisation des requêtes et clés par tête) sont importés correctement (permutation de rotation appliquée aux gammas, facteur 1/√head_dim appliqué au produit de scores plutôt qu'à la projection), et les produits matriciels par lots à plans 1×1 (cas d'un seul token, cache à une position) ne sont plus mal interprétés, ce qui débloque l'import statique et le mode incrémental.

➜ Cap : l'auteur cherche la parité exacte entre sa CLI et son serveur HTTP pour pouvoir servir en local, via une API compatible OpenAI, des familles variées de modèles GGUF (Qwen, Llama, Granite, Guanaco) avec leurs préréglages propres.

<sub>Commits : [8297fe8](https://github.com/Cydral/Dlib-Transformer-extensions/commit/8297fe89ae56469b02c908162cc6dde5a8e7075b) [55b8e0f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/55b8e0f8ac499216fda44240f381da0e9647ce37) [5afb4aa](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5afb4aace5f20ebcdadc43752bfc1a6124521646) [482ef3d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/482ef3d2c413427a46976c63aef5031eb1c243ce) [88c9adf](https://github.com/Cydral/Dlib-Transformer-extensions/commit/88c9adf44abeaef70f769327e913669f4069a343) [9b161d1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/9b161d1121d1e120f76c1cdb95d36e7715b0dd7f) [07a7963](https://github.com/Cydral/Dlib-Transformer-extensions/commit/07a79635e808647a12523708fd39997123f7b555) [e6090b7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e6090b76a3f82e8b50880d827e3cf35323c89b24)</sub>

### 21 juillet 2026

**Détection automatique du format de chat « guanaco », noms de modèles nettoyés et interface web plus complète**
- *Chat template (dlib)* : on peut désormais indiquer le nom du modèle pour détecter le format guanaco (format de dialogue « ### Human / ### Assistant » qui ne laisse aucune trace dans le tokenizer) ; l'indice du nom l'emporte sur un gabarit hérité du modèle de base lors de la conversion.
- *Nom de modèle (dlib)* : les noms affichés perdent leurs suffixes de quantification (Q4_K_S, Q8_0, F16…) et le marqueur « GGUF » ; les modèles servis sont étiquetés d'après le nom du fichier.
- *Exemple de chat en console* : l'affichage en flux retient les débuts de marqueurs d'arrêt et les espaces finaux, ce qui supprime les réponses dupliquées à l'écran.
- *Interface web de chat* : le bouton « Thinking » (mode de réflexion approfondie) passe dans la zone de saisie et se grise si le modèle n'a pas ce mode. Le message de commit mentionne aussi renommage et suppression dans l'app, horodatages, conversion Office/PDF en texte dans le navigateur et versions de réponse, mais ces éléments ne figurent pas dans la partie visible du diff.

➜ Cap : le projet vise un serveur de chat local qui reconnaît seul le format de chaque modèle GGUF et offre une expérience proche des interfaces grand public.

<sub>Commits : [a210cd1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a210cd113e84a4a306ee85f00c553770962c2448)</sub>

### 20 juillet 2026

**Serveur de chat web avec API compatible OpenAI et prise en charge du format de conversation IBM Granite**
- *server_chat (dlib)* : on peut désormais lancer un serveur HTTP qui expose un modèle local via une page de chat dans le navigateur (conversations conservées dans le navigateur, recherche, export, réponses affichées au fil de l'eau) et via l'API `/v1/chat/completions` (format OpenAI), ce qui permet d'y brancher les outils existants de cet écosystème.
- *slm_gguf_runtime_ex* : la nouvelle option `--serve <port>` sert un ou plusieurs modèles chargés côte à côte (liste de chemins séparés par des virgules, choix par le champ « model »), avec arrêt propre par Ctrl-C ; l'utilisateur peut aussi interrompre une génération en cours depuis l'interface.
- *chat_template_formatter (dlib)* : les modèles IBM Granite instruct (denses et à mélange d'experts) sont reconnus automatiquement, d'après leur gabarit déclaré ou leur jeton de fin, ou via `--template granite`.
- *hf_tokenizer (dlib)* : le gabarit de chat déclaré par le modèle source est désormais accessible par `chat_template()`.
➜ Cap : le moteur d'inférence local passe du test en ligne de commande à un service utilisable au quotidien, avec une interface prête à l'emploi et une compatibilité large avec les modèles de langage ouverts.

<sub>Commits : [96855b7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/96855b765b8ae5d4c4ef97369bfb6be309a9b721)</sub>

### 18 juillet 2026

**Moteur d'exécution : prise en charge des modèles à mélange d'experts (MoE) Mixtral et Granite MoE**
- *runtime_transformer* : on peut désormais charger et faire tourner un modèle GGUF « mixture of experts » (plusieurs sous-réseaux spécialisés, dont seuls quelques-uns sont activés par mot) pour les familles llama/mistral/mixtral/granitemoe, avec un routage classique (softmax, top-k, renormalisation) et un calcul groupé par expert, si bien que seuls les experts choisis sont déquantifiés.
- *gguf_model_spec* : détection de la famille Granite MoE et lecture des facteurs d'échelle globaux (embeddings, résidus, attention, logits) depuis les métadonnées GGUF, appliqués aux bons endroits du calcul ; les modèles denses ne changent pas.
- *runtime_transformer (sauvegarde)* : les modèles MoE s'enregistrent et se rechargent dans un nouveau format d'archive « rtm_2 » (les modèles denses gardent le format « rtm_1 » identique octet pour octet).
- *Vérification de compatibilité* : les MoE sont acceptés sur le moteur dynamique mais restent bloqués sur le réseau généré par templates ; les familles avec expert partagé ou autre routage (qwen2moe, deepseek) restent refusées.

➜ Cap : le moteur d'exécution dynamique devient le chemin principal pour accueillir des architectures de plus en plus variées de modèles du commerce, en commençant par les MoE, tandis que le réseau statique par templates reste limité aux modèles denses.

<sub>Commits : [8319e5c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/8319e5c5f0b1a0965b435043d7e7b3f56b584ea1)</sub>

### 17 juillet 2026

**Import de modèles Qwen2 (avec biais QKV) depuis GGUF vers le réseau dlib, et couche d'attention enrichie de biais optionnels**

- *gqa_attention_ (dlib/dnn)* : la couche d'attention fusionnée (Q/K/V calculés ensemble) dispose désormais d'emplacements de biais pour Q, K et V, activables par `set_qkv_bias_enabled`, ce qui permet de représenter la famille Qwen2 ; inertes par défaut, le flag est sérialisé, et en entraînement ces biais sont gelés (gradients mis à zéro).
- *import_gguf_weights (data_io)* : l'import de poids GGUF (format de fichier de modèles quantifiés) détecte automatiquement la présence de biais (`attn_q.bias`), les recopie en appliquant la même permutation RoPE (encodage de position par rotation) que les poids Q/K, et active le flag : un Qwen2-0.5B peut donc être importé dans le réseau typé, alors que le blocage « biais non représentables » est levé dans la vérification de compatibilité.
- *gguf_dequantize (data_io)* : la décompression Q8_0 passe par le même mécanisme de blocs que les autres formats quantifiés, sans nouveau format supporté.

➜ Cap : le projet cherche à faire d'un modèle open-weight (Llama, Qwen) importé un réseau dlib complet, entraînable ou utilisable en inférence, en comblant une à une les différences d'architecture entre familles.

<sub>Commits : [7f40149](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7f401494c34ca014e5880c24a04445aff63f27cd) [d97afea](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d97afeada4a802d8db99523529c8869ddecfff42)</sub>

### 12 juillet 2026

**Mode raisonnement pour les modèles « pensants » dans le chat en ligne de commande, avec affichage condensé de la réflexion**
- *chat_template (dlib)* : on peut désormais choisir, pour les modèles ChatML dotés d'un jeton « <think> » natif (type Qwen3), entre la trace de raisonnement complète et le mode sans réflexion (bloc de pensée vide, qui reste le défaut) ; la réflexion est retirée de la réponse finale dans les deux cas.
- *slm_gguf_runtime_ex* : l'option `--think` active le raisonnement dans le chat. La réflexion défile sur une seule ligne grisée, réécrite sur place (elle ne déborde ni ne fait défiler le terminal), puis s'efface quand la réponse apparaît, diffusée au fil de l'eau ; sur un modèle sans mode raisonnement, l'option est ignorée avec un message.
- *slm_gguf_runtime_ex* : l'option `--probe-step` vérifie que le calcul token par token (avec cache) donne les mêmes scores de sortie que le calcul du prompt entier, et affiche « CONSISTENT » ou « DIVERGENT » ; le message de commit indique une concordance exacte validée sur Qwen3.
- *slm_gguf_runtime_ex* : la largeur du terminal est détectée et les séquences d'échappement sont activées sous Windows, pour que l'affichage soit correct sur les deux plateformes.

➜ Cap : l'auteur rend le moteur d'inférence maison compatible avec les modèles à raisonnement actuels, tout en se dotant d'outils de vérification de la fiabilité de son calcul incrémental.

<sub>Commits : [ed9613d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ed9613d6a974c700e099289bec1f77f9f2a8ffa8)</sub>

### 11 juillet 2026

**Le moteur d'exécution charge désormais les modèles Qwen2 et Qwen3 (et les poids quantifiés IQ4_NL), avec un catalogue de structures de modèles prêtes à l'emploi**
- *Moteur d'exécution (runtime_transformer)* : on peut charger et faire tourner des modèles Qwen2 (qui ajoutent un petit décalage appris, un « biais », aux projections d'attention) et Qwen3 (qui normalise chaque tête d'attention), la convention de rotation des positions (RoPE) étant choisie automatiquement selon l'architecture.
- *Lecture de fichiers GGUF* : le format de quantification IQ4_NL (poids compressés sur 4 bits avec une table de valeurs non linéaire) est maintenant décompressé, ce qui ouvre d'autres fichiers de modèles prêts à télécharger ; les autres « i-quants » à grille restent non gérés.
- *Archives du moteur d'exécution* : la sauvegarde et le rechargement conservent désormais l'architecture, la famille, les paramètres RoPE, les biais et les normes par tête, donc un modèle importé peut être réenregistré puis relu sans perdre ces éléments.
- *Structures de décodeur (decoder_models.h)* : de nouvelles configurations exactes, prêtes à instancier, existent pour TinyLlama, SmolLM2, Llama 2/3, Mistral, Qwen2 et Qwen3, utilisables aussi pour entraîner ces structures de zéro.

➜ Cap : l'auteur vise une couverture large des familles de modèles ouverts avec un moteur d'exécution unique, en alignant ses résultats sur une implémentation de référence, tandis que le chemin d'import statique reste en retard (les biais Qwen2 y sont encore bloquants, et Gemma n'est pas encore géré).

<sub>Commits : [cc2bc66](https://github.com/Cydral/Dlib-Transformer-extensions/commit/cc2bc6682df20e40ec6c85b6793f2a8b850a8dd8) [6dd1cfa](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6dd1cfa37ef110a6935bb457f477641b15d15f58) [b29b68d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b29b68d730fd05948f118cfa7c5dd92f5f05946d) [ee49448](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ee49448d9b3857d620502a6985dfea5f5d03fef6)</sub>

### 10 juillet 2026

**Moteur d'inférence « runtime » : charger n'importe quel modèle GGUF sans recompiler, et discuter avec en conversation continue**
- *runtime_transformer (dlib)* : on peut charger un modèle de type Llama/Qwen au format GGUF dont l'architecture est lue à l'exécution (plus de recompilation par modèle) et obtenir les probabilités du prochain mot, avec un exemple en ligne de commande (`slm_gguf_runtime_ex`) qui affiche les tokens les plus probables pour comparer avec un autre moteur.
- *runtime_transformer (dlib)* : les poids peuvent rester quantifiés (compressés en peu de bits) en mémoire et ne sont décompressés qu'au moment où une couche s'en sert, ce qui réduit l'empreinte mémoire ; l'option `--resident` rétablit le mode tout décompressé, plus rapide.
- *runtime_transformer (dlib)* : un cache clé/valeur incrémental (mémoire des mots déjà lus, pour ne pas tout recalculer) permet de générer token par token ; quand il est plein, il évince les positions anciennes en gardant le début (« attention sinks »), d'où un mode `--chat` avec modèles de conversation, échantillonnage (température, top-k, top-p, min-p, pénalité de répétition) ou décodage glouton.
- *runtime_transformer (dlib)* : `--save-dat` écrit une archive autonome (modèle + tokenizer, quantification conservée) que l'on rouvre directement, sans le fichier GGUF d'origine.

➜ Cap : le projet passe d'un import de GGUF compilé modèle par modèle à un moteur d'inférence généraliste et économe en mémoire, capable de faire tourner des chats de bout en bout sur des modèles quantifiés.

<sub>Commits : [30bec1a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/30bec1a0e59f4ddb544895f0570c0be75debb4fe) [f99ec3a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f99ec3ae57a6404a53593a23ae647a910b9e29ee) [4e1d54d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4e1d54dfd7c6e78cc09cf1995a5a4a25b093f855) [2038a8b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2038a8b19b43ab92d5de4b5b5c1b2a785b828d2c)</sub>

### 9 juillet 2026

**Correction du décodage des quantifications GGUF et nouveau contexte réseau isolé**
- *gguf_dequantize* : les modèles quantifiés « k-quant » (poids compressés par blocs) se chargent désormais avec les bons poids, car les échelles de blocs de faible amplitude (nombres fp16 « subnormaux », très proches de zéro) n'étaient plus divisées par deux à tort.
- *network_context* : ce contexte d'exécution partagé (mode entraînement ou inférence, taille du cache de clés/valeurs de l'attention, remplissage, résidence des paramètres en mémoire hôte) devient un en-tête autonome et utilisable seul, sans tirer tout le transformeur.
- *transformer_config* : la taille de vocabulaire par défaut n'est plus une constante venue d'un exemple ; chaque instanciation doit donner la sienne.

➜ Cap : l'auteur fiabilise le chargement de modèles pré-entraînés quantifiés et structure la bibliothèque en modules indépendants, pour mieux faire tourner de grands modèles en inférence.

<sub>Commits : [5084be9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5084be98c7a68bd279d6abb59f3b3ada46e8c664) [2474cd9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2474cd96b26768e45a159379d9651b145743ca48) [a5fa695](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a5fa69593b361220b03a11132c0da4697de9b490) [cd03d6e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/cd03d6e8f0ad51d118968a55f83c0027ff26a5d0)</sub>

### 5 juillet 2026

**Import de modèles GGUF plus fidèle, chat au format Guanaco et chargement des poids à la volée depuis la mémoire hôte**
- *Import GGUF (gguf_model_spec, weight loader)* : le rapport d'import lit désormais le RoPE scaling (mise à l'échelle des positions pour les longs contextes) déclaré par le modèle ; un scaling linéaire est signalé comme bloquant, YaRN (variante de scaling) est noté comme non appliqué, et un diagnostic affiche la base RoPE réellement appliquée.
- *Modèles de chat (chat_template, hf_tokenizer)* : on peut dialoguer avec les modèles de format Guanaco (« ### Human / ### Assistant ») avec arrêt automatique sur « \n### » ; le format se détecte d'abord depuis le template déclaré par le modèle, désormais conservé dans le tokenizer sérialisé, ou se force par nom.
- *Transformer (couches d'attention)* : mode d'inférence optionnel où les paramètres d'une couche restent en mémoire hôte et ne sont copiés qu'au moment de leur usage, pour réduire la mémoire GPU ; l'entraînement n'est pas concerné.
- *slm_gguf_import_ex* : options `--template` (forcer le format) et `--offload-params`, archive .dat convertie rechargée directement dans le générateur (une seule copie du modèle en mémoire, ancien format non relisible), et vérification des poids déquantifiés sur plusieurs tenseurs.

➜ Cap : l'auteur transforme l'import GGUF en chaîne fiable pour faire tourner des modèles tiers variés (formats de chat, contextes longs, mémoire limitée), en traquant les écarts avec la référence llama.cpp.

<sub>Commits : [fe1b26f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/fe1b26f2c02e591a5137b83c1196fb1d3455ac26)</sub>

### 4 juillet 2026

**Chat avec modèles GGUF importés : format de conversation détecté automatiquement et un seul exemplaire du modèle en mémoire**
- *tokenizer (chat_template)* : un nouveau formateur reconnaît le style de conversation du modèle (Zephyr, ChatML ou texte brut) à partir de son tokenizer, et construit pour chaque tour les balises attendues, y compris le bloc vide qui coupe le mode « réflexion » de Qwen3.
- *tokenizer (chat_template)* : propose des réglages d'échantillonnage par défaut selon la famille (température, top-k, top-p, min-p, pénalité de répétition) et retire les passages `<think>…</think>` des réponses affichées.
- *slm_gguf_import_ex (chat)* : le chat fonctionne avec Zephyr (TinyLlama) comme avec ChatML (Qwen, SmolLM2) sans balises codées en dur, aussi bien depuis un GGUF que depuis un `.dat` converti ; le début de conversation (prompt système) est épinglé dans le cache d'attention (KV cache) pour que les premiers tokens ne soient pas évincés.
- *dlib (couche multiply_)* : la température se règle désormais sur un réseau déjà chargé via `set_multiply_value`, et les poids sont importés directement dans le générateur, ce qui évite de garder deux copies du modèle en mémoire.

➜ Cap : rendre l'import de modèles open-weight indépendant de la famille de modèle (format de dialogue, réglages) tout en réduisant l'empreinte mémoire, pour viser des conversations pratiques avec de vrais modèles.

<sub>Commits : [f77421f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f77421f036836c8e03e3896abf857ab5d39fb293) [6e7f8ce](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6e7f8ce916f9f6adc3db6547f82ff3e0fd6ae657)</sub>

### 3 juillet 2026

**Import de modèles GGUF plus fidèle, chat avec « attention sinks », rechargement de modèles convertis et RoPE étendu optionnel**
- *dlib (import GGUF, exemple slm_gguf_import_ex)* : on peut importer un modèle GGUF (format de poids de llama.cpp) avec RoPE classique forcé (les rotations de position, sans mise à l'échelle YaRN), l'epsilon des normes du modèle (`set_eps`) et un tokenizer aligné sur llama.cpp. Le cache clé/valeur (mémoire de l'attention) est vidé à l'import, ce qui corrige les réponses répétitives.
- *dlib (chat, cache KV)* : lorsque le cache est plein, il évince désormais la moitié des positions les plus anciennes en un seul bloc, en gardant les premières (BOS et prompt système, les « attention sinks »). Cela évite la dégradation en boucles répétitives des petits modèles. La longueur à conserver se règle avec `set_kv_cache_keep_length`.
- *slm_gguf_import_ex* : les fichiers générés (espace de noms, garde d'inclusion, préfixe de sortie) sont nommés d'après le modèle (`general.name`), et `--convert` puis `--load … --chat` permet de discuter avec un modèle déjà converti sans refaire l'import. Le chat affiche « thinking » puis la réponse complète, gère l'UTF-8 sous Windows et signale proprement les erreurs CUDA.
- *dlib (RoPE) et outils de diagnostic* : `rotary_positional_embedding_` accepte YaRN (extension du contexte au-delà de l'entraînement) en option, avec accès aux caches cos/sin. L'exemple HRM-ARC-AGI l'active avec `original_len` fixé à la fenêtre d'entraînement. `--probe-ids` et `probe_token_ids.py` comparent les prédictions de Dlib et de llama.cpp sur les mêmes identifiants de tokens.

➜ Cap : l'auteur cherche à rendre l'import de modèles de langage préentraînés (TinyLlama, Qwen3 0.6B) dans Dlib fidèle à llama.cpp et utilisable en conversation longue, en s'appuyant sur des outils de comparaison systématique.

<sub>Commits : [6a6d23d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6a6d23d984f7f8040f3d4336d9e458bbc1a6e54d) [7309020](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7309020afeb1683cd11cfe48156ed9839747a508) [79162e0](https://github.com/Cydral/Dlib-Transformer-extensions/commit/79162e0297847c37ccbcdd3279b1c2d6ee8b5bf9) [ae716be](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ae716bea6150737dbce8edb08438bcb60fa2e32a) [4f9e5b7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4f9e5b7b6440250114658389c6ff61e4c188a7ff) [ee158b1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ee158b10b69620cf52843d8ac46dcf99c89f1289) [16285e0](https://github.com/Cydral/Dlib-Transformer-extensions/commit/16285e0e4ab06e655c037213152ba7d95f8c4b64)</sub>

---

## Juin 2026

**Cap du mois**

- **Exécuter des modèles ouverts du commerce, pas seulement en entraîner de zéro** : l'auteur ajoute l'import GGUF (format de distribution de modèles open source) pour Llama puis Qwen3, avec lecture, tokenizer, chargement des poids et chat. Il ajoute aussi la prise en charge des formats quantifiés (poids compressés sur peu de bits, décompressés au chargement) et de nouveautés d'architecture comme QK-Norm (normalisation des requêtes et clés d'attention).

- **Fidélité numérique à llama.cpp comme critère de validation** : les sorties sont comparées token par token à cette référence, avec des options de réglage quand les logits divergent. Les limites restent assumées : IQ* exclus, pré-découpage BPE approximatif, Gemma et modèles à experts refusés.

- **Chaîne complète de petits modèles maison** : pré-entraînement, instruct et chat (exemples Cygnus, GQA + MoE) reposent sur une perte causale plus stable (masque de padding, z-loss, qui borne la dérive des logits). Cette piste est plus ancienne et semble passer au second plan derrière l'import de modèles tiers.

- **Chat plus réaliste** : modèle de conversation avec prompt système, préremplissage unique puis décodage incrémental sur cache clé/valeur persistant, sans tout recalculer à chaque tour.

- **Recherche sur le raisonnement et la récurrence modulable** : l'entraînement few-shot à paire retenue sur ARC-AGI avec HRM (réseau à deux niveaux) se poursuit, et la récurrence ACT (nombre de pas variable) devient optionnelle par composant pour éviter d'empiler les mécanismes. C'est la tendance la plus faible, avec peu d'activité récente.

### 29 juin 2026

**Import de modèles Qwen3 au format GGUF et prise en charge de toutes les quantifications courantes, avec chat multi-tours à modèle de conversation**
- *dlib (import GGUF)* : on peut désormais charger des modèles quantifiés en formats classiques (Q4_0, Q4_1, Q5_0, Q5_1, Q8_0, Q8_1) et en « k-quants » (Q2_K à Q6_K), c'est-à-dire des poids compressés sur peu de bits, décompressés en flottants au chargement (les i-quants IQ* restent exclus).
- *dlib (réseaux de neurones)* : l'architecture Qwen3 est supportée, avec une nouvelle couche de normalisation par tête d'attention appliquée aux requêtes et clés (QK-Norm), et une dimension de tête découplée de la taille d'embedding ; le générateur d'en-tête et le chargeur de poids lisent ces paramètres depuis le fichier GGUF.
- *slm_gguf_import_ex (chat)* : le chat utilise un modèle de conversation (bloc système puis tours utilisateur/assistant), avec option `--system` pour le prompt système et `--raw` pour s'en passer ; le contexte est traité en un seul préremplissage puis en décodage incrémental sur un cache clé/valeur persistant, sans tout recalculer à chaque tour.
- *hf_tokenizer* : le paramètre `allow_space_prefix` permet d'encoder la suite d'une conversation sans insérer un faux espace initial (SentencePiece) ; un script Python s'appuyant sur llama.cpp permet de comparer les sorties token par token avec la référence.

➜ Cap : l'auteur vise une inférence fidèle de modèles récents du commerce (Qwen3, formats quantifiés variés) en C++ pur avec dlib, validée par comparaison exacte avec llama.cpp.

<sub>Commits : [1b20f1e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1b20f1ef57fa72d422f79ebee02763a8bd7de3f4)</sub>

### 28 juin 2026

**Import de modèles Llama au format GGUF dans dlib : lecture, tokenizer, conversion des poids et génération de texte**
- *data_io (gguf_reader, gguf_model_spec)* : on peut ouvrir un fichier GGUF (format de distribution de modèles ouverts), détecter son architecture, vérifier qu'elle est compatible (Gemma et les modèles à experts sont refusés) et générer automatiquement l'en-tête C++ du réseau correspondant.
- *data_io (gguf_dequantize, gguf_weight_loader)* : les poids en F32, F16 ou Q8_0 (quantifié sur 8 bits) sont convertis en flottants et chargés dans un réseau dlib. Deux options (permutation des lignes pour RoPE, échange des couches gate/up) permettent d'ajuster le chargement quand les logits diffèrent d'une référence comme llama.cpp.
- *dnn (decoder_transformer_config)* : on peut décrire un décodeur de type Llama, Mistral ou Qwen dense avec une taille de couche feed-forward exacte (rapport fractionnaire), sans projections à biais pour la FFN ni la sortie. Les couches SwiGLU et le transformer acceptent désormais un type de couche linéaire au choix.
- *tokenizer (hf_tokenizer)* : un tokenizer chargé depuis un GGUF (SentencePiece ou BPE au niveau octet) encode, décode et se sérialise. Le pré-découpage BPE n'est qu'une approximation ASCII du GPT-2, donc pas d'équivalence exacte garantie pour tous les modèles.
- *exemple slm_gguf_import_ex* : en ligne de commande, on peut sonder les logits d'un prompt, discuter en interactif avec le modèle importé ou le convertir en fichier dlib sérialisé. Il faut compiler en deux phases, l'en-tête généré devant exister avant le second build.

➜ Cap : dlib sert désormais à exécuter et affiner des modèles ouverts préentraînés, et plus seulement des modèles entraînés de zéro, avec une validation numérique contre llama.cpp encore à faire.

<sub>Commits : [ff2a15b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ff2a15b50cdb51bfa0fb0d8397f1b9a31965c30f) [5596e0b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5596e0b039a023c83862ee35ebdd8a602c76b207) [0485dee](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0485dee46399c3aee7e318973156688eecb30de3)</sub>

### 20 juin 2026

**Les blocs transformer peuvent désormais se passer de la récurrence ACT dans la couche feed-forward**
- *dlib/dnn/transformer.h* : on peut choisir, via un paramètre de gabarit `UseAct`, d'envelopper ou non la couche feed-forward SwiGLU dans une boucle ACT (Adaptive Computation Time : le bloc se répète un nombre de pas variable) ; `transformer_stack` garde `true` par défaut, donc l'existant ne change pas.
- *dlib/dnn/transformer_config.h* : `hrm_transformer_config` gagne un paramètre `use_act` (faux par défaut, car le HRM, réseau à deux niveaux H/L, récurre déjà au niveau module) et expose la constante `USE_ACT`, transmise aux sous-réseaux H et L en variante unifiée GQA (attention à têtes clé/valeur partagées).
- *slm_transformer_configs_ex.cpp* : l'exemple affiche la taille du modèle (total et actif) une seule fois, après la première étape d'entraînement et la synchronisation du réseau avec le trainer, et la configuration HRM choisie passe à 4 couches H et 4 couches L.

➜ Cap : l'auteur rend la récurrence modulable par composant pour combiner proprement plusieurs mécanismes (ACT, HRM) sans les imbriquer.

<sub>Commits : [8f23409](https://github.com/Cydral/Dlib-Transformer-extensions/commit/8f23409b8b597d38dea70ad158efcf1742cdef82)</sub>

### 13 juin 2026

**Pas de nouveauté fonctionnelle** (retrait du mode de génération et de l'analyse MoE, réglages par défaut et affichage de progression d'entraînement ajustés)

<sub>Commits : [da756aa](https://github.com/Cydral/Dlib-Transformer-extensions/commit/da756aa511fc3302f056f5bf22bd747fcb6e7a7b) [3bb7629](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3bb7629d91f3777ace1da422510130de6de46806)</sub>

### 6 juin 2026

**Perte per-token avec masque de padding et z-loss, exemples Cygnus (pré-entraînement + instruct/chat), HRM/ARC-AGI avec entraînement few-shot**
- *dlib (loss_cross_entropy_per_token)* : la perte de modèle de langage supervise désormais chaque position, ignore les positions de padding côté entrée (`set_pad_index`) et accepte une régularisation « z-loss » (`set_z_loss_weight`, qui borne la dérive des logits, les scores bruts avant softmax), en CPU comme en CUDA, avec variante à plusieurs indices ignorés.
- *slm_cygnus_foundation_ex* : nouvel exemple de pré-entraînement d'un petit modèle GQA + MoE (experts spécialisés, 2 actifs sur 4 par token) avec tokenizer BPE, fenêtres contiguës sans padding ni bruit d'augmentation, z-loss activée et corpus volumineux lu par morceaux depuis le disque ; il remplace l'exemple « euro_moe ».
- *slm_cygnus_instruct_ex* : nouvel exemple de fine-tuning sur paires question/réponse (gel relatif via multiplicateurs de taux d'apprentissage, token de fin appris) et de chat interactif avec cache KV et échantillonnage (température, top-k, top-p, pénalité de répétition, min-p) ; il remplace le chatbot.
- *arc_agi / HRM* : trois générateurs de données d'entraînement sont documentés, dont un mode « few-shot à paire retenue » (démonstrations = autres paires, cible = la paire masquée), désormais utilisé par l'exemple HRM (fenêtre 768, config HRM canonique plus petite).

➜ Cap : l'auteur consolide une chaîne complète de petits modèles (pré-entraînement, instruct, chat) autour d'une perte causale plus stable, tout en poussant le raisonnement few-shot sur ARC-AGI.

<sub>Commits : [695f44e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/695f44e3221407c0d09dda3524e066624def928d) [999e843](https://github.com/Cydral/Dlib-Transformer-extensions/commit/999e8434b6c7351bc3f7549c092e324e5f204fd1) [b0b4591](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b0b4591f76c224503a179083bdae77c1c518dc26) [969f6ce](https://github.com/Cydral/Dlib-Transformer-extensions/commit/969f6ced303d54c95e427ccebae561cf2088f887) [35dcc0f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/35dcc0f1b7c9cf5a0af7c2f05ba4bf0e88f51071) [10511e7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/10511e7c9be1e2a36fa01773a412d54a7abd4116) [96b1624](https://github.com/Cydral/Dlib-Transformer-extensions/commit/96b1624cede993160357c318eb02901d5a77cf57)</sub>

---

## Mai 2026

**Cap du mois**

- **Génération rapide par cache KV, de bout en bout** : l'auteur fusionne l'attention en une seule couche (GQA, RoPE, masque causal, cache) et la branche partout : modèle à experts, chatbot, exemples. Le cache (mémoire des clés/valeurs déjà calculées) évite de tout recalculer à chaque token, et la vérification octet par octet sert de critère d'exactitude. Seul le modèle HRM n'en profite pas encore et recalcule tout.

- **Vers des architectures de type LLaMA** : normalisation RMS par position, opérations de découpage/fusion des têtes d'attention, reshape qui réordonne réellement les données, et RMSNorm utilisable sur deux axes (y compris derrière des couches fc). Le tout reste en parité CPU/GPU, et l'ancienne version « chaînée » reste sélectionnable pour migrer progressivement (les anciens modèles sauvegardés ne se rechargent plus tels quels).

- **Petit modèle multilingue économe et entraînable sur gros corpus** : le nouvel exemple *slm_euro_moe_ex* combine tokenizer BPE de 5850 entrées, experts épars (2 sur 4 actifs par token) et tokens relus en flux depuis le disque, pour dépasser la mémoire disponible. Les modes fine-tune et prompt n'y sont encore que des squelettes.

- **Chaîne complète pré-entraînement puis fine-tuning d'instructions** : perte qui ignore une liste de tokens (seule la réponse est apprise), augmentation par tokens aléatoires, AdamW, gel partiel des couches et vérification de compatibilité tokenizer/modèle. Ces outils sont ajoutés à la bibliothèque, donc réutilisables.

- **Exemples plus légers et diagnostics plus fiables** : vocabulaire réduit, séquences plus courtes, lots plus gros, comptage exact des paramètres des modèles à experts et progression d'entraînement plus lisible, pour des essais rapides sur de petits modèles.

### 25 mai 2026

**Nouveau modèle multilingue GQA+MoE avec entraînement en flux sur disque, génération avec cache KV dans le chatbot, et reshape multi-têtes**
- *slm_euro_moe_ex* : on peut désormais construire un tokenizer BPE (découpage du texte en sous-mots) de 5850 entrées sur un gros corpus échantillonné, puis pré-entraîner un petit modèle à experts spécialisés (MoE : seuls 2 experts sur 4 travaillent par token) ; les tokens sont stockés par blocs sur disque et relus en flux, ce qui permet d'entraîner sur des corpus qui ne tiennent pas en mémoire (les modes fine-tune et prompt ne sont que des squelettes).
- *slm_chatbot_ex* : le chatbot génère maintenant en deux temps (lecture du prompt en une passe, puis un token à la fois grâce au cache KV, qui évite de recalculer le passé), avec option déterministe ; le fine-tuning ignore les tokens de la question dans la perte (seule la réponse est apprise), vérifie la taille du vocabulaire et utilise AdamW, avec un gel partiel des couches.
- *slm_transformer_configs_ex* : l'architecture « moe » génère avec le cache KV (le HRM, non compatible, retombe sur le calcul complet), et le HRM utilise maintenant l'attention GQA fusionnée.
- *dlib (reshape_to_)* : la couche de reshape reconnaît automatiquement les motifs « découpage en têtes » et « fusion de têtes » d'attention et réordonne réellement les données (avant, un simple changement de forme les mélangeait), avec sérialisation du mode.

➜ Cap : l'auteur vise un petit modèle de langage multilingue, économe grâce aux experts épars, entraînable sur de gros corpus et utilisable en chat avec une inférence rapide par cache KV.

<sub>Commits : [9fb6f19](https://github.com/Cydral/Dlib-Transformer-extensions/commit/9fb6f196c9e1b327e40d6dc0ca1bbe6ec5d75739) [a275456](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a27545659ac785fdcc74eb196d5bc2f658998995) [c27fbd6](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c27fbd64d8e8d25fc38155d1facd2ff8c8222632)</sub>

### 16 mai 2026

**Attention GQA fusionnée avec cache KV : génération de texte incrémentale, et nouvel exemple dédié**
- *transformer (couche gqa_attention_)* : une seule couche regroupe l'attention à requêtes groupées (GQA : moins de têtes K/V que de têtes Q), les positions rotatives (RoPE), le masque causal et un cache KV (mémoire des clés/valeurs déjà calculées), avec fenêtre glissante automatique quand le cache est plein.
- *network_context* : on peut désormais choisir le mode d'inférence (complet, préremplissage du prompt, puis un jeton à la fois) et fixer la capacité du cache ou demander son vidage, ce qui permet de générer sans tout recalculer à chaque jeton.
- *HRM et MoE (transformer_config)* : le modèle hiérarchique HRM peut utiliser cette attention GQA via un choix d'implémentation et un nombre de têtes K/V ; le modèle à experts (MoE) l'utilise par défaut. Pour HRM, le cache reste inutilisé et la génération recalcule tout à chaque pas.
- *Exemples* : nouvel exemple d'entraînement GQA avec cache KV et son modèle pré-entraîné, plus un choix de stratégie de génération (cache ou passe complète) dans l'exemple de configurations ; les exemples SLM de compression prédictive et MoE sont ajoutés à la compilation.

➜ Cap : l'auteur vise une inférence rapide de petits modèles de langage en C++ pur, en remplaçant les chaînes de couches élémentaires par des couches fusionnées.

<sub>Commits : [cc429c5](https://github.com/Cydral/Dlib-Transformer-extensions/commit/cc429c540c53b7ff836a105c48e558841849e809) [fb1c6ee](https://github.com/Cydral/Dlib-Transformer-extensions/commit/fb1c6eebf82a60bdcda11241bda1122d719abd6d) [c8d3b1c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c8d3b1c0a4e38d7970de947f6f8a691e526111af) [9ad26fc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/9ad26fc5dd3f48fb92ce056f6fa17bec7667fa88) [61249b1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/61249b19b6baae240b4566d0eee2f2aeaf94eab6) [38f2a87](https://github.com/Cydral/Dlib-Transformer-extensions/commit/38f2a87080f74b1982a760dcf4b9165e93d6b108)</sub>

### 15 mai 2026

**Pas de nouveauté fonctionnelle** (ajustement d'un paramètre par défaut, nettoyage d'un test de diagnostic, mise à jour de modèles sérialisés et de commentaires)

<sub>Commits : [28f9d34](https://github.com/Cydral/Dlib-Transformer-extensions/commit/28f9d34c9fbd50696f2b7e2bbd5f9048da749c9c)</sub>

### 14 mai 2026

**La normalisation RMSNorm peut désormais s'appliquer sur la dimension d'embedding en position nc ou en position k**

- *dlib (rms_normalize / rms_normalize_gradient, CPU et CUDA)* : on peut choisir via un paramètre `axis_is_nc` l'axe sur lequel on normalise chaque vecteur par sa racine de moyenne quadratique (RMS), soit le long de nc (disposition « linéaire » des transformers), soit le long de k (disposition après une couche fc), avec calcul avant et rétropropagation (backward) pour les deux.
- *dnn::rms_norm_ (couche)* : la couche détecte seule l'axe d'embedding (k si la dimension k est >1, sinon nc), dimensionne en conséquence son vecteur gamma (poids d'échelle appris), et sauvegarde/affiche ce choix dans la sérialisation et la description du réseau.
- *Tests* : la vérification couvre les deux axes (sortie, gradient, gamma, différences finies numériques, cohérence CPU/CUDA).

➜ Cap : l'auteur rend ses briques de transformers (type LLaMA) utilisables aussi derrière des couches fc, donc dans des architectures plus variées, tout en gardant la parité CPU/GPU.

<sub>Commits : [bbe65fb](https://github.com/Cydral/Dlib-Transformer-extensions/commit/bbe65fb015e54541bae4483375c65909e6443a6d) [1b90bae](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1b90baec7b4b9c6a40b5e90dbf665bf60176f0f9)</sub>

### 10 mai 2026

**Génération de texte avec cache clé/valeur (KV cache), normalisation RMS par position et réorganisation des têtes d'attention**
- *Transformer GQA (attention unifiée)* : on peut désormais générer du texte token par token sans recalculer tout le contexte, via trois modes d'inférence (full, prefill, incremental) pilotés par `network_context`, avec un cache K/V par couche (mémoire des calculs passés de l'attention) qui glisse automatiquement quand la fenêtre est pleine.
- *Exemple slm_advanced_gqa_kvc_train_ex* : nouveau programme qui entraîne le modèle, vérifie que le chemin avec cache donne la même prédiction qu'un passage complet, puis génère et compare le texte octet par octet à l'original.
- *Couche RMSNorm et tenseurs* : la normalisation RMS (normalisation par la racine de la moyenne des carrés) s'applique maintenant à chaque position séparément, comme dans LLaMA, avec un coefficient `gamma` par dimension d'embedding, en CPU et CUDA.
- *tensor_tools* : nouvelles opérations `split_heads` / `merge_heads` (CPU et CUDA) pour passer d'un tenseur plat à un tenseur multi-têtes et inversement ; la RoPE (encodage de position par rotation) accepte aussi des caches de longueur différente de l'entrée, ce qui sert à l'inférence incrémentale.

➜ Cap : le dépôt rapproche son transformer des architectures modernes de type LLaMA et vise une génération rapide et exacte grâce au cache, en gardant la vérification octet par octet comme critère.

<sub>Commits : [9c8ff30](https://github.com/Cydral/Dlib-Transformer-extensions/commit/9c8ff3096c1efc5abc40bfd310d18d4e14e642d2) [5b2f62f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5b2f62ff8a9f97f29e87b4a44b7a4647bba7f9e0)</sub>

### 5 mai 2026

**Pas de nouveauté fonctionnelle** : correction de bogue. Dans la rétropropagation du transformer, les gradients des poids (sortie d'attention, Q, K, V) ne s'accumulent plus par erreur dans les tampons de sortie. L'exemple GQA affiche aussi un nombre de paramètres tenant compte de la longueur de séquence.

<sub>Commits : [756c23c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/756c23c7818c87fba9f11c822cb1672f151a09d6)</sub>

### 4 mai 2026

**Couche d'attention GQA fusée et choix entre implémentation « chaînée » et « unifiée » pour les transformeurs**
- *dlib (dnn/transformer.h)* : une nouvelle couche `gqa_attention_` regroupe en un seul bloc les projections Q/K/V/sortie, la rotation de position (RoPE), la répétition des têtes de clés/valeurs (GQA, où plusieurs têtes de requêtes partagent les mêmes têtes K/V), le masque causal et le softmax, avec passes avant/arrière et sauvegarde des paramètres.
- *dlib (dnn/utilities.h)* : un adaptateur `layer_helper` permet d'utiliser une couche sans paramètres (RoPE, masque triangulaire) comme brique interne d'une autre couche, et de sauvegarder/restaurer son état.
- *dlib (transformer_config.h)* : `gqa_transformer_config` accepte un nouveau paramètre `attention_impl` (`chained` par défaut, ou `unified`) pour choisir à la compilation l'ancienne pile ou la nouvelle, et vérifie que la dimension d'une tête est paire (exigence de RoPE) ; le descriptif du modèle affiche l'implémentation retenue.
- *Exemples* : `slm_advanced_gqa_train_ex` entraîne désormais avec l'implémentation unifiée ; la config « hrm » de `slm_transformer_configs_ex` passe à num_layers/2 et à une taille de lot divisée par deux.

➜ Cap : l'auteur fusionne l'attention en une seule couche plus efficace tout en gardant l'ancienne version sélectionnable, pour migrer progressivement ; noter que les modèles sauvegardés avec l'ancienne étiquette « rope_ » ne se rechargeront plus tels quels.

<sub>Commits : [697a5bb](https://github.com/Cydral/Dlib-Transformer-extensions/commit/697a5bbdeb2548de5fa0e87955bdf91df3796011)</sub>

### 2 mai 2026

**Perte d'entraînement masquée par liste de tokens, augmentation par tokens aléatoires et pipeline de fine-tuning chatbot sur réponses seules**
- *dlib (loss_cross_entropy_per_logit)* : on peut désormais ignorer plusieurs identifiants de tokens à la fois dans la perte (CPU et CUDA), donc n'entraîner que sur les tokens de réponse en masquant la question et les balises de rôle ; la liste est sauvegardée avec le modèle.
- *dlib (augment_training_dataset)* : nouveau mode « token aléatoire » qui remplace des tokens par d'autres tirés au hasard dans une plage du vocabulaire (hors tokens spéciaux, au mieux), en plus du remplacement unique par `<unk>`.
- *slm_transformer_configs_ex* : le pré-entraînement entraîne le tokenizer BPE (découpe du texte en sous-mots) s'il manque, ajoute des échantillons « démarrage à froid » (prompts courts complétés à gauche, plafonnés à ~5 %), passe la fenêtre à 192 tokens, teste la génération sur prompt court, et la taille du modèle devient un paramètre de compilation.
- *slm_chatbot_ex* : le fine-tuning Q/R masque les tokens de la question, gèle partiellement le modèle (multiplicateur 0,3, projection finale et normalisation à 1,0), utilise AdamW avec un taux d'apprentissage de 5e-5, vérifie la compatibilité tokenizer/modèle et sécurise l'inférence interactive.

➜ Cap : l'auteur transforme l'exemple de modèle de langage en chaîne complète pré-entraînement puis fine-tuning d'instructions, avec des outils de perte et de données réutilisables dans la bibliothèque.

<sub>Commits : [6778220](https://github.com/Cydral/Dlib-Transformer-extensions/commit/67782202915af0d1f472fd5b45520e8da0d3638f) [5551689](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5551689f7fb68078bfa7711b02c9b9c0212d0167) [3daf08a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3daf08a8b637582e3b73f5e9e908d4d242453f3d) [f51d34d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f51d34db3ecdea5ad941fd1444a2ef20608ff308) [5ec236a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5ec236aa2b48166d44b36b6f8c80ee072b5e216f)</sub>

### 1er mai 2026

**Comptage correct des paramètres des modèles à experts multiples et affichage de progression d'entraînement plus lisible**
- *dlib (transformer.h, Mixture-of-Experts)* : le nombre de paramètres total et actif d'une couche à experts (plusieurs sous-réseaux spécialisés dont seuls quelques-uns sont activés par entrée) est désormais exact même si seule une partie des experts a déjà été initialisée, par exemple après un passage avec top_k inférieur au nombre d'experts.
- *slm_transformer_configs_ex* : la ligne de progression de l'entraînement a des colonnes de largeur fixe (époque, perte, taux d'apprentissage, vitesse), se met à jour sur place sans caractères résiduels et se termine par un saut de ligne.
- *slm_transformer_configs_ex* : les valeurs par défaut de l'entraînement changent (lot de 128 au lieu de 64, bêta2 d'AdamW à 0,98 au lieu de 0,998), et les exemples sont réalignés sur un vocabulaire plus petit (1400 jetons au lieu de 2000, séquences de 50 au lieu de 100, bruit d'augmentation de 0,01 au lieu de 0,03).

➜ Cap : l'auteur resserre ses exemples vers des petits modèles plus légers et plus faciles à entraîner, tout en fiabilisant les outils de diagnostic des architectures à experts.

<sub>Commits : [343397e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/343397e42cdfb025d1a3944f9de58b49ef3b16ca) [9fff959](https://github.com/Cydral/Dlib-Transformer-extensions/commit/9fff9590468be1a32a1ae5fa3c66b181515876a9) [2b1afe7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2b1afe76263120e0e6ac606ebcbe79f6b30bf8d9)</sub>

---

## Avril 2026

**Cap du mois**

- **Les petits modèles de langage sortent du simple chat pour des usages détournés** : compression de fichiers sans perte (prédiction d'octets, puis de tokens BPE, avec codage entropique, modèle externe optionnel et contrôle CRC32) et chatbot spécialisé sur les trous noirs. C'est la tendance la plus forte, présente sur presque toutes les entrées.

- **La bibliothèque devient une boîte à outils de transformers « clés en main »** : configurations prêtes à l'emploi (`fused_transformer_config`, GQA + MoE, HRM) que les exemples réutilisent au lieu de redéfinir le réseau à la main, avec vérifications à la compilation et comptage des paramètres totaux et actifs pour comparer les modèles.

- **Les architectures avancées sont consolidées** : le mélange d'experts (MoE, des sous-réseaux spécialisés choisis par un routeur) gagne un routeur appris de bout en bout, un plafond de charge par expert, plus de stabilité et une pénalité d'équilibrage qui décroît. Le modèle récurrent hiérarchique (HRM) est adopté pour ARC-AGI, un jeu de puzzles de raisonnement visuel, au détriment de l'exemple MoE isolé.

- **Le dernier cap est la capacité et le passage à l'échelle** : blocs « squeeze-and-excitation » élargis (plus expressifs, plus coûteux), modèles pré-entraînés régénérés, tokenizer BPE parallélisé au-delà de 10 000 octets et opérations GPU dédiées pour l'attention groupée.

- **Un souci mineur d'outillage** : l'export graphique des architectures décrit désormais MoE et HRM. Le format de sauvegarde MoE a changé, donc les anciens modèles ne se rechargeront probablement plus.

### 23 avril 2026

**Blocs « squeeze-and-excitation » des transformers élargis (plus de capacité) et nouveaux modèles livrés**
- *dlib/dnn (transformer_config.h)* : le bloc SE (squeeze-and-excitation, petit réseau qui repondère les canaux) passe de vocab/8 → vocab/16 à vocab/2 → vocab/4 neurones, soit des modèles de langage plus expressifs, au prix d'un calcul plus lourd.
- *Modèles pré-entraînés* : les modèles caractères, tokens et tokens GQA (attention groupée) sont régénérés, et un fichier de vocabulaire du tokenizer est ajouté, pour utiliser directement ces modèles avec la nouvelle architecture.
- *Compresseur prédictif* : le modèle du compresseur et son fichier de test enwiki.txt.dpc sont mis à jour, ce qui permet de compresser du texte avec le réseau remanié (contenu des fichiers binaires non vérifiable dans le diff).

➜ Cap : l'auteur cherche à gagner en qualité de modélisation en augmentant la capacité des blocs du transformer, quitte à alourdir le modèle.

<sub>Commits : [4d7ad02](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4d7ad02fe66777ae49813bccb357ce739dd813a8)</sub>

### 19 avril 2026

**Compresseur de fichiers sans perte par prédiction de tokens, et tokenizer BPE parallélisé**
- *slm_tok_predictive_compressor_ex* : on peut désormais compresser un fichier en le découpant en tokens (BPE : fragments de mots fréquents) puis en laissant un petit Transformer prédire le suivant, seuls les ratés étant stockés, avec un modèle réutilisable ou intégré au fichier et une vérification CRC32 à la décompression.
- *bpe_tokenizer* : `encode` et `decode` se répartissent automatiquement sur plusieurs threads dès que le texte dépasse 10 000 octets, sans changer le résultat.
- *fused_transformer_config* : le réseau prêt à l'emploi gagne une petite tête de classification intermédiaire (couches denses avec normalisation et dropout) avant la sortie sur le vocabulaire.
- *slm_basic_train_ex* : l'exemple de base utilise maintenant cette configuration prête à l'emploi au lieu de réécrire le réseau à la main.

➜ Cap : l'auteur utilise ses petits modèles de langage pour des tâches concrètes comme la compression sans perte, tout en accélérant la chaîne de tokenisation pour traiter de gros corpus.

<sub>Commits : [1ea4f2a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/1ea4f2a8412f9e37c1161ae78fcdfe4739cfee21) [aa9c41b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/aa9c41b98d8b815a1b23145ce1c69befc487eec1)</sub>

### 11 avril 2026

**Compresseur de fichiers prédictif : modèle externe optionnel, codage entropique et entraînement par échantillonnage**
- *Compresseur prédictif (exemple dlib)* : on peut compresser sans embarquer le modèle dans le fichier (`--no-embed-model`, un octet de drapeaux dans l'en-tête l'indique) ; la décompression recharge alors le modèle depuis le fichier externe, ce qui donne un fichier bien plus petit.
- *Compresseur prédictif (exemple dlib)* : le flux de bits produit par la prédiction passe désormais dans un second codeur entropique (le `compress_stream` de dlib, qui réduit encore les données par statistiques), avec affichage des tailles avant et après ; l'entraînement tire ses mini-lots au hasard directement dans les octets bruts (plafond relevé à 500 Mo) au lieu de construire tout le jeu de données en mémoire.
- *dlib/dnn/transformer_config.h* : nouvelle configuration prête à l'emploi `fused_transformer_config` (vocabulaire, couches, têtes, dimension, avec vérifications à la compilation) qui fournit d'un coup les réseaux d'entraînement et d'inférence ; l'exemple d'entraînement de base l'utilise à la place de la longue définition à la main.
- *Compresseur prédictif (exemple dlib)* : il affiche le taux de précision de prédiction, le gain en pourcentage et le nombre de paramètres du modèle, et utilise désormais le transformeur « fused » (contexte de 16 octets, dimension 32) au lieu du GQA (attention à requêtes groupées).

➜ Cap : l'auteur transforme l'exemple de compression en outil complet, avec un modèle de langage comme prédicteur, un format de fichier plus souple et des briques de configuration réutilisables pour tous les transformeurs.

<sub>Commits : [661b606](https://github.com/Cydral/Dlib-Transformer-extensions/commit/661b606fcbb14a3472280c4d212523914ede9172) [d2ed6cc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d2ed6cc2472ffa2cbd2948b9f3716a90f3c33485) [8bafc6e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/8bafc6e2862317cc9d885c6156f4f85f722b8c9f) [29210f6](https://github.com/Cydral/Dlib-Transformer-extensions/commit/29210f6bd3366e5f96ba03d1b795e2c3377b2e16) [0176828](https://github.com/Cydral/Dlib-Transformer-extensions/commit/017682858ceb6881145e8ead03f67e4b44a1c3dc) [a1302e3](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a1302e3437b2ae168f02047d8c4d562aff168e31) [784aceb](https://github.com/Cydral/Dlib-Transformer-extensions/commit/784aceb6211eaa7685fc8718263d448f8dca67aa)</sub>

### 10 avril 2026

**Pas de nouveauté fonctionnelle** (révision de la documentation README : structure, vision du projet, références académiques, description du dépôt en trois zones au lieu de quatre)

<sub>Commits : [38ac55a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/38ac55a3bd3ce0792e01bb1e32c93408c14e65d5) [6422005](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6422005138691116e4369a647805be239b6768d7) [96df562](https://github.com/Cydral/Dlib-Transformer-extensions/commit/96df562f44539caaa321dbde5039941a37ae254c)</sub>

### 9 avril 2026

**Compresseur de fichiers par prédiction d'octets (exemple complet) et chatbot passé à une architecture GQA + MoE**
- *slm_predictive_compressor_ex* : on peut désormais compresser n'importe quel fichier avec un petit Transformer qui devine l'octet suivant (1 bit si juste, 9 bits sinon), puis le décompresser avec un fichier autonome contenant le modèle, une vérification d'intégrité CRC32 (somme de contrôle) et des barres de progression.
- *slm_predictive_compressor_ex* : l'option `--no-train` réutilise un modèle déjà entraîné sans réentraîner, l'entraînement peut être interrompu par CTRL+C pour passer directement à la compression, et il est plafonné aux 150 premiers Mo d'un gros fichier.
- *slm_chatbot_ex* : le chatbot de questions-réponses sur les trous noirs utilise maintenant la configuration prête à l'emploi de la bibliothèque (Transformer à attention groupée GQA et experts MoE, « mixture of experts »), ignore le remplissage (padding) lors de l'entraînement et de la génération, et s'interrompt proprement via le gestionnaire de signaux de dlib.
- *slm_transformer_configs_ex* : la limite par défaut d'époques d'entraînement passe de 300 à 500 et l'affichage de progression se réécrit sur une seule ligne.

➜ Cap : le projet sort du simple chatbot pour montrer des usages détournés des petits modèles de langage (compression), tout en déplaçant les architectures modernes (GQA, MoE) vers des briques réutilisables de la bibliothèque.

<sub>Commits : [e01e986](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e01e986e50eb663fc6522c6675c7b7e88a30d4bd) [b62522e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b62522e3532e0c8b31f422e4a1632911b0d1c0c1) [6bd4b3c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6bd4b3cdf1d1248394187d78255eb04c26c99720) [dd3c12c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/dd3c12cb368a23e6340a82a0cf8808b44a0b2b09) [7dc482b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7dc482b6797350f12db0d7d7c9d5240aa6caf1c7) [313c329](https://github.com/Cydral/Dlib-Transformer-extensions/commit/313c32963dafaa56b2699dc3a08d5cae65e91ed4) [9ca5efe](https://github.com/Cydral/Dlib-Transformer-extensions/commit/9ca5efed80fa5053bc489ae444f9f9f038e7117a) [fc418d1](https://github.com/Cydral/Dlib-Transformer-extensions/commit/fc418d1e27a09b958437e7088e66baaa5d87be8c) [7cb9601](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7cb960117d2c006648ebff06815a49f2f8e53141)</sub>

### 8 avril 2026

**Deux nouveaux exemples : un chatbot spécialisé en astrophysique et un compresseur de fichiers par prédiction d'octets**
- *slm_chatbot_ex (dlib)* : on peut affiner (fine-tuning) un modèle de langage à experts multiples (Mixture-of-Experts) sur des paires question/réponse sur les trous noirs, puis dialoguer avec lui en mode interactif, avec réglages d'échantillonnage (température, top-k, top-p, pénalité de répétition) ou mode déterministe.
- *slm_predictive_compressor_ex (dlib)* : on peut compresser et décompresser n'importe quel fichier avec un petit transformeur entraîné sur le fichier lui-même, qui prédit l'octet suivant ; un seul bit signale une bonne prédiction, et le modèle est embarqué dans le fichier compressé. Ctrl+C interrompt l'entraînement proprement et passe directement à la compression.
- *Visualisation du réseau (dlib)* : l'export graphique de l'architecture sait maintenant décrire les couches « répétition de têtes d'attention », « hrm » (modèle de raisonnement hiérarchique) et « moe » (mélange d'experts), avec leurs paramètres.
- *Réseaux transformeurs (dlib)* : les fonctions pour initialiser un réseau avant de compter ses paramètres sont déplacées dans les visiteurs et documentées, et une méthode `active_parameters()` permet de connaître les paramètres réellement actifs.

➜ Cap : l'auteur montre que ses petits modèles de langage servent à autre chose que générer du texte (compression, assistant de domaine) tout en outillant mieux l'inspection des architectures avancées (MoE, HRM).

<sub>Commits : [4b3d579](https://github.com/Cydral/Dlib-Transformer-extensions/commit/4b3d5798da79609b5c42e5cfdcb74c0693660e9c)</sub>

### 7 avril 2026

**Exemple ARC-AGI migré vers un transformeur à raisonnement hiérarchique (HRM) et exemple mixture-d'experts retiré**
- *slm_hrm_arc_agi_ex* : on peut désormais résoudre les tâches ARC-AGI (puzzles de raisonnement visuel) avec une architecture « HRM » (modèle à deux niveaux de calcul récurrents, 4 et 4 cycles, 6 têtes, dimension 228) à la place du transformeur GQA classique, avec un mode entraînement et un mode inférence distincts et l'affichage de l'architecture du réseau.
- *slm_hrm_arc_agi_ex* : les réglages d'entraînement par défaut sont retravaillés (taux d'apprentissage 2e-4 au lieu de 1e-5, beta2 à 0,997), ce qui rend l'apprentissage de ce modèle beaucoup plus rapide dès le départ.
- *slm_enwiki_train_ex* : le fichier de modèle par défaut est renommé (dlib_lm_enwiki_model.dat), aligné sur le nommage des modèles fournis (ce n'est qu'un renommage, pas une capacité nouvelle).

➜ Cap : l'auteur concentre ses efforts sur les architectures à raisonnement récurrent (HRM) pour l'ARC-AGI, et abandonne l'exemple mixture-d'experts, dont il ne reste que les modèles pré-entraînés dans le dépôt.

<sub>Commits : [d727dba](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d727dba5d1ff054842b893b383c66155732346c4)</sub>

### 6 avril 2026

**Attention groupée (GQA) accélérée sur GPU/CPU, mixture d'experts et modèle récurrent hiérarchique sélectionnables via un nouvel exemple, et comptage des paramètres actifs**

- *dlib (couches CUDA/CPU)* : deux nouvelles opérations de tenseur répliquent chaque canal (les « têtes » d'attention) plusieurs fois, et cumulent les gradients en sens inverse, avec un noyau GPU dédié ; la couche `repeat_heads` de la GQA (partage des têtes clé/valeur entre plusieurs têtes de requête) s'appuie désormais dessus au lieu de boucles manuelles sur CPU.
- *dlib (transformer)* : on peut compter les paramètres d'un réseau avant tout entraînement (`count_network_parameters`, qui l'initialise avec une entrée factice) et obtenir le total et le nombre de paramètres « actifs » (pour une mixture d'experts, seuls les k experts sollicités comptent).
- *Exemple slm_transformer_configs_ex* : un seul programme entraîne puis génère du texte avec deux architectures prêtes à l'emploi, choisies par `--arch` : GQA + mixture d'experts (`moe`) ou modèle récurrent hiérarchique à deux niveaux (`hrm`), avec tokenisation BPE, AdamW, reprise sur checkpoint, texte externe via `--external-data` et validation du texte généré contre une référence.
- *Exemples slm (CMake et GQA)* : tous les exemples de modèles de langage sont réactivés dans la compilation, et l'exemple GQA distingue maintenant les variantes entraînement et inférence du réseau ; un corpus d'exemple sur les énergies renouvelables (`enwiki.txt`) remplace le texte de cosmologie.

➜ Cap : l'auteur transforme sa bibliothèque en boîte à outils de transformers « clés en main » (attention groupée, experts, récurrence hiérarchique), en poussant les calculs vers le GPU et en rendant ces modèles comparables par leur coût réel en paramètres.

<sub>Commits : [53c7358](https://github.com/Cydral/Dlib-Transformer-extensions/commit/53c7358593df12f2de949cf30da6c904a720f718) [e623a8a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e623a8ad32f51490882292218d8ed8e77404150a) [2dd7950](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2dd79502ae9df15663d9d08fc223287d3b4edda0) [0255066](https://github.com/Cydral/Dlib-Transformer-extensions/commit/02550668d4d65661dc485a65a8a79056ca6e6386)</sub>

### 5 avril 2026

**Les couches « mélange d'experts » (MoE) de dlib réduisent progressivement leur pénalité d'équilibrage de charge pendant l'entraînement**
- *dlib (dnn/transformer.h, couche moe_)* : la pondération de la perte d'équilibrage (qui force le routeur à répartir les données entre experts) décroît désormais à chaque mise à jour, par un facteur multiplicatif (0,9999 par défaut), jusqu'à un plancher (0,01 par défaut) ; ces deux réglages sont sauvegardés avec le modèle, affichés dans la description du réseau, et la pondération courante est consultable via `get_load_balance_weight()`.
- *dlib (couche moe_)* : le format de sérialisation (sauvegarde sur disque) change, avec une étiquette renommée de « moe » en « moe_ » et deux nouveaux champs ; les anciens modèles MoE enregistrés ne se rechargeront donc probablement plus tels quels.

➜ Cap : l'auteur affine l'entraînement des modèles à experts spécialisés, en laissant d'abord le routeur répartir la charge de force, puis en le libérant pour que les experts se spécialisent.

<sub>Commits : [7e96449](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7e96449095b8793bd1b39f7fcd7c7d938ee50e6f) [7c0de8a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7c0de8a6a3529666d3c3224289e4bfd7abd3e9be)</sub>

### 4 avril 2026

**Couche Mixture-of-Experts plus robuste et exemple unifié MoE/HRM avec ajustement automatique du taux d'apprentissage**
- *dlib/dnn/transformer.h (couche moe)* : on peut désormais plafonner la charge de chaque expert (facteur de capacité : un expert saturé laisse sa place au suivant), ce qui évite qu'un seul expert absorbe tout le trafic.
- *dlib/dnn/transformer.h (couche moe)* : le routeur (la « porte » qui choisit les experts) reçoit une pénalité supplémentaire sur l'amplitude de ses scores (z-loss), des scores bornés et des gradients écrêtés, pour un entraînement plus stable ; le bruit et l'équilibrage de charge sont aussi renforcés par défaut.
- *slm_transformer_configs_ex* : l'exemple entraîne et génère avec deux architectures au choix (--arch moe ou hrm, modèle hiérarchique à deux niveaux), avec réduction automatique du taux d'apprentissage quand la perte stagne, à la place du planning à échauffement et décroissance en cosinus.
- *slm_transformer_configs_ex* : en génération, l'exemple affiche le nombre de paramètres et, pour le MoE, un rapport d'utilisation des experts (équilibre, sous-utilisation, risque d'effondrement), ignoré pour les autres architectures.

➜ Cap : l'auteur consolide la fiabilité du MoE (équilibrage, stabilité) et simplifie l'entraînement autour d'un seul exemple de configurations, au détriment des autres exemples SLM, désactivés dans la compilation.

<sub>Commits : [2ff8e64](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2ff8e6459a60420bb2f30caf9490596c2f978685) [cee5aff](https://github.com/Cydral/Dlib-Transformer-extensions/commit/cee5aff734ea1b0f70a44c0323074799ec63b21c)</sub>

### 2 avril 2026

**Couche Mixture of Experts (MoE) avec réseau de routage intégré et appris de bout en bout**

- *dlib/dnn (couche moe)* : le « gate » (petit réseau qui choisit quels experts activer) est désormais un réseau passé en paramètre de la couche, que l'on peut configurer librement ; il est entraîné, sauvegardé et compté dans les paramètres avec le reste.
- *dlib/dnn (couche moe)* : le routeur reçoit maintenant un signal d'apprentissage venant de la qualité des sorties des experts (en plus de l'équilibrage de charge), au lieu de n'être corrigé que pour répartir la charge entre experts.
- *transformer_config* : le bloc transformer MoE se déclare plus simplement, avec une connexion résiduelle (addition de l'entrée à la sortie) et une normalisation autour de la couche MoE, sans les anciennes balises et le paramètre de dropout du routeur.
- *slm_transformer_configs_ex* : l'exemple utilise un planificateur de taux d'apprentissage prêt à l'emploi (échauffement de 5 %), et la configuration « hrm » reçoit plus de couches dans son second étage (`num_layers` au lieu de `num_layers / 2`).

➜ Cap : l'auteur transforme le MoE en brique générique et réellement entraînable de bout en bout, pour des transformers à experts plus simples à composer.

<sub>Commits : [5a8b125](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5a8b125b706214b26d21e5079ac541f33da788cb)</sub>

---

## Mars 2026

**Cap du mois**

- **Le raisonnement récurrent (HRM) devient le pari principal.** L'auteur fiabilise la rétropropagation à travers les deux sous-réseaux du HRM (deux modules qui se répondent en boucles), lui donne son propre optimiseur, puis le fait tourner sur ARC-AGI (puzzles de grilles colorées). Le dernier exemple ARC-AGI revient d'ailleurs au HRM après un détour par un modèle plus léger (GQA).

- **Les mélanges d'experts (MoE) sont rendus pratiques et plus gros.** Les experts (sous-réseaux dont seuls quelques-uns s'activent par mot) traitent désormais leurs échantillons par lots, mémorisent leurs entrées au lieu de les recalculer, et l'équilibrage de charge est simplifié et normalisé. Le but visible est de monter en taille de lots et en nombre d'experts.

- **Les architectures deviennent des briques réutilisables, comparables sur un même banc.** Des configurations prêtes à l'emploi (transformeur classique, GQA, HRM, MoE) s'incluent via `dlib/dnn.h`, et un seul exemple permet de choisir `--arch moe|hrm` en ligne de commande. On peut ainsi tester des architectures sans réécrire le pipeline.

- **L'entraînement est mieux piloté et plus reproductible.** Un planificateur de taux d'apprentissage (montée, palier, décroissance) avec reprise après interruption, des réglages AdamW partagés via un contexte commun, la sérialisation de l'état des solveurs et la gestion propre du remplissage de bout en bout. Les valeurs par défaut sont encore en réglage, ce qui montre une phase d'ajustement plutôt que stabilisée.

- **Un point de vigilance : l'état des exemples reste mouvant.** Certains exemples MoE ont été livrés avec une configuration à moitié commentée, puis le mode de débogage a été retiré au profit du MoE complet. Le chemin est exploratoire, avec des allers-retours entre architectures.

### 28 mars 2026

**Entraînement plus fiable des réseaux à raisonnement hiérarchique (HRM) et des mélanges d'experts, avec un exemple ARC-AGI passé sur HRM**
- *transformer.h (couche HRM)* : le gradient traverse désormais correctement les deux sous-réseaux (haut niveau puis bas niveau) via le « gradient final de données », et les réglages de l'optimiseur AdamW (décroissance des poids, bêtas) sont mémorisés au lieu d'être codés en dur, ce qui permet d'entraîner un HRM de façon cohérente.
- *transformer.h (mélange d'experts, MoE)* : chaque expert garde en mémoire son entrée du passage avant et la réutilise à la rétropropagation, au lieu de la recalculer ; la normalisation RMS est aussi déplacée dans le bloc, après la dérivation de l'entrée du routeur.
- *slm_hrm_arc_agi_ex* : l'exemple de résolution de puzzles ARC-AGI utilise maintenant une configuration HRM (`hrm_transformer_config`, 4 cycles × 4 pas, dimension 228) au lieu d'un transformeur GQA classique, et affiche l'architecture du modèle.
- *slm_transformer_configs_ex* : la configuration de débogage à un seul expert est retirée au profit du MoE complet, la longueur de séquence passe de 50 à 100, et les valeurs par défaut d'entraînement sont révisées (taux d'apprentissage 2e-4, bêta2 0,997, patience 8000).

➜ Cap : l'auteur stabilise et fait fonctionner les modèles à raisonnement récurrent (HRM) sur une vraie tâche de raisonnement abstrait (ARC-AGI), tout en harmonisant les réglages d'entraînement entre les exemples.

<sub>Commits : [3043889](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3043889604bada6d08db26f742951837e728aa64) [3d94c87](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3d94c87519889b859855a169132d693a85d03fef) [dca3001](https://github.com/Cydral/Dlib-Transformer-extensions/commit/dca30012f707a5d5093f82352b9d6c6c99b86333) [917eb4a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/917eb4a2056b5c76d65589a5757626fdc1131c15)</sub>

### 25 mars 2026

**Les couches « mixture d'experts » traitent désormais leurs échantillons par lots et exposent un taux d'apprentissage réglable**
- *dlib / transformer.h (couche moe)* : chaque expert reçoit maintenant en une seule fois tous les échantillons qui lui sont assignés (au lieu d'un échantillon à la fois), en passe avant comme en rétropropagation, ce qui rend l'entraînement de modèles à experts multiples plus efficace.
- *dlib / transformer.h (couche moe)* : on peut fixer et lire le taux d'apprentissage de la couche (`set_learning_rate` / `get_learning_rate`), répercuté sur tous les experts internes.
- *dlib / transformer.h (moe_ffn)* : la normalisation RMS (une mise à l'échelle des valeurs) est déplacée en amont de la porte de routage : elle s'applique désormais à l'entrée de la porte, plus à la sortie.
- *dlib / transformer.h (équilibrage de charge)* : la perte auxiliaire qui répartit la charge entre experts est maintenant normalisée par la taille du lot, donc moins sensible à ce paramètre.

➜ Cap : l'auteur rend les modèles à mélange d'experts plus rapides et plus faciles à entraîner en pratique, en vue de passer à des tailles de lots et d'experts plus importantes.

<sub>Commits : [23d6fa8](https://github.com/Cydral/Dlib-Transformer-extensions/commit/23d6fa8494a352dae068b027b2065b793e814965)</sub>

### 16 mars 2026

**Un seul exemple d'entraînement et de génération de texte, où l'on choisit l'architecture du transformeur (MoE ou HRM) en ligne de commande**
- *slm_transformer_configs_ex* : l'option `--arch moe|hrm` permet d'entraîner puis de générer du texte avec un transformeur à « mélange d'experts » (MoE : plusieurs sous-réseaux dont seuls quelques-uns sont activés par mot) ou avec un modèle récurrent hiérarchique (HRM : deux niveaux de récurrence), sans changer de programme.
- *slm_transformer_configs_ex* : le fichier de modèle est nommé automatiquement selon l'architecture (`dlib_lm_<arch>_model.dat`), ce qui évite de recharger par erreur le checkpoint d'une autre architecture ; l'option `--model-file` permet de le surcharger.
- *slm_transformer_configs_ex* : les réglages d'entraînement par défaut changent (patience 5000 au lieu de 8000, 100 époques au lieu de 500, montée en charge du taux d'apprentissage sur 10 % des pas au lieu de 1 %).

➜ Cap : l'auteur remplace les exemples dédiés à une architecture par un banc d'essai commun où l'on compare des configurations de transformeurs prêtes à l'emploi sur le même pipeline.

<sub>Commits : [e8ada12](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e8ada12b282fae1510af2760487d3f8080604ede) [ae915ab](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ae915ab34b971dc8929e31a5433fa1ed4652e5a5)</sub>

### 11 mars 2026

**Génération de texte plus lisible avec vérification sur segments courts, et entraînement du modèle de langage affiné**

- *slm_mixture_of_experts_ex (exemple dlib)* : la génération coupe désormais le segment choisi en deux moitiés (entrée et référence), même pour un texte plus court que la fenêtre, puis affiche à l'écran le prompt, le texte généré et le texte de référence, à comparer, au lieu d'écrire un fichier de sortie.
- *slm_mixture_of_experts_ex (exemple dlib)* : l'exemple bascule sur un transformeur à attention groupée (GQA, plusieurs têtes de requêtes partageant des clés/valeurs) avec affichage de sa description, une fenêtre de 50 tokens, et une augmentation du corpus par copies bruitées (3 %) réactivée.
- *slm_mixture_of_experts_ex (exemple dlib)* : l'entraînement est réglé autrement (taux d'apprentissage 1e-4, lots de 64, warmup sur 1 % des pas, taux d'apprentissage plafonné par celui du trainer), et la patience restante s'affiche dans les logs.
- *dlib/dnn/transformer.h* : la pénalité d'équilibrage de charge des experts (qui évite que le routeur favorise toujours les mêmes experts) ne dépend plus que de la fraction de tokens routés vers chaque expert, avec un gradient simplifié.

➜ Cap : l'auteur stabilise et rend vérifiable l'exemple de petit modèle à experts mixtes, en testant des variantes d'architecture et un équilibrage de charge plus simple.

<sub>Commits : [f6a023b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f6a023b99dbd82d0bd556ea81da4e890a6971990) [2aeac75](https://github.com/Cydral/Dlib-Transformer-extensions/commit/2aeac75240028093b9120d90c0adcba263befdcb)</sub>

### 10 mars 2026

**Planificateur de taux d'apprentissage, transformeur à mélange d'experts (MoE) et nouvelle préparation de données pour ARC-AGI**
- *dlib/dnn (lr_scheduler)* : on peut désormais piloter le taux d'apprentissage (la vitesse d'ajustement du modèle) avec une montée progressive, un palier optionnel puis une décroissance cosinus, linéaire ou exponentielle, avec sauvegarde et reprise de l'état après interruption.
- *dlib/dnn (gqa_moe_transformer_config, moe_)* : on peut assembler un transformeur à attention groupée dont la partie feed-forward est un mélange d'experts (seuls quelques sous-réseaux spécialisés sont activés par jeton). Les experts sont mis à jour par leurs propres optimiseurs AdamW internes, avec des compteurs de paramètres actifs et totaux.
- *slm_mixture_of_experts_ex* : nouvel exemple complet (tokenisation, entraînement avec planificateur, génération de texte) qui affiche l'équilibre d'usage des experts ; il est ajouté à la compilation, mais le diff montre une version de travail où la config MoE est en partie commentée et remplacée par un modèle HRM, donc état instable.
- *arc_agi / slm_hrm_arc_agi_ex* : deux nouveaux modes de construction des exemples d'entraînement (paire entrée→sortie seule, ou fenêtre glissante sur toute la tâche), des fonctions de débogage d'affichage des séquences, et une analyse de la taille de contexte du jeu de données avec avertissement si la fenêtre est trop courte (fenêtre portée à 600, modèle plus grand).

➜ Cap : l'auteur vise des modèles plus grands et plus efficaces en calcul (experts épars) avec un entraînement mieux piloté, tout en affinant la représentation des tâches de raisonnement ARC-AGI.

<sub>Commits : [5eb44eb](https://github.com/Cydral/Dlib-Transformer-extensions/commit/5eb44eb31d383b7f7e801d82bf20a47761d4fee3) [3bf82e3](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3bf82e3830995815720b56fc0ae13f5041c2a324) [857b3fa](https://github.com/Cydral/Dlib-Transformer-extensions/commit/857b3fa255ead45ee4a406678c4e405893df1c0d)</sub>

### 6 mars 2026

**Configurations de transformers réutilisables, entraînement sur Wikipédia et ARC-AGI migré vers un GQA**
- *dlib/dnn (transformer_config.h)* : trois configurations prêtes à l'emploi (transformer classique, GQA — attention où plusieurs têtes partagent les mêmes clés/valeurs pour économiser la mémoire —, et HRM, deux modules récurrents « haut/bas niveau » pour le raisonnement) s'incluent désormais via `dlib/dnn.h` au lieu d'être recopiées dans chaque exemple.
- *dlib/dnn (transformer.h)* : l'optimiseur AdamW (régularisation par weight decay, bêta) se règle globalement via `network_context::set_optimizer_params`, et l'état des solveurs de la couche HRM est désormais sérialisé, donc conservé à la sauvegarde/reprise.
- *Exemples d'entraînement* : un nouvel exemple `slm_enwiki_train_ex` entraîne un modèle de langage (tokenisation BPE, experts MoE, génération et vérification octet par octet) sur Wikipédia ; les exemples sauvegardent désormais via `trainer.get_net()` avant `clean()`, pour enregistrer les poids à jour.
- *arc_agi.h / slm_hrm_arc_agi_ex* : les séquences de jetons ARC-AGI passent en `int` pour s'aligner sur les réseaux, la recherche JSON est bornée à chaque objet (fin des faux positifs entre paires voisines), et l'exemple ARC-AGI utilise maintenant un transformer GQA (fenêtre de 256 jetons, taux d'apprentissage 1e-5) à la place du HRM.

➜ Cap : l'auteur factorise ses architectures en briques de configuration partagées et fiabilise l'entraînement (optimiseur, reprise, sauvegarde), tout en testant le raisonnement ARC-AGI avec un modèle plus léger (GQA) plutôt que le HRM.

<sub>Commits : [db2a437](https://github.com/Cydral/Dlib-Transformer-extensions/commit/db2a437c3df57275c9acf1891a53e998ac5a6e0f) [f124c31](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f124c314dc04aad8ad81189eb2ce1c73f7d479e9)</sub>

### 4 mars 2026

**Entraînement d'un modèle de raisonnement hiérarchique (HRM) sur les puzzles ARC-AGI, avec mise à jour interne de ses sous-réseaux**
- *dlib (couche `hrm`)* : les deux sous-réseaux du modèle (un « haut niveau » et un « bas niveau » qui se répondent en boucles) s'entraînent désormais eux-mêmes avec leur propre optimiseur AdamW (variante d'Adam avec décroissance des poids), réglable via `configure_solvers`, avec taux d'apprentissage suivi, sauvegardé et ajusté au nombre de cycles.
- *dlib (couche `hrm`)* : l'état initial des couches cachées utilise un compteur de graines au lieu de l'heure, donc l'initialisation ne dépend plus de la seconde de lancement ; le décompte des paramètres inclut maintenant les deux sous-réseaux.
- *Exemple `slm_hrm_arc_agi_ex`* : nouveau programme complet pour entraîner (`--train`) puis évaluer (`--eval`) un transformer HRM sur ARC-AGI (puzzles de grilles colorées à deviner à partir d'exemples) : génération de la grille jeton par jeton, contrôle de cohérence des lignes, métriques de dimensions et de précision par pixel, évaluation d'une tâche précise avec `--task-id`.

➜ Cap : l'auteur passe des modèles de langage classiques à des architectures de raisonnement récurrentes, testées sur le benchmark ARC-AGI.

<sub>Commits : [cea4af7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/cea4af7bc0492d061be5682a3b1d19f4fab3520c)</sub>

### 3 mars 2026

**Masquage d'attention sensible au remplissage (padding) et exemple de transformeur à attention groupée (GQA) avec calcul adaptatif**
- *dlib (dnn/transformer.h)* : nouveau `network_context`, un contexte partagé et thread-safe que n'importe quelle couche lit pendant le calcul (mode entraînement ou inférence, taux d'apprentissage courant, longueur du remplissage de chaque séquence), même quand elle est profondément imbriquée dans un autre bloc.
- *dlib (couche `tril_`)* : le masque causal (qui empêche un mot de regarder les suivants) tient maintenant compte du remplissage en début de séquence : les positions de remplissage n'attendent rien et les vrais tokens ne les regardent plus. Un « préfixe » de positions visibles par tous est aussi configurable.
- *dlib (couche de calcul adaptatif)* : la couche de temps de calcul adaptatif (ACT, où chaque token décide de combien d'étapes il a besoin) lit le taux d'apprentissage depuis le contexte, et ne normalise/met à jour ses paramètres qu'en entraînement, pas en inférence.
- *exemples SLM* : nouvel exemple complet `slm_advanced_gqa_train_ex` (entraînement, génération, vérification octet par octet) avec attention groupée (moins de têtes K/V que de têtes Q) et un bloc ACT en guise de réseau feed-forward ; l'exemple canonique passe à AdamW, à la perte `loss_cross_entropy_per_logit` en ignorant le remplissage, et à la gestion de Ctrl+C de dlib.

➜ Cap : l'auteur rapproche son mini-modèle de langage des architectures modernes (GQA, calcul adaptatif, sans dropout) et rend le remplissage géré proprement de bout en bout, de l'entraînement à la génération.

<sub>Commits : [966291f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/966291f7d2a305d890cddeed568afa22ae64517a) [642a9c5](https://github.com/Cydral/Dlib-Transformer-extensions/commit/642a9c59e4c81b4081773e10c837a1712d117762) [6a96f1c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6a96f1c9aa729a54cde3871485020c1997a455d9) [e474e97](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e474e975cb6f5dfbbd38d95c3f55f691346dd3b0) [d5ab440](https://github.com/Cydral/Dlib-Transformer-extensions/commit/d5ab440e3494ba1dcef8ba994ccad368a08a5782) [ca1c763](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ca1c763f4dce98a7bcbe89f00d1c4e6070ba1188) [743bafa](https://github.com/Cydral/Dlib-Transformer-extensions/commit/743bafa01de51007ec6bc04c946158eff8bd1571)</sub>

---

## Février 2026

**Cap du mois**

- **Vers un transformer moderne de type Llama, de bout en bout sur GPU** : l'auteur assemble les briques actuelles (GQA, c'est-à-dire moins de têtes clés/valeurs que de têtes de requêtes pour économiser la mémoire ; RoPE, encodage de position ; SwiGLU ; RMSNorm) et fiabilise le calcul de la perte sur GPU (entropie croisée en plusieurs noyaux, lissage d'étiquettes à 0,1 par défaut).

- **Calcul adaptatif expérimenté dans le feed-forward** : d'abord un bloc qui répète 4 fois la même transformation (21 fév.), puis une version où chaque token choisit son nombre d'étapes, jusqu'à 4 (27 fév.). C'est la piste la plus exploratoire du journal.

- **Brique transformer rendue modulaire** : activation (GELU, etc.) et dropout (désactivation aléatoire d'unités) deviennent des paramètres, avec une variante canonique et une variante GQA qui cohabitent, chacune avec son exemple dédié ; un seul type de réseau sert à l'entraînement et à l'inférence.

- **Passage à de vrais corpus, à plus grande échelle** : un exemple sur Wikipédia anglais (tokenisation BPE, c'est-à-dire découpage en sous-mots, mise en cache disque), puis des séquences de 80 tokens au lieu de 30 et jusqu'à 500 époques.

- **Entraînement plus robuste, avec une hésitation sur l'optimiseur** : AdamW (décroissance des poids découplée), reprise sur point de contrôle et fenêtre de contexte glissante pour la génération. L'auteur est passé d'AdamW à Adam (21 fév.) puis est revenu à AdamW (27 fév.).

### 27 février 2026

**Transformer canonique configurable (activation, dropout) et variante GQA unifiée avec ACT, entraînement AdamW**

- *dlib/dnn/transformer.h* : les blocs et la pile de couches du transformer canonique acceptent désormais en paramètre l'activation (GELU, etc.) et la politique de dropout (désactivation d'unités au hasard pendant l'entraînement), au lieu de les imposer ; la variante GQA utilise une couche feed-forward fusionnée (`fused_ffn`) à activation choisie.
- *slm_advanced_train_ex* : la configuration du modèle expose l'activation et le dropout comme paramètres, le dropout est remplacé par une simple multiplication à l'inférence, et l'entraînement passe d'Adam à AdamW (décroissance des poids découplée) ; l'estimation du temps restant à la génération est calculée plus proprement.
- *slm_advanced_gqa_train_ex* : l'exemple devient un transformer à attention groupée (GQA, moins de têtes K/V que de têtes Q) avec une sous-couche feed-forward à temps de calcul adaptatif (chaque token choisit son nombre d'étapes, jusqu'à 4), sans dropout ; un seul type de réseau sert désormais à l'entraînement et à l'inférence.
- *slm_enwiki_train_ex* : l'entraînement sur Wikipédia anglais passe à des séquences de 80 tokens (contre 30), jusqu'à 500 époques par défaut et un taux d'apprentissage de 2e-4.

➜ Cap : l'auteur rend la brique transformer de dlib modulaire et y intègre des idées récentes (GQA, calcul adaptatif) pour entraîner de petits modèles de langage sur des corpus plus longs.

<sub>Commits : [efbe32c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/efbe32c416ab201515557aac188d488d6efbef02) [e60dedf](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e60dedf0b12a6fba56535ec65cf4029be46391b3)</sub>

### 21 février 2026

**Nouvel exemple d'entraînement d'un petit modèle de langage avec attention à requêtes groupées (GQA)**
- *slm_advanced_gqa_train_ex* : on peut désormais entraîner, faire générer du texte et vérifier octet par octet un transformeur moderne (attention GQA, où plusieurs têtes de requêtes partagent moins de têtes clés/valeurs pour économiser la mémoire ; encodage de position RoPE ; couches SwiGLU ; normalisation RMSNorm) sur un jeu de données interne, avec le nombre de têtes KV réglable dans la configuration.
- *slm_advanced_train_ex* : l'exemple avancé existant repasse sur l'architecture transformeur « canonique » (sans GQA) et sur l'optimiseur Adam au lieu d'AdamW. C'est surtout une simplification, et l'exemple GQA reprend l'ancienne variante.
- *transformer.h* : le bloc transformeur GQA intègre désormais une couche de calcul répété (`act_steps`, 4 pas) dans la partie feed-forward SwiGLU, ce qui permet d'appliquer plusieurs fois la même transformation au sein d'un bloc.

➜ Cap : l'auteur sépare le transformeur classique de la variante moderne GQA, avec un exemple dédié pour chacun, et expérimente des blocs à calcul répété.

<sub>Commits : [a4d3c00](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a4d3c004ca3e15744f536389b8c16509c478f026) [093e434](https://github.com/Cydral/Dlib-Transformer-extensions/commit/093e43487a43fbe9af20bc56937fc8396a8f3313)</sub>

### 2 février 2026

**Attention groupée (GQA) pour les transformers, nouvel exemple d'entraînement sur Wikipédia et perte d'entropie croisée GPU plus robuste**

- *dlib/dnn/transformer.h* : on peut désormais construire un transformer à attention groupée (GQA : moins de têtes pour les clés/valeurs que pour les requêtes, ce qui économise de la mémoire) via une nouvelle couche `repeat_heads` et un empilement récursif `transformer_stack`. Une variante « canonique » classique (feed-forward gelu) est aussi réactivée dans son propre espace de noms.
- *slm_enwiki_train_ex* : nouvel exemple complet pour entraîner un petit modèle de langage sur un gros fichier Wikipédia anglais, avec tokenisation BPE (découpage du texte en sous-mots) mise en cache sur disque, entraînement, génération et vérification octet par octet.
- *slm_advanced_train_ex* : l'exemple avancé est réécrit autour de la GQA et d'un jeu de données interne (textes d'astrophysique), avec optimiseur AdamW, reprise sur point de contrôle et fenêtre de contexte glissante pour la génération ; il apprend à ignorer le token de remplissage.
- *loss_cross_entropy_per_logit* : le calcul GPU de la perte est refait en plusieurs noyaux (maximum, softmax, somme, normalisation) qui ne comptent que les positions valides, et le lissage d'étiquettes (label smoothing, qui adoucit les cibles pour limiter la sur-confiance) vaut 0,1 par défaut.

➜ Cap : l'auteur fait de dlib une base crédible pour des modèles de langage modernes de type Llama (GQA, RoPE, SwiGLU, RMSNorm), entraînables sur GPU de bout en bout.

<sub>Commits : [c21026b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c21026be624a20bcfc06f56b8ecf5f0bf1e8c74b) [c38cddb](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c38cddb9c5236db10b0335fb7026dd0a0c9678af) [6f1691c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/6f1691c071ebe43799b4c0f24814c95f611e6712) [41347d3](https://github.com/Cydral/Dlib-Transformer-extensions/commit/41347d3d9033e7af7efc7100f893927e7e4377ce) [a15dd2c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a15dd2caad83ae3826dfbf8c5463e52793d98fbf) [dc12e9f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/dc12e9f16dd72111542d22f4c531e427648fa978) [cd01678](https://github.com/Cydral/Dlib-Transformer-extensions/commit/cd016780fe53222c850a4f5c601c827db6c39d5c)</sub>

---

## Janvier 2026

**Cap du mois**

- **Un transformer « façon LLM moderne » directement dans dlib.** L'auteur aligne ses blocs sur les standards actuels : feed-forward SwiGLU (réseau à portes avec activation « silu »), embeddings de position rotatifs RoPE (qui encodent la position en faisant tourner des paires de dimensions) avec extension YaRN pour les séquences plus longues, et empilements de blocs en une ligne, y compris variantes d'experts (MoE) et récurrence hiérarchique (HRM).

- **Entraîner un petit modèle de langage de bout en bout avec les briques natives.** Il sort les composants des exemples pour en faire une boîte à outils réutilisable : perte par token (chaque position prédit le jeton suivant), solveur AdamW (décroissance des poids découplée), constructeurs de jeux de données, fenêtre glissante à l'inférence, tokenizer BPE (découpage en morceaux de mots fréquents) et arrêt propre par Ctrl+C.

- **Fiabiliser l'entraînement sur GPU.** La perte par token est corrigée sur CUDA (elle parcourt désormais tous les tokens, pas seulement chaque exemple du batch), testée contre le CPU sur des séquences plus longues, et le lissage d'étiquettes devient désactivé par défaut : l'auteur privilégie un comportement prévisible et vérifié.

- **Un dépôt autonome, recompilable en local.** Il a importé dlib entière (sources, tests, exemples) avec deux exemples de petit modèle de langage (basique et avancé) et un lecteur ARC-AGI (énigmes de raisonnement abstrait), ce qui laisse entrevoir un intérêt pour le raisonnement, mais ce n'est qu'un indice à ce stade.

- **Un arrière-plan multimodal, moins prioritaire.** L'import apporte aussi vision, vidéo (wrappers ffmpeg) et formats WebP/JPEG XL, mais les trois entrées récentes se concentrent sur le langage.

### 29 janvier 2026

**Blocs transformer à activation SwiGLU et perte d'entropie croisée par logit corrigée sur GPU**
- *dlib/dnn/transformer.h* : le bloc transformer standard utilise désormais une couche feed-forward SwiGLU (réseau à portes, avec activation « silu » et dimension cachée de 8/3 × d_model, comme dans les LLM modernes) à la place de l'ancien feed-forward classique, et sans dropout dans cette partie.
- *dlib/dnn/loss.h* : la perte `loss_cross_entropy_per_logit` n'applique plus de lissage des étiquettes par défaut (0,1 → 0,0) ; il faut l'activer explicitement si on le veut.
- *dlib/cuda (CPU/GPU)* : le calcul de cette perte sur GPU parcourt maintenant tous les tokens (batch × longueur de séquence) et non plus seulement chaque exemple du batch, et le gradient est remis à zéro de façon centralisée ; le test compare CPU et GPU sur des séquences plus longues.

➜ Cap : l'auteur aligne son transformer sur l'architecture des LLM récents (SwiGLU, RMS norm) tout en fiabilisant l'entraînement GPU de la perte par token.

<sub>Commits : [0115cfc](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0115cfc8b3da8fdfef15ea346e9bdea71b347cda)</sub>

### 27 janvier 2026

**Embeddings rotatifs (RoPE), optimiseur AdamW, perte d'entropie croisée pour Transformers, blocs Transformer prêts à l'emploi, utilitaires de données de langage et arrêt propre par Ctrl+C**
- *dlib/dnn (couche `rope`)* : on peut ajouter des embeddings de position rotatifs (RoPE, qui encodent la position en faisant tourner des paires de dimensions) dans un réseau, avec CPU et CUDA, une base de fréquence réglable et une extension YaRN pour travailler sur des séquences plus longues que celles d'entraînement.
- *dlib/dnn (solveur `adamw`)* : on peut entraîner avec AdamW, variante d'Adam où la régularisation par décroissance des poids est découplée du pas de gradient, standard pour les grands modèles de langage.
- *dlib/dnn (`loss_cross_entropy_per_logit`)* : on peut entraîner un modèle de langage sur toutes les positions d'une séquence à la fois (chaque position prédit le jeton suivant), avec lissage des étiquettes et jeton ignoré, en CPU et CUDA.
- *dlib/dnn/transformer.h et dlib/data_io (`language_model_data.h`)* : on dispose de piles de blocs Transformer assemblables en une ligne (variante fusionnée, variantes d'experts MoE et récurrence hiérarchique HRM), d'un contexte d'inférence à fenêtre glissante, de constructeurs de jeux de données de prédiction du jeton suivant, de métriques de similarité de texte et d'une détection du type de fichier. Un `signal_handler` multiplateforme permet d'interrompre proprement un entraînement avec Ctrl+C.
➜ Cap : dlib se dote d'une boîte à outils native et réutilisable pour entraîner des petits modèles de langage de type GPT, au lieu de laisser ces briques dans les exemples.

<sub>Commits : [a83910b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a83910b88543dee2b79793acedfdea2c23b76ab3) [970612e](https://github.com/Cydral/Dlib-Transformer-extensions/commit/970612edd8668ddac55f784b37e0344afcd0e799) [dbea1ce](https://github.com/Cydral/Dlib-Transformer-extensions/commit/dbea1cedf6aedd2be011ed0d86ec4e1a98b12cd2) [088e3ad](https://github.com/Cydral/Dlib-Transformer-extensions/commit/088e3adff83bcc4d29b244cbc3b77f9bbd9b452d) [f37ec7f](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f37ec7f59d7823021056bee7e1eb73086999dee4) [91c3a3a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/91c3a3a64a882f1bb1c8837c79cdd771afaf2afe)</sub>

### 26 janvier 2026

**Import complet de la bibliothèque dlib (v. récente) et de ses exemples, dont de nouveaux exemples de petit modèle de langage (SLM), de vision et de vidéo**

- *dlib (exemples de modèles de langage)* : on peut désormais recompiler des exemples de petit modèle de langage à base de transformeur : `slm_basic_train_ex.cpp` (entraînement et génération minimaux) et `slm_advanced_train_ex.cpp` (pipeline complet d'entraînement et de génération), avec leurs définitions de réseau (`slm_defs.h`) et jeux de données (`slm_data.h`).
- *dlib (texte et données)* : un tokenizer BPE (découpage du texte en morceaux de mots fréquents, `bpe_tokenizer.h`) et un lecteur du jeu de données ARC-AGI (`arc_agi.h`, énigmes de raisonnement abstrait) sont disponibles pour préparer des entrées de modèles.
- *dlib (réseaux de neurones)* : exemples d'entraînement et d'usage de réseaux profonds pour la détection de voitures et de visages, la segmentation sémantique et d'instances, la reconnaissance de visages, YOLO, DCGAN (génération d'images) et l'apprentissage auto-supervisé.
- *dlib (vidéo et images)* : les wrappers ffmpeg (lecture, encodage, muxage, flux RTSP, capture d'écran, micro, haut-parleur) ont des exemples, et les formats d'image WebP et JPEG XL sont gérés en lecture et en écriture.

➜ Cap : le dépôt embarque maintenant dlib entière, sources, tests et exemples, pour tout recompiler en local, avec un accent marqué sur des modèles de langage de type transformeur construits directement avec dlib.

<sub>Commits : [ca95817](https://github.com/Cydral/Dlib-Transformer-extensions/commit/ca95817a0ccc5ef49c99e227ce57204850f3b84b) [fe7b8bf](https://github.com/Cydral/Dlib-Transformer-extensions/commit/fe7b8bf0684e0ba7cb657839ba1d301e8adf9e62)</sub>

---

## Décembre 2025

**Cap du mois**

- **Vers l'assistant spécialisé de bout en bout** : l'auteur ne se contente plus de générer du texte, il construit un chatbot Q&R sur un domaine précis, avec un pipeline complet : pré-entraînement sur ses propres données, affinage, puis dialogue interactif (`--prompt`).

- **Affinage léger d'un modèle existant** : plutôt que de réentraîner tout le réseau, il fige presque tout (taux d'apprentissage réduit à 0,1× sauf la tête de sortie, c'est-à-dire la dernière couche qui produit les mots) sur des paires question/réponse balisées. Cela rend la spécialisation accessible avec peu de données et de calcul.

- **Ouverture aux données de l'utilisateur** : l'option `--external-data` permet d'entraîner sur ses propres fichiers texte (un fichier ou un dossier parcouru récursivement), découpés en paragraphes. Le projet devient réutilisable sur n'importe quel corpus, pas seulement sur les jeux fournis.

- **Contrôle fin de la qualité des réponses** : température, top-k, top-p, min-p, pénalité de répétition et mode déterministe servent à limiter ou orienter le choix du prochain mot, pour éviter les boucles et les phrases incohérentes. L'auteur s'attaque à la fiabilité du dialogue, pas seulement à sa faisabilité.

- **Chargement de données plus souple** : `slm_data.h` accepte désormais plusieurs jeux de questions/réponses à la fois, ou des listes de textes fournies directement. C'est une tendance plus discrète, qui prépare le terrain pour mélanger les sources.

### 8 décembre 2025

**Un chatbot Q&R spécialisé (fine-tuning + chat interactif) et chargement de textes externes pour l'entraînement**
- *slm_chatbot_ex* : on peut affiner un modèle déjà pré-entraîné sur des paires question/réponse balisées (`<question>`, `<answer>`, `<text>`) en gelant presque tout le réseau (taux d'apprentissage réduit à 0,1× sauf la tête de sortie), puis dialoguer avec lui en mode `--prompt`.
- *slm_chatbot_ex* : la génération de réponses est contrôlable (température, top-k, top-p, min-p, pénalité de répétition, mode déterministe) : ce sont des réglages qui limitent ou orientent le choix du prochain mot pour éviter les boucles et les phrases incohérentes.
- *slm_mixture_of_experts_ex* : l'option `--external-data` permet d'entraîner sur ses propres fichiers texte (un fichier ou un dossier parcouru récursivement), découpés en paragraphes et ajoutés au corpus du tokenizer et de l'entraînement.
- *slm_data.h* : on peut charger des jeux de questions/réponses ou de segments à partir de plusieurs jeux de données à la fois, ou de listes de textes fournies directement.

➜ Cap : l'auteur passe du modèle qui génère du texte à un assistant conversationnel spécialisé sur un domaine, avec un pipeline complet (pré-entraînement sur ses propres données, affinage, dialogue).

<sub>Commits : [a0d66b2](https://github.com/Cydral/Dlib-Transformer-extensions/commit/a0d66b27a3e3b3d3095eb7338da22f420c157c13) [b12467a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/b12467ad2493668fdccf68fc6043d1c447eeb1e3) [de66b0c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/de66b0cd085917e58b1deb129c2093f6d98a2573)</sub>

---

## Novembre 2025

**Cap du mois**

- **Des exemples d'entraînement complets et autonomes** : l'auteur ne se contente plus de fournir la brique du réseau, il propose des programmes qui entraînent un petit modèle de langage de bout en bout (entraînement, puis génération de texte), avec des jeux de données déjà intégrés. On peut donc tout lancer sans rien télécharger.

- **Montée en sophistication par paliers** : trois étapes successives, du niveau caractère, au découpage en sous-mots appris (BPE, qui regroupe les suites de lettres fréquentes en unités), puis à la mixture d'experts (un réseau divisé en 4 spécialistes dont seuls quelques-uns travaillent à chaque entrée). Le but est visiblement de couvrir les architectures actuelles, pas seulement la version minimale.

- **Souci de robustesse et de vérification** : l'exemple avancé gère la reprise par point de contrôle (on reprend l'entraînement là où il s'était arrêté), l'arrêt propre au Ctrl+C et une vérification octet par octet que le texte reproduit bien l'original. L'auteur veut des exemples reproductibles et dignes de confiance, pas de simples démonstrations.

- **Observabilité de la mixture d'experts** : le rapport indique les paramètres réellement actifs, l'usage de chaque expert et la similarité entre texte généré et référence, avec un équilibrage de charge pour éviter que quelques experts fassent tout le travail. L'auteur cherche à mesurer ce que fait le modèle, pas seulement à le faire tourner.

### 28 novembre 2025

**Trois exemples complets de petits modèles de langage (caractères, BPE, mixture d'experts) avec jeux de données intégrés**
- *slm_basic_train_ex* : entraîner un mini Transformer au niveau caractère sur un extrait de Shakespeare, puis générer du texte à partir d'une amorce (`--train`, `--generate`).
- *slm_advanced_train_ex* : entraîner un Transformer avec tokenisation BPE (découpage du texte en sous-mots appris), configurable en une structure unique, avec reprise par point de contrôle, arrêt propre au Ctrl+C, puis générer et vérifier octet par octet que le texte reproduit l'original (`--verify`).
- *slm_mixture_of_experts_ex* : remplacer le réseau feed-forward du Transformer par une couche de mixture d'experts (4 experts, seuls quelques-uns activés par entrée, avec équilibrage de charge), avec rapport sur les paramètres actifs, l'usage de chaque expert et la similarité entre texte généré et texte de référence.
- *slm_data.h* : jeux de textes compressés intégrés dans un en-tête (Shakespeare, article sur les trous noirs, physique, questions-réponses, culture générale), accessibles en texte brut, en segments ou en paires.

➜ Cap : le dépôt passe de la brique de réseau à des exemples d'entraînement de bout en bout, autonomes et reproductibles, en montant en sophistication (caractères, BPE, experts).

<sub>Commits : [0cad145](https://github.com/Cydral/Dlib-Transformer-extensions/commit/0cad1455b2960881579cfe23079e26ffb287cea8) [83b0a2b](https://github.com/Cydral/Dlib-Transformer-extensions/commit/83b0a2b95e4f375d983e34ca948c7694118fa8c9) [c74c14c](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c74c14c85213261f827c9387eaa4f1f71e5abc2b) [68b65fa](https://github.com/Cydral/Dlib-Transformer-extensions/commit/68b65fa382787ca6a589e70c64fcd80aca09dc88) [3b3bc14](https://github.com/Cydral/Dlib-Transformer-extensions/commit/3b3bc14176cee325944d7ddf9a5549d866af2358) [7580ac3](https://github.com/Cydral/Dlib-Transformer-extensions/commit/7580ac3f17d0be30fb75a939b1b475c2e3356376) [c76ca21](https://github.com/Cydral/Dlib-Transformer-extensions/commit/c76ca21a77d77cbfca9f92e0fb62677d02564c7e) [cfe83c7](https://github.com/Cydral/Dlib-Transformer-extensions/commit/cfe83c728cb32df8fb1813c899a8dc16d476c373) [e6c8146](https://github.com/Cydral/Dlib-Transformer-extensions/commit/e6c8146457cfe02161647b196ef5873b42fbcc0b) [fee70f9](https://github.com/Cydral/Dlib-Transformer-extensions/commit/fee70f9a3ea57f59dc78341e67de3170bc3561ea) [780572a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/780572a1a9b3c4e564e1ca86613c4cc4024d3ba4) [4506651](https://github.com/Cydral/Dlib-Transformer-extensions/commit/450665151cb7a5c9ca4244f25c2d492d767a8905) [bf1f378](https://github.com/Cydral/Dlib-Transformer-extensions/commit/bf1f378d14995a2b37056088db290e17c69c800b) [f24138a](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f24138ad36fd084c2fc54a2eee25b901a7378e73) [f99636d](https://github.com/Cydral/Dlib-Transformer-extensions/commit/f99636df5b9e883299ba36f42d49e1f6c0bfcb3d)</sub>
