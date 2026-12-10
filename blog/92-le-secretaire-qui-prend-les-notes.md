# Dlib Transformer Extensions sur macOS, épisode 92 : le secrétaire qui prend les notes

> **Repère de vitesse** (Mac mini M5 Pro) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 682 tokens/s** sur 512 tokens et **2 852** sur 4 096 (4B). Cet épisode ne touche pas au moteur : il déplace du travail du navigateur vers le service, sans changer un seul calcul.

Suite de l'épisode 91 : la dernière piste de vitesse écartée, il fallait un sujet neuf. Un chantier ouvert depuis plusieurs versions attendait son dernier morceau, et c'est lui qu'on a repris.

## Un chantier qui vide une pièce

Le chantier porte un nom sans détour : « vider le JavaScript du navigateur ». L'idée vient d'une demande simple : que la page n'ait plus à faire que de l'affichage et des clics, et que tout le reste se fasse dans le service, en C++.

Pourquoi ? Pour la même raison qu'on ne demande pas au comptoir d'un magasin de tenir la comptabilité. Le comptoir sert à parler au client ; les écritures se font à l'arrière, une fois, par quelqu'un qui a les livres sous la main. Quand le navigateur est un téléphone, la différence se sent : chaque calcul qu'il ne fait pas est de la batterie qu'il garde.

Le huitième morceau de cet inventaire avait un titre qui disait son contenu : « le travail des modèles ». Trois choses y figuraient. Les **titres** des discussions, écrits par un petit modèle à partir de la première question — partis au service en 7.35.0. La **mémoire** de l'utilisateur, ces faits que le service retient d'une discussion à l'autre — partie en 7.36.0. Et les **résumés** des longues discussions, qui sont restés.

C'est le dernier qu'on a déplacé.

## Ce qu'est un résumé, ici

Une discussion a une place limitée. Le modèle lit une fenêtre de texte, et cette fenêtre ne s'agrandit pas : passé un certain point, les plus anciens échanges doivent sortir. Si on les jetait, le modèle perdrait le fil ; alors on les remplace par un résumé, que la première question emporte avec elle.

C'est le cahier de notes d'une réunion qui dure. On ne relit pas les quatre heures écoulées ; on relit la page de notes, et on continue.

Le résumé lui-même est écrit par un modèle, le **modèle de fond** : un petit modèle que le service garde chargé pour les besognes de l'ombre, les titres, la mémoire, les descriptions d'images. On lui donne les échanges à résumer et le résumé précédent, et il réécrit les deux en un seul.

Avec une difficulté : les échanges à résumer ne tiennent pas forcément dans **sa** fenêtre à lui. Il faut donc les lui donner par **parties**, les plus anciennes d'abord, en lui redonnant chaque fois le résumé qu'il vient d'écrire. Et la taille de chaque partie dépend de la longueur de ce résumé — qu'on ne connaît qu'une fois qu'il l'a écrit.

C'est ce travail de découpage, en plus de l'appel au modèle, que le navigateur faisait.

## Un déménagement en deux temps

On n'a pas déplacé l'ensemble d'un coup, et c'est volontaire.

**Premier temps** : les fonctions de calcul seules, sans rien brancher. La mise en texte brut des échanges, le nettoyage d'un résumé dont le modèle a répété les lignes, la consigne qu'on lui envoie, et le découpage en parties. Rien de visible, aucune route, aucune différence pour personne.

L'intérêt est qu'on peut alors **comparer**. On a fait tourner, côte à côte, les fonctions du navigateur et leurs traductions en C++, sur 1 824 cas bâtis à partir de onze vraies discussions et de cas tordus faits exprès. Elles donnent le même texte, caractère pour caractère. Un seul écart, voulu et consigné : une image sans nom faisait écrire au navigateur le mot « undefined » — un cas que la page ne produit jamais, et qu'il valait mieux ne pas conserver.

C'est la différence entre déménager en vérifiant chaque carton et déménager en espérant. Un résumé qui diverge de son ancienne version ne se voit pas : il est simplement un peu moins bon, pour toujours, sur toutes les longues discussions.

