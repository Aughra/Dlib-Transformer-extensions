# Feuille de route des sujets ouverts — au 2026-12-07

Demande de l'humain, le 2026-12-06 : « le reste fait toi une road map ». Ce fichier rassemble **tout ce qui est
ouvert**, dans le fork comme à côté (carnets, site, Cloudflare, sauvegardes), pour que rien ne vive seulement dans
la mémoire d'une session. Il se relit et se corrige ; ce qui est fini en sort et va au journal.

L'état de chaque ligne a été **constaté**, pas supposé ; la partie 1 a été revue le 2026-12-07, après la 8.9.0.

---

## 1. Ce que je peux faire seul, sans rien demander

| # | Sujet | Où on en est | Prochain pas |
|---|---|---|---|
| 1.1 | **Chantier X9, la suite : attention tête par tête ou demi-précision** | étapes 0 à 11 **finies** (8.6.1 à 8.10.0) : vocabulaire et MLP sur le GPU, norme des gradients par blocs, gradients de poids en vol, `s` gardé au lieu d'être recalculé (+5,5 %), et les **seize leçons d'un lot chevauchées** (+39,1 %, le plus gros gain d'une étape) — **548,25 → 1 545 tokens/s, ×2,82** vérifié de bout en bout, justesse identique chiffre pour chiffre. Étapes 6 (AdamW) et 9 (partage d'un produit) annulées | deux pistes, aucune commencée : (a) l'**attention tête par tête** (17,5 % du pas, quelques centaines de GF/s contre 2 324 pour le GPU groupé, demande 1.3 et un softmax causal en Metal) ; (b) la **demi-précision**. Les deux menaceraient pour la première fois l'égalité au bit (l'`exp` du GPU ne rend pas le dernier bit de `std::exp`) et touchent un fichier partagé avec le moteur. **Validation encore à faire** : un entraînement complet sous pipeline, comparé à l'élève 4 |
| 1.2 | X9, étape 10 (ex-étape 5) : noyaux élémentaires, **redevenue prioritaire** — l'étape 9 a montré que le GPU va à 2 324 GF/s sur deux produits groupés contre 1 662 sur un produit isolé : chaque opération élémentaire restée au processeur coupe une chaîne en deux envois (l'étape 6, AdamW, est **annulée** : 0,5 % du temps, déjà à la bande passante de la machine) | planifiée, et **moins urgente qu'annoncé** : l'étape 4 a montré que les noyaux élémentaires n'étaient pas un préalable (les produits se suivent par groupes, quatre attentes par couche suffisent) | l'étape 5 est le vrai travail : les passes arrière n'existent nulle part en Metal ; on lit le code de l'archive de dlib, on ne le copie pas. Laisser les projections d'attention au processeur (le GPU y perd 15 à 20 %) |
| 1.3 | Les pas (`rowBytes`) non alignés sur 16 octets | non couverts par `test_metal` ; sans objet pour les étapes 3 et 4, dont tous les pas sont alignés | à éprouver **à la main**, hors test, avant l'étape qui en a besoin (les sous-vues par tête d'attention) : un refus de MPS est une assertion fatale |
| 1.7 | Le relevé `ATELIER_PROFIL` ne voit plus les produits portés sur le GPU | constaté en écrivant 3c ; devenu plus gênant depuis l'étape 4 (le MLP a disparu du relevé) | sans conséquence tant qu'on mesure en tokens/s et avec `ATELIER_GPU=0` ; à reprendre si le choix d'un produit à porter devient fin |
| 1.8 | ~~L'étape « relay settings » du test complet ne distingue pas « refusé » de « personne au bout »~~ **fait le 2026-12-07** | `relay_guard` lit maintenant le journal du service **avant toute attente** et dit « the network port N was refused to the service, taken by another program ? » ; si le port a bien été ouvert mais ne répond pas, il le dit autrement. Lire le journal d'abord, et non attendre, importe : un autre serveur qui tient le port répondrait au `curl` et masquerait la cause. Vérifié en provoquant le cas (port occupé par `nc`, le service écrit sa ligne, le motif la trouve) et par le test complet, 0 échec | — |
| 1.9 | **La perplexité des modèles Gemma 4 est aberrante dans le conseil de la semaine** | constaté le 2026-12-07 sur la mesure du lundi : gemma-4-26B-A4B 3 022, gemma-4-12b 386, Gemma-4-GemClone-31B 14 393, quand tous les autres modèles sont entre 8,7 et 28,6. **Ce n'est pas un défaut de Gulliver** : llama.cpp donne 2 881 sur le même modèle, du même ordre. Le conseil « pour tout faire » affiche donc une perplexité de 3 022 à côté de modèles à 9, ce qui est illisible et fait douter du conseil | chercher si le calcul applique à Gemma un début de séquence ou un gabarit qui ne lui va pas (les deux moteurs feraient la même faute), ou si Gemma 4 prévoit vraiment mal ce texte français ; en attendant, ne pas comparer sa perplexité à celle des autres familles |
| 1.4 | Mesurer l'élève 4 dans le moteur | l'élève est retenu et relu sans faute | **après 21 h**, machine calme, mesures alternées — mais il doit d'abord être installé (3.2) |
| 1.5 | Le retour à « **Pseudalis** » | décidé par l'humain, plan écrit et relu trois fois (`logs/plan-retour-pseudalis.md`), **non commencé** | les étapes 1 à 4 et 6 à 7 ne touchent que le dépôt ; l'étape 5 (dossier de données) attend 2.3 |
| 1.6 | `gulliver/web/js/service_reseau.js` montre l'adresse réelle du M2 en exemple | signalé, **non corrigé** : l'humain a exclu le programme du retrait | lui demander si cette fiche-là compte comme « doc » |

