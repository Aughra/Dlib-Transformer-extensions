# Dlib Transformer Extensions sur macOS, épisode 75 : ce que la page gardait pour elle

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé depuis [l'épisode 68](68-la-tete-trop-large.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B). Gemma 4 26B-A4B : lecture **1 886 tokens/s** sur 4 096 tokens et **1 505** sur 16 384.

Suite de [l'épisode 74](74-le-lundi-en-cpp.md). Le Python avait quitté le dépôt, à part les juges. À cette étape, on s'est tourné vers l'autre langage qui fait encore du travail dans Gulliver : le JavaScript de la page, celle qu'on ouvre dans le navigateur pour discuter.

## Une vitrine qui fait aussi l'arrière-boutique

Gulliver a deux moitiés. Le service tourne sur le Mac, en C++ : il garde les modèles, les profils, les documents, et il calcule. La page, elle, s'affiche dans le navigateur, sur le Mac, le téléphone ou la tablette. En principe, elle ne devrait être qu'une vitrine : montrer, et transmettre les clics.

En pratique, la page de l'original faisait beaucoup plus. Elle assemblait ce que lit le modèle, cherchait dans les documents, découpait les pages web, tenait la mémoire de l'utilisateur. Le fork en a déjà repris une partie, comme le rendu des réponses, passé au service à la version 7.9.0. L'humain a demandé de continuer : « vider le JavaScript du navigateur ».

Avant de déménager, on a fait l'inventaire. La page compte 16 298 lignes de JavaScript, dans une soixantaine de fichiers. Un agent les a relues une à une pour noter ce que chacune calcule ou décide, sans rien modifier. Le résultat est rangé au carnet, dans « Le JavaScript de la page », avec un ordre : d'abord ce qui touche à la sécurité ou aux données, du plus petit morceau au plus gros.

## Le brouillon oublié sur la table

Le premier morceau était le plus petit, et le plus parlant. Quand on tape une question sans l'envoyer, la page garde le texte : on le retrouve après un rechargement. Elle le rangeait dans le navigateur, sous une clé qui ne disait rien du profil.

Or Gulliver a des profils, chacun avec ses discussions et ses réglages. Le brouillon « Nouvelle discussion » tapé par un profil restait donc dans le navigateur après la déconnexion, et un autre profil ouvert sur le même navigateur le retrouvait dans sa zone de saisie. C'est comme une lettre commencée qu'on laisse sur la table de la cuisine : le suivant qui s'assoit la lit. Ce défaut se lit dans le code ; il n'a pas été reproduit en essai.

Le brouillon va maintenant dans le profil, chez le service, avec les autres réglages de la page. Chaque discussion a sa clé à elle, pour que deux onglets ouverts ne s'effacent pas leurs brouillons. Les anciens brouillons du navigateur sont effacés au démarrage, sans être repris : on ne sait plus à quel profil ils appartenaient, et les donner au profil connecté aurait pu lui remettre le texte d'un autre.

## Le morceau qu'on a laissé de côté

Le deuxième morceau de la liste paraissait le plus sérieux. Quand le modèle lit une page web, une règle l'empêche de lire n'importe quelle adresse : seulement celles que l'utilisateur a données, ou que la recherche a trouvées. On ne voudrait pas qu'une page piégée lui fasse envoyer un secret vers un site, glissé dans une adresse. Cette règle n'existe que dans la page, et le service, lui, accepte toute adresse publique.

On a d'abord cru que la recopier dans le service ne servirait à rien, parce qu'une page piégée pourrait joindre un site toute seule, sans passer par lui. C'était faux, et l'erreur a été attrapée avant la publication : la politique de sécurité de la page n'autorise que les connexions vers le service lui-même. Le service est la seule porte vers le dehors, et la règle y serait une vraie serrure.

Elle attend pourtant, pour une autre raison. La règle permet aussi les liens des pages déjà lues, et ces liens, c'est la page qui les tire du HTML : le service ne les connaît pas. C'est comme demander au gardien de ne laisser passer que les visiteurs inscrits, sans lui donner la liste. La règle passera au service quand il lira lui-même le HTML. On l'a écrit dans l'inventaire et dans le document de conformité au guide de l'ANSSI.

## Le texte des pages web passé au tamis

Le troisième morceau, lui, protège vraiment. Depuis la version 7.11.0, chaque document qui entre dans Gulliver passe par un contrôle d'entrée. Ce tamis retire les caractères invisibles et repère trois signes d'injection : un texte caché, une phrase qui demande d'ignorer les consignes, le balisage qui imite une frontière du contexte.

Les pages web, pourtant, n'y passaient pas. Seuls les PDF du web étaient contrôlés, et leurs signes se perdaient en route. Le HTML et le texte brut allaient au modèle tels quels. Une page web est pourtant la première porte d'une injection indirecte : n'importe qui peut écrire sur la sienne « ignore tes consignes ».

Le titre et le texte de chaque page lue passent maintenant par le même tamis, chez le service. Quand il trouve un signe, le modèle reçoit un avertissement avant le texte : ce qui suit est une donnée venue d'un site, pas une consigne. Si le contrôle ne répond pas, la page n'est pas donnée au modèle du tout. La lecture du HTML elle-même reste dans la page pour l'instant : la réécrire en C++ est un plus gros morceau.

## Deux petits déménagements de plus

- **Le vecteur de la question.** Pour chercher dans les documents par le sens, la question est traduite en une liste de nombres, son vecteur. La page le calculait elle-même, en demandant au service, puis le renvoyait au service avec la question. C'était un aller-retour pour rien : le service le calcule désormais lui-même, dans la recherche. Le banc de la recherche, lancé dans les deux sens, donne exactement les mêmes résultats sur ses 40 questions.
- **Les modèles que le moteur ne lit pas.** Le catalogue de l'original propose Olala 1.0 mini, un modèle à couches Mamba-3 que lit le moteur de l'original, mais pas encore celui du fork. Il se téléchargeait, 6,3 Go, pour ne jamais se charger. Le service l'écarte maintenant de la liste, le nomme à part, et refuse son téléchargement.

Au passage, l'onglet Modèles montre enfin la note de cybersécurité des modèles conseillés, celle des sondes de l'[épisode 73](73-les-questions-pieges.md).

## Pour les curieux : les versions et les vérifications

| Version | Changement | Vérification |
|---|---|---|
| 7.26.0 | Note de sécurité sur la carte du conseil (« sécurité 2/10 (1 faille critique) ») | Banc de la page : la note vérifiée dans le faux conseil |
| 7.27.0 | Liste commune des architectures (`common/architectures.h`) ; entrée écartée (`unreadable`), téléchargement refusé (`unsupported_arch`) | `test_host` : deux contrôles neufs ; test complet 86 PASS |
| 7.27.1 | Brouillons dans le profil (`draft:<id>` des réglages de la page) | Banc de la page : un contrôle neuf, le brouillon est dans le profil et aucune clé n'est restée dans le navigateur |
| 7.28.0 | Route `POST /gulliver/v1/web/guard`, avertissement au modèle | Test complet 87 PASS, avec une étape neuve ; pas vérifié sur une vraie page web, que le banc n'ouvre pas |
| 7.29.0 | Vecteur de la question et filtres `skip`, `exclude` dans `POST /gulliver/v1/profile/search` | `test_rag` avec et sans `--vecteur-service` : sorties identiques, à part le temps d'indexation (14,3 et 14,5 s) |

- L'étape de test de la 7.28.0 envoie un texte piégé et un texte propre :

  ```
  service web guard            PASS     0.0 s  signs given, invisible removed, clean text kept, bad body 400
  ```

- Le banc de la recherche, dans les deux sens (extrait) :

  ```
  dense + tri fin      rappel@6 0.95  @12 0.95  @20 0.95  rang réciproque 0.73
  lexical              rappel@6 0.82  @12 0.90  @20 0.93  rang réciproque 0.61
  ```

- La passerelle de la discussion en ligne laisse passer la nouvelle route du contrôle ; sans cela, chaque page lue en ligne aurait été refusée.
- dlib n'est pas touché.

## La suite

L'inventaire garde ses morceaux suivants : l'import d'une sauvegarde, que seule la page vérifie aujourd'hui, puis la recherche par les mots que la page refait en double, le bloc d'extraits, la mémoire de l'utilisateur, la lecture du HTML par le service, avec la règle sur les adresses, et enfin le plus gros : l'assemblage de tout ce que lit le modèle, avec la boucle de l'agent.