**Second temps** : la route. Le navigateur envoie les échanges, le service rend le résumé. Près de cent lignes de JavaScript ont quitté la page du même coup.

## Ce qu'on garde au navigateur, et pourquoi

Une chose est restée dans la page, et le choix mérite d'être dit : **le moment** où l'on compacte.

Le service sait écrire un résumé. Mais il ne sait pas qu'une réponse est en train de s'afficher, qu'un onglet vient d'être fermé, qu'une discussion a été supprimée pendant le travail. La page, elle, le sait. Elle garde donc la décision — « c'est maintenant, voici les échanges » — et confie l'exécution.

C'est le partage qu'on avait déjà fait pour les titres, et il tient pour la même raison : décider appartient à qui voit, exécuter à qui a les outils.

## Quatre corrections, trouvées en écrivant

Le plan avait été relu trois fois avant la première ligne de code. Il contenait tout de même quatre erreurs, toutes trouvées en l'exécutant.

| Ce que le plan disait | Ce qui était vrai |
|---|---|
| Le service calcule lui-même la place et la vitesse du modèle de fond, « qu'il connaît mieux » | Il ne les connaît pas mieux : ces valeurs viennent de l'état que la page a reçu, avec ses arrondis à elle. Deux sources pour la même grandeur, c'est une divergence qui attend son heure. La page les envoie, comme elle le fait déjà pour la mémoire |
| La route appelle le modèle de fond et récupère son texte | Elle récupérait le texte, mais pas la **raison de l'arrêt**. Or un résumé arrêté net par sa longueur doit être coupé à sa dernière phrase entière, et la page le faisait. Sans cette information, les résumés les plus longs finissaient au milieu d'un mot |
| Une route nouvelle s'ajoute et c'est tout | La passerelle qui expose la discussion depuis l'extérieur refuse par défaut tout ce qui n'est pas classé, et son test le vérifie. Une route non classée reste fermée — ce qui est exactement ce qu'on veut, et ce qui fait échouer le test tant qu'on ne l'a pas dit |
| Un verrou par profil, comme pour la mémoire | La route ne demande pas de profil : elle ne lit rien de la base, tout ce qu'elle résume est dans sa requête. Le verrou porte donc sur la discussion |

La deuxième est la plus intéressante, parce qu'elle était invisible. Tout aurait fonctionné ; les résumés auraient simplement été un peu moins propres, sans que rien ne le signale.

## Pour les curieux : la vérification

Le service d'essai tourne dans un dossier à lui, hors ligne, avec un seul modèle importé — un Qwen3.5 de 0,8 milliard de paramètres, assez petit pour répondre en une seconde.

Un résumé simple, sur quatre échanges :

```
{"summary":"**Facts:**\n- Device: Mac Mini M5 Pro\n- Memory: 64 Go\n- Service Port: 8443\n- Database: gulliver.db
...","parts":1}
```

Le même travail sur seize échanges, avec une place volontairement serrée à 900 tokens, se fait en **trois parties**, et le résumé final porte bien les sujets des trois.

Un deuxième appel lancé pendant le premier, sur la même discussion :

```
{"error":{"message":"this conversation is being summarized","code":"summary_busy"}} [409]
```

Quatre corps mauvais — des bornes hors des échanges, une borne nulle, une place nulle, des échanges qui ne sont pas une liste — sont refusés avant tout appel au modèle, ce qui est le bon ordre : on ne réveille pas le modèle pour une requête qu'on sait fausse.

Et la coupe à la dernière phrase entière s'est montrée d'elle-même, sur un résumé arrêté par sa longueur, à sa marque :

```
..., 174ms, 179ms, 184ms, 189ms, 194ms, …
```

Ce « … » final n'est pas du modèle : c'est la fonction de coupe qui le pose. Sa présence prouve que la raison d'arrêt a bien été lue — celle qui manquait au plan.

## La suite

Le huitième morceau de l'inventaire est fini. Le neuvième l'attend, et il est plus gros que les trois précédents réunis : **tout le prompt** — le message système, les documents, les extraits, les images, la mémoire, assemblés aujourd'hui par le navigateur. C'est le cœur de ce que le modèle voit.

À suivre.