## 2. Ce qui attend une décision de l'humain

| # | Question | Pourquoi elle bloque |
|---|---|---|
| 2.1 | **Que protéger par Cloudflare Access** : tout `carnet.tortuetech.com`, ou seulement `/a-retenir/` ? | conditionne l'application Access à créer (étape 3 du guidage) |
| 2.2 | « **Normes** » ou « Référentiels et catalogues » (site tortuetech) | 90 commits de déplacement et une suppression d'index ont été promus en production le 2026-12-06 sans qu'il l'ait demandé ; trois options lui ont été présentées, aucune réponse. **Rien ne bouge tant qu'il n'a pas tranché** |
| 2.3 | Renommer le dossier de données `anonymisation/` en `pseudalis/` | son service tourne : il faut l'arrêter, renommer, relancer |
| 2.4 | Faut-il un mot de passe propre au carnet, en plus d'Access ? | dépend de 2.1 ; mon conseil est **non** si Access par Google suffit |
| 2.5 | Que faire de la sauvegarde : la refaire à la main, ou l'automatiser ? | voir 4.1 |

## 3. Ce que lui seul peut faire

| # | Quoi | Pourquoi lui |
|---|---|---|
| 3.1 | `bash macos/relance/install.sh` | pose le LaunchAgent de relance ; l'outil a refusé que je le lance |
| 3.2 | Installer l'élève 4 (`build/atelier/granite-4.0-350m-eleve4.gguf`) | l'installation d'un modèle passe par une signature Secure Enclave : c'est à lui |
| 3.3 | Finir l'identifiant OAuth Google, puis Access | en cours, remis à plus tard par lui ; console Google Auth Platform, projet `gulliver` créé |
| 3.4 | **Brancher un disque pour Time Machine** | aucune destination configurée : ni ses clés, ni ses réglages, ni son système n'ont de copie |

## 4. Sécurité et sauvegardes — l'état réel

| # | Sujet | Constaté le 2026-12-06 |
|---|---|---|
| 4.1 | Sauvegarde de `~/dev` | **faite et vérifiée** : archive de 1,4 Go (41 160 fichiers) sur le Mac mini et sur le M2, empreinte recalculée identique, restauration éprouvée au bit près. Mais elle est **datée** : elle vieillit dès maintenant |
| 4.2 | `gulliver-cyber-note` (4,2 Mo) | **toujours hors de tout dépôt git** ; il n'est protégé que par l'archive du 4.1 |
| 4.3 | Adresses réseau dans la doc publiée | **fait** : fork, miaou, manuel du site, carnets republiés, plus aucune adresse lisible |
| 4.4 | Historique public de git | les anciennes adresses y restent, et le dépôt est public. Les en ôter demanderait de réécrire l'historique et de pousser en force : **interdit par les règles du fork** |
| 4.5 | Les carnets sont ouverts à tous | six adresses sans aucun filtre ; c'est l'objet de 2.1 |

## 5. Ce qui est clos aujourd'hui, et n'a plus à revenir

- Chantier X1 (apprendre sur les distributions du maître) : l'élève 4 est retenu, reste à l'installer.
- X9 étape 0 : le relevé a renversé le plan deux fois et fixé le gain à attendre, de l'ordre de ×1,25.
- X9 étape 1 : les quatre transpositions, 8.6.1.
- La copie du soir des carnets et le site local Astro, tous deux réparés.
- Le retrait des adresses et du nom d'équipe Cloudflare de la doc et du blog.

---

**Règle que ce fichier se donne** : une ligne n'y entre que si son état a été vérifié, et en sort dès qu'elle est
finie. Un sujet qui attend une décision de l'humain reste en 2 et n'est **pas** tranché à sa place.
