# Pseudalis sur macOS, épisode 6 : chez Gulliver

> **Repère de débit** : inchangé depuis [l'épisode 4](04-des-detecteurs-reentraines.md) (MacBook Air M2) : protection d'un texte de 30 000 octets en **1,46 à 1,48 s**, soit **20,3 à 20,6 Ko/s**. Pas de nouvelle mesure à cette étape : le moteur qui protège les textes n'a pas changé.

Suite de [l'épisode 5](05-la-serrure-changee.md) : la serrure changée sans prévenir. Pseudalis démarrait de nouveau. À cette étape, il a quitté sa maison pour s'installer dans celle de Gulliver.

## Deux portes pour une seule famille

Pseudalis avait son service à lui, sur son propre port, avec son serveur HTTPS, son autorité locale et sa page. Gulliver, sur le même Mac, avait les siens. Pour passer de l'un à l'autre, on ouvrait un autre onglet, et Gulliver écrivait à Pseudalis par le réseau, comme à un voisin, quand il fallait pseudonymiser une question.

L'humain a demandé une seule application, la même connexion, et un Pseudalis qui ne doive plus rien à dlib. Ce premier pas, une seule application, est fait. Le récit côté Gulliver est dans [l'épisode 76 du portage](../76-deux-maisons-et-une-langue.md).

## Ce qu'on a emporté, ce qu'on a laissé

On a d'abord retiré au service ce qu'il empruntait à dlib : le chiffrement de la clé maîtresse et du coffre passe par CommonCrypto, celui de macOS, et les outils de texte des termes imposés sont copiés dans Pseudalis. Rien ne devait changer d'un octet, et rien n'a changé : la vraie clé maîtresse, dérivée des deux façons, donne les mêmes clés, et les documents déjà protégés se restaurent comme avant.

Le moteur, celui qui reconnaît les données personnelles, est devenu une bibliothèque à part, qu'on branche au démarrage. Il porte encore dlib à l'intérieur : le réécrire sans lui est l'objet de la prochaine phase.

Le service, lui, a été coupé en deux. Ce qui ouvre les données (clés, coffre, base, dossiers surveillés) s'ouvre maintenant dans le service de Gulliver, et la page de Pseudalis est servie à l'adresse `/pseudalis/` de Gulliver. Son serveur HTTPS, son autorité locale et son accès réseau n'ont plus de raison d'être : Pseudalis 4.0.0 n'a plus de programme à lui.

## Les données ne bougent pas

Rien n'a été déplacé. Le dossier de données reste où il était, avec ses clés, son coffre et ses dossiers surveillés. Un verrou empêche deux programmes de l'ouvrir ensemble : tant que l'ancien service tourne, Gulliver démarre sans anonymisation et le dit, sans rien toucher.

## Qui peut entrer

Le coffre garde les originaux de tous les documents, sans séparation par profil. L'anonymisation suit donc la règle des réglages de Gulliver : libre sur le Mac lui-même, réservée à l'administrateur depuis la maison, refusée par Internet.

## Pour les curieux : versions et vérifications

| Version | Ce qui change | Vérification |
|---|---|---|
| 3.5.0 | Chiffrement par CommonCrypto et Security | 9 000 comparaisons avec dlib, 0 différence ; clés réelles identiques |
| 3.6.0 | Outils de texte copiés, base64 sans Mbed TLS | 17 197 568 + 3 000 comparaisons, 0 différence |
| 3.7.0 | Moteur en bibliothèque, 12 fonctions exportées | Test complet, 37 étapes sur 37 |
| 3.8.0 | Service ouvert sans serveur, verrou `service.lock` | 37 sur 37 ; un second service refusé |
| 3.9.0 | Ouvert dans Gulliver 7.37.0, effacement sûr de la base | 37 sur 37 sur un service d'essai de Gulliver |
| 3.10.0 | Page dans Gulliver, séance de Gulliver envoyée | Banc de Gulliver |
| 4.0.0 | Service séparé retiré | 38 sur 38, par Gulliver |

## La suite

Il reste à basculer le vrai service de l'humain (arrêter l'ancien, redémarrer Gulliver), puis la longue deuxième phase : le moteur sans dlib, morceau par morceau, chacun prouvé identique à l'ancien sur de vrais documents.
