# Feuille de route des sujets ouverts — au 2026-12-06

Demande de l'humain, le 2026-12-06 : « le reste fait toi une road map ». Ce fichier rassemble **tout ce qui est
ouvert**, dans le fork comme à côté (carnets, site, Cloudflare, sauvegardes), pour que rien ne vive seulement dans
la mémoire d'une session. Il se relit et se corrige ; ce qui est fini en sort et va au journal.

L'état de chaque ligne a été **constaté le 2026-12-06**, pas supposé.

---

## 1. Ce que je peux faire seul, sans rien demander

| # | Sujet | Où on en est | Prochain pas |
|---|---|---|---|
| 1.1 | **Chantier X9, étape 2** : l'allocateur `tampon<float>` qui prend sa mémoire au GPU | étape 1 faite (8.6.1) | **l'étape qui décide du gain** : sans elle, chaque produit recopierait tout. Critère : même perte, même accord, même vitesse à 2 % près, aucun produit encore porté |
| 1.2 | X9, étapes 3 à 6 : vocabulaire, MLP, passes arrière, AdamW | planifiées | ordre revu par l'étape 0 : **porter d'abord ce qui gagne**, laisser les projections d'attention au processeur |
| 1.3 | Les pas (`rowBytes`) non alignés sur 16 octets | non couverts par `test_metal` | à éprouver **à la main**, hors test : un refus de MPS est une assertion fatale |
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
