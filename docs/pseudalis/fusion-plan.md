# Fusion de Pseudalis dans Gulliver : le plan

Décision de l'humain (2026-12-01) : une seule application, Gulliver, avec un bouton pour passer de la discussion à l'anonymisation, la même connexion, et Pseudalis sans dlib. Ce document dit dans quel ordre on y va et ce qu'on a tranché ; l'avancement est dans `logs/reprise.md`.

## Les trois phases

| Phase | But | Fin de la phase |
|---|---|---|
| 1. Une seule application | Le service de Gulliver fait tout ce que faisait celui de Pseudalis | Le service séparé (port 18444) ne tourne plus ; le test complet de Pseudalis passe sur Gulliver |
| 2. Pseudalis sans dlib | Le moteur (détection, remplacement, documents) réécrit hors de dlib, octets identiques | `libpseudalis-engine.dylib` ne contient plus dlib |
| 3. Le ménage | Le dossier `pseudalis/` disparaît | dlib ne sert plus qu'à l'atelier d'entraînement à venir |

## Phase 1, étape par étape

| Étape | Quoi | Vérification |
|---|---|---|
| 1a (3.5.0, 3.6.0) | Le chiffrement, les outils de texte et le base64 du service sans dlib | Comparaisons avec dlib : 0 différence |
| 1b (3.7.0) | Le moteur en bibliothèque à part, `bin/lib/libpseudalis-engine.dylib` | Test complet, 37 étapes |
| 1c (3.8.0) | Le service de Pseudalis découpé : `open()` (clés, coffre, base, moteur, dossiers surveillés, tâches de fond) et `close()`, sans serveur ; le serveur HTTPS à part, pour le service séparé tant qu'il existe ; un verrou sur le dossier de données ; les descriptions d'images par une fonction donnée par l'hôte | Test complet, 37 étapes |
| 1d (Gulliver 7.37.0, Pseudalis 3.9.0) | Gulliver ouvre Pseudalis dans son propre service quand `PSEUDALIS_HOME` est donné, et sert ses routes sous `/pseudalis/v1` et sa page sous `/pseudalis/` | Test complet de Pseudalis rejoué sur le service d'essai de Gulliver |
| 1e (Gulliver 7.38.0) | Le relais de Gulliver protège ses textes par appel direct (plus de HTTPS vers Pseudalis) ; les images décrites par le moteur de Gulliver directement | Tests du relais et `test_macos_copie.sh` |
| 1f (Gulliver 7.38.0, Pseudalis 3.10.0) | Le sélecteur « Gulliver \| Pseudalis » (il existait pour le service séparé), mené à `/pseudalis/` dans le même onglet dans la page de Gulliver ; la page de Pseudalis envoie la séance de Gulliver | Banc de la page |
| 1g (Pseudalis 4.0.0, Gulliver 7.38.1 ; bascule le 2026-12-01) | Le service séparé retiré (`main.cpp`, certificats, téléchargements, client de Gulliver) ; vrais services basculés avec l'accord de l'humain. Reste : retirer de Gulliver son chemin HTTPS vers le service séparé. Le rangement du code dans le dossier de Gulliver attend la phase 3 | Test complet, test de Gulliver ; vrai service basculé avec l'accord de l'humain |

## Décisions

- **Un réglage de Pseudalis qui redémarrait son service** (lecteur, ordre des dates) redémarre le service de Gulliver (7.37.0) : les routes de Pseudalis tiennent son service par un pointeur, et le rouvrir sous des requêtes en cours serait risqué ; ces réglages changent rarement.
- **Gulliver construit après Pseudalis** : il copie le moteur depuis `build/macos-pseudalis/bin/lib` (ou `-DGULLIVER_PSEUDALIS_ENGINE`) ; sans moteur, il démarre sans anonymisation et dit pourquoi.
- **Les données restent où elles sont** : `PSEUDALIS_HOME` (sur le Mac : `build/pseudalis-home`), clés, coffre, base et dossiers surveillés compris. Aucun déplacement, aucune conversion.
- **Gulliver n'ouvre Pseudalis que si `PSEUDALIS_HOME` est donné.** Sans cette variable, rien n'est créé : le service d'essai de Gulliver et ses tests ne touchent jamais aux vraies données.
- **Un seul programme à la fois sur un dossier de données** : un verrou (`flock` sur `service.lock`) l'assure. Le service séparé et Gulliver ne peuvent pas traiter les mêmes dossiers surveillés ensemble ; le second qui arrive se passe d'anonymisation et le dit dans son journal.
- **Qui a droit à l'anonymisation** : les mêmes règles que les réglages de Gulliver (`require_manager`). Libre depuis le Mac lui-même, réservée à la session de l'administrateur depuis le réseau de la maison, refusée par Internet (passerelle de Cloudflare). Raison : le coffre garde les originaux de tous les documents, sans séparation par profil ; tant que ce n'est pas le cas, seul l'administrateur peut les voir. Les routes `/pseudalis/` sont donc classées « refusées » dans `cloudflare/lib/routes.js`.
- **Le moteur est chargé, pas compilé** : Gulliver ne compile aucune ligne de dlib ; il charge `libpseudalis-engine.dylib` (bâtie par la construction de Pseudalis) par `dlopen`, et refuse une bibliothèque dont l'interface n'est pas celle attendue.
- **Les espaces de noms restent séparés** pendant la phase 1 (`pseudalis::` et `gulliver::`, chacun son JSON et son journal) : le code bouge le moins possible, les tests de Pseudalis restent valables. L'unification vient après, morceau par morceau.
