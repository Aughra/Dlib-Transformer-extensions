# Feuille de route des sujets ouverts — au 2026-12-07

Demande de l'humain, le 2026-12-06 : « le reste fait toi une road map ». Ce fichier rassemble **tout ce qui est
ouvert**, dans le fork comme à côté (carnets, site, Cloudflare, sauvegardes), pour que rien ne vive seulement dans
la mémoire d'une session. Il se relit et se corrige ; ce qui est fini en sort et va au journal.

L'état de chaque ligne a été **constaté**, pas supposé ; la partie 1 a été revue le 2026-12-07, après la 8.11.1.

---

## 1. Ce que je peux faire seul, sans rien demander

| # | Sujet | Où on en est | Prochain pas |
|---|---|---|---|
| 1.1 | **Chantier X9, la suite : attention tête par tête ou demi-précision** | étapes 0 à 11 **finies** (8.6.1 à 8.10.0) : vocabulaire et MLP sur le GPU, norme des gradients par blocs, gradients de poids en vol, `s` gardé au lieu d'être recalculé (+5,5 %), et les **seize leçons d'un lot chevauchées** (+39,1 %, le plus gros gain d'une étape) — **548,25 → 1 545 tokens/s, ×2,82** vérifié de bout en bout, justesse identique chiffre pour chiffre. Étapes 6 (AdamW) et 9 (partage d'un produit) annulées | deux pistes, aucune commencée : (a) l'**attention tête par tête** (17,5 % du pas, quelques centaines de GF/s contre 2 324 pour le GPU groupé ; **1.3 n'est plus un préalable, éprouvé le 2026-12-07**, reste un softmax causal en Metal) ; (b) la **demi-précision**. Les deux menaceraient pour la première fois l'égalité au bit (l'`exp` du GPU ne rend pas le dernier bit de `std::exp`) et touchent un fichier partagé avec le moteur. **Validation encore à faire** : un entraînement complet sous pipeline, comparé à l'élève 4 |
| 1.2 | X9, étape 10 (ex-étape 5) : noyaux élémentaires, **redevenue prioritaire** — l'étape 9 a montré que le GPU va à 2 324 GF/s sur deux produits groupés contre 1 662 sur un produit isolé : chaque opération élémentaire restée au processeur coupe une chaîne en deux envois (l'étape 6, AdamW, est **annulée** : 0,5 % du temps, déjà à la bande passante de la machine) | planifiée, et **moins urgente qu'annoncé** : l'étape 4 a montré que les noyaux élémentaires n'étaient pas un préalable (les produits se suivent par groupes, quatre attentes par couche suffisent) | l'étape 5 est le vrai travail : les passes arrière n'existent nulle part en Metal ; on lit le code de l'archive de dlib, on ne le copie pas. Laisser les projections d'attention au processeur (le GPU y perd 15 à 20 %) |
| 1.3 | ~~Les pas (`rowBytes`) non alignés sur 16 octets~~ **éprouvé le 2026-12-07 : MPS les accepte** | `test_metal` les couvre désormais : les quatre formes de transposition avec un pas décalé de 1 flottant (donc des `rowBytes` multiples de 4 et non de 16) donnent la **même justesse** qu'alignés, 7 à 9·10⁻⁸ contre 8·10⁻⁸. Les quatre cas sont placés **en dernier** dans le test : MPS n'est pas tenu de les accepter, et un refus d'une version future de macOS serait une assertion fatale — mieux vaut perdre ce cas seul que les cent qui précèdent | **l'obstacle supposé de l'attention tête par tête est levé**. Reste à mesurer, le jour où elle se fera, si un pas non aligné **coûte de la vitesse** : l'essai ne prouve que l'acceptation et la justesse, sur des dimensions minuscules (37×53×91) |
| 1.7 | Le relevé `ATELIER_PROFIL` ne voit plus les produits portés sur le GPU | constaté en écrivant 3c ; devenu plus gênant depuis l'étape 4 (le MLP a disparu du relevé) | sans conséquence tant qu'on mesure en tokens/s et avec `ATELIER_GPU=0` ; à reprendre si le choix d'un produit à porter devient fin |
| 1.8 | ~~L'étape « relay settings » du test complet ne distingue pas « refusé » de « personne au bout »~~ **fait le 2026-12-07** | `relay_guard` lit maintenant le journal du service **avant toute attente** et dit « the network port N was refused to the service, taken by another program ? » ; si le port a bien été ouvert mais ne répond pas, il le dit autrement. Lire le journal d'abord, et non attendre, importe : un autre serveur qui tient le port répondrait au `curl` et masquerait la cause. Vérifié en provoquant le cas (port occupé par `nc`, le service écrit sa ligne, le motif la trouve) et par le test complet, 0 échec | — |
| 1.9 | **La perplexité des Gemma 4 est juste, mais incomparable** (cause trouvée le 2026-12-07) | **Ce n'est pas un défaut de Gulliver, et c'est prouvé** : sur le même texte et le même fichier, Gulliver donne 36,63 contre **36,54** à llama.cpp pour E4B (0,2 %) et 386,05 contre **389,12** pour le 12b (0,8 %). **La cause est une architecture, pas un bug** : les modèles à 386, 3 022 et 14 393 (12b, 26B-A4B, GemClone-31B) **partagent K=V sur leurs couches globales** — leur fichier n'a pas d'`attn_v` aux couches 5, 11, 17… —, ce que Gulliver applique exactement comme l'architecture le demande (copie avant la norme de K et avant la rotation, norme sans poids, jamais tournée : `cpu_runtime.cpp` l. 1978-2006) ; E2B et E4B ne le partagent pas et restent à 36-70. Le partage économise la moitié de la mémoire des couches globales et se paie en finesse de prédiction, pas en justesse des réponses (98 et 100 sur 100 à l'épreuve). **Écartés par la mesure** : la tokenisation (les trois Gemma donnent 21 861 tokens, à l'identique), le vocabulaire (Gemma 3,46 octets par token, Qwen 3,54 : Qwen comprime *mieux*), le texte (le 12b est à 392 sur de l'anglais ordinaire), le plafond des logits, et la lecture des têtes de clés par couche. Détail et preuves : [logs/plan-1-9-perplexite-gemma.md](plan-1-9-perplexite-gemma.md) **fait, Gulliver 8.11.0** : le conseil marque d'un « † » les perplexités qui ne se comparent pas et la note en donne la raison ; le moteur le détecte au chargement (`cpu_runtime::description()`), le banc le transmet par une ligne `kveq|id`. Les trois tests du conseil passent **sans qu'une fixture change** (l'égalité avec le Python d'origine survit), un cas nouveau couvre le marquage. **Reste ouvert, et c'est petit** : l'écart de MLX, qui donne 1 734 avec le BOS forcé contre 2 938 et 2 881 à Gulliver et llama.cpp — 40 % plus bas sur une troisième implémentation du même partage |
| 1.10 | ~~Le test de la page sort en échec alors que tous ses contrôles passent~~ **fait le 2026-12-07** | La cause était bien celle-là : Chrome écrit une erreur de page pour **toute** réponse ≥ 400, et trois étapes font refuser une requête exprès (401 sans session, 401 sur un mot de passe faux, 422 sur un PDF scanné). Une étape les déclare maintenant par `allow_status`, chacune par son code **et** son adresse. **La proposition de cette feuille de route a été corrigée en l'appliquant** : filtrer *pendant l'étape* aurait été intermittent, les erreurs arrivant du navigateur sans attendre l'étape qui les cause ; les déclarations sont donc ramassées sur **tout** le scénario avant la première étape, et le fichier étant lu en entier d'abord, il n'y a aucune course. Vérifié par une **épreuve négative d'abord** (refus non déclaré → 1 ; mauvais code → 1 ; bon code, autre adresse → 1 ; code et adresse justes → 0), puis par le test complet : **code de sortie 0**, 163 contrôles, 0 échec, les mêmes comptes qu'avant. Pas d'incrément de version (l'outil de test seul, comme 1.8). Plan : [logs/plan-1-10-test-page.md](plan-1-10-test-page.md) | — |
| 1.11 | **L'étape « stop a long answer » du scénario `actions` échoue une fois sur trois** | trouvée en vérifiant 1.10 : sur trois passages complets du 2026-12-07, elle a échoué une fois, sous une charge de 2,21. Elle attend **2 500 ms fixes** après avoir posé une longue question, puis lit le titre du bouton d'envoi, qui ne dit « Arrêter » que si le modèle a commencé à répondre : c'est une course au temps fixe, qui se perd quand la machine est occupée. **Préexistante et sans rapport avec 1.10** (c'est un `expect` qui tombe, pas une erreur de page) | remplacer l'attente fixe par une attente **jusqu'à** la condition (`until`, que `cdp.mjs` offre déjà) : attendre que le bouton passe à « Arrêter », puis cliquer. Tant que ce n'est pas fait, un échec isolé de cette étape se rejoue avant d'être cru |
| 1.4 | Mesurer l'élève 4 dans le moteur | l'élève est retenu et relu sans faute | **après 21 h**, machine calme, mesures alternées — mais il doit d'abord être installé (3.2) |
| 1.5 | Le retour à « **Pseudalis** » | décidé par l'humain, plan écrit et relu trois fois (`logs/plan-retour-pseudalis.md`), **non commencé** | les étapes 1 à 4 et 6 à 7 ne touchent que le dépôt ; l'étape 5 (dossier de données) attend 2.3 |
| 1.6 | ~~`gulliver/web/js/service_reseau.js` montre l'adresse réelle du M2 en exemple~~ **fait le 2026-12-07** | **Décision de l'humain : à nettoyer.** La fiche décrit désormais la **forme** d'une adresse locale (« de la forme 192.168.x.y ») sans en désigner aucune — le plan de retrait garde les plages RFC 1918 hors périmètre, donc la pédagogie de la fiche est préservée. Une **seconde** occurrence a été trouvée au passage, la même adresse dans un jeu de données de `test_host.cpp` : remplacée par une valeur d'exemple (dernier octet à deux chiffres, pour ne pas changer la découpe en termes que le test vérifie). Il ne reste l'adresse que dans `.claude/settings.local.json`, **non suivi par git** donc jamais publié, et nécessaire aux accès `ssh` : laissé tel quel. Gulliver 8.11.1 | — |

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
