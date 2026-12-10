# Dlib Transformer Extensions sur macOS, épisode 91 : un calculateur libre n'est pas un calculateur gratuit

> **Repère de vitesse** (Mac mini M5 Pro) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 682 tokens/s** sur 512 tokens et **2 852** sur 4 096 (4B). Rien de neuf dans cet épisode : il raconte une piste essayée et abandonnée, et le code écrit pour elle a été retiré.

Suite de l'épisode 90 : la lecture des noyaux des moteurs concurrents avait refermé le chantier de la vitesse, en n'y laissant qu'une seule piste nommée. Celle-ci. Cet épisode raconte comment elle est tombée, et pourquoi l'échec vaut d'être écrit.

## Un petit modèle qui prend de l'avance

Rappel du mécanisme. Pour écrire plus vite, Gulliver fait travailler deux modèles : un gros, lent et juste, et un petit apprenti, rapide et approximatif. L'apprenti propose cinq mots d'avance ; le gros les relit tous d'un coup et garde ceux qu'il aurait écrits lui-même. Quand il en garde cinq, on a gagné quatre passes.

C'est comme un apprenti maçon qui prépare cinq briques pendant que le maître pose la précédente : si les cinq briques sont les bonnes, le maître avance cinq fois plus vite ; sinon il jette celles qui ne vont pas.

Problème : les deux travaillent **l'un après l'autre**. L'apprenti prépare, puis attend ; le maître relit, puis attend. Le processeur chôme pendant que le GPU travaille, et réciproquement. D'où l'idée : que l'apprenti prépare le lot **suivant** pendant que le maître relit le lot courant. Sur le papier, dix pour cent de gain.

## Le dernier mot que personne ne relit

Première surprise, et elle n'a demandé aucune ligne de code. L'apprenti est **prévisible** : à contexte donné, il choisit toujours le mot qu'il juge le plus probable, sans tirage au sort. Sa suite de mots est donc une fonction, pas un hasard, et une suite calculée une fois reste valable tant que le gros modèle écrit exactement ces mots-là.

Sauf qu'il y a un mot de trop. Quand l'apprenti propose cinq mots, le gros modèle en rend six : les cinq qu'il vérifie, et **un sixième qu'il écrit lui-même**, celui qui vient après. Ce sixième-là, personne ne l'a prédit, et c'est précisément lui qui doit coller à la suite préparée d'avance pour que l'avance serve.

L'image : on a fait relire cinq lignes à un correcteur, et il en ajoute une sixième de sa main. Si on a préparé la page suivante en supposant ce qu'il allait écrire, il faut avoir deviné juste — et ce pari-là, personne ne l'a vérifié.

La bonne nouvelle, c'est que ce pari se mesure avec un outil déjà écrit : la probabilité que la suite préparée serve est exactement celle qu'un brouillon de **six** mots soit accepté en entier. Sur Granite 4.2 8B et son apprenti instruit : cinq mots acceptés dans 34,9 % des tours, **six dans 29,1 %**, sept dans 22,2 %. La promesse de dix pour cent tombe donc à **8,9 %** avant qu'on touche au clavier.

## Le mécanisme marche, et c'est là que ça devient intéressant

Le code a été écrit : la suite de mots de l'apprenti est retenue d'un tour sur l'autre, et le tour suivant la reprend si le gros modèle a écrit exactement ces mots. Deux contrôles avaient été prévus d'avance, et tous deux ont servi.

Le premier a attrapé une erreur de réglage. On avait fait prendre à l'apprenti **un** mot d'avance, en croyant qu'un seul suffirait. Il ne sert jamais : après un tour entièrement accepté, cet unique mot d'avance est précisément celui qui valide la suite, et il n'en reste aucun pour le brouillon. Le compteur l'a dit sans appel : la suite préparée a servi **zéro fois** sur trois cent soixante-dix tours, pour trois cent seize passes dépensées. L'avance utile est de onze mots, pas d'un.

Le second contrôle, lui, a confirmé l'hypothèse centrale. Avec la bonne longueur, la suite préparée est retrouvée dans **22,5 %** des tours du moteur — là où la mesure faite à côté, hors du moteur, en prédisait 22,2 %. Deux chemins indépendants, le même chiffre : l'idée tient debout.

## La facture

Restait à sortir ces passes d'avance du chemin critique, pour qu'elles ne coûtent rien : l'apprenti sur le processeur pendant que le gros modèle occupe le GPU. Le terrain semblait dégagé — une passe sur le GPU quitte le code du processeur avant d'ouvrir le moindre calcul parallèle, et la veille, une mesure avait montré que les deux calculateurs cohabitent sans que le GPU perde quoi que ce soit.

Résultat : le fil concurrent n'a récupéré que 1,4 seconde sur 4,7. La même passe d'apprenti coûte **3,4 millisecondes** sur le chemin critique et **7,1 millisecondes** dans le fil parallèle. Deux fois le prix.

Trois explications ont été essayées, chacune mesurée, chacune démentie : le réglage qui réserve les calculs courts aux cœurs rapides, un deuxième atelier de threads réservé à l'apprenti (celui du moteur n'exécute qu'un calcul parallèle à la fois, il pouvait faire la queue), et la classe de priorité du fil, que macOS relègue sur les cœurs d'économie quand on ne la demande pas. Trois fois 7,1 millisecondes. Le surcoût est celui de la concurrence elle-même, très probablement la mémoire, que le gros modèle sature déjà à lui seul.

Le gros modèle, lui, ne perd rien : 6,44 secondes de calcul avec le fil contre 6,28 sans. Les deux ne se gênent pas. Mais **le second payeur paie pour deux.**

| Granite 4.2 8B et son apprenti, huit questions | tour 1 | tour 2 |
|---|---|---|
| sans la suite préparée d'avance | 21,70 s | 21,94 s |
| avec la suite préparée, sur un fil parallèle | 25,63 s | 24,83 s |

**Quinze virgule six pour cent de perdus**, là où l'on espérait huit virgule neuf de gagnés. Le code a été retiré.

## Pourquoi c'est l'arithmétique qui a le dernier mot

On pourrait croire à un défaut de programmation, et chercher encore. Le calcul dit que non. On dépense **six** passes d'avance pour avoir **22 %** de chances d'en économiser cinq : l'espérance est de 1,1 passe gagnée contre six misées. Un tel pari n'est tenable **que si la mise est gratuite**. Elle ne l'est qu'à 76 %, et le quart qui reste coûte trois fois ce que le pari rapporte.

Raccourcir l'avance n'y change rien : elle réduit la mise et le gain dans la même proportion. C'est la forme du pari qui est mauvaise, pas la façon de le tenir.

## Ce que trois échecs de suite ont appris

Trois pistes de parallélisme sont tombées en deux étapes : faire travailler le maître et l'élève en même temps pendant un entraînement, confier l'apprenti au processeur neuronal, et celle-ci. Chaque fois, la mesure a précédé le code — sauf la dernière, où le code a été écrit parce que le chiffre, lui, l'autorisait.

Le projet avait tiré d'un chantier précédent une règle qui a bien servi : **un calcul va au calculateur libre, pas au plus rapide.** Il faut maintenant y ajouter son revers, et c'est le vrai acquis de cette étape : **un calculateur libre n'est pas un calculateur gratuit.** Un ouvrier qui ne fait rien ne travaille pas pour rien : il puise à la même source que celui qui travaille déjà, et sur une machine où tout le monde lit la même mémoire, cette source est le goulot.

Dernière leçon, plus désagréable : la veille, une mesure avait établi que les deux calculateurs cohabitent presque sans frais. Elle avait raison — pour **deux programmes séparés qui tournent en continu**. Elle ne disait rien de deux fils d'un même programme, dont le travail arrive par rafales de six passes calées sur la passe du GPU. Une cohabitation mesurée dans un décor ne se transporte pas dans un autre, et c'est l'erreur qu'on a commise en croyant le contraire.

## Pour les curieux : les chiffres et les commandes

La borne se lit dans l'outil de mesure de l'apprenti, sans toucher au moteur. Chaque ligne est un lancement complet, mêmes questions, même séance :

```
apprenti_runtime granite-4.2-8b.gguf granite-4.0-350m-eleve.gguf questions.txt 5 150 8
  proposals kept: 815 of 1700 (47.9 %), 3.35 tokens per pass
  accepted per pass: 0:86 (25.3 %) 1:55 2:52 3:31 4:17 5:99 (29.1 %)
```

Le diagnostic du surcoût, lui, a demandé trois compteurs posés dans le moteur, le temps de la mesure :

```
gros modele 6.44 s | fil 5.56 s pour 784 passes = 7.1 ms/passe | attente residuelle 1.35 s
```

Et le bilan a été pris dans **le même binaire**, un témoin d'environnement coupant l'avance, pour que rien d'autre ne diffère entre les deux configurations — ni le compilateur, ni l'ordre des mesures, ni la charge de la machine, relevée à chaque tour entre 3,2 et 4,8.

Le texte écrit est resté identique octet pour octet dans toutes les configurations, et il ne pouvait pas en être autrement : le gros modèle relit chaque mot. Un brouillon mal préparé ne peut jamais changer une réponse — seulement coûter du temps. C'est la garantie qui rend ce genre d'expérience possible sans risque pour l'utilisateur.

Au passage, un détail qui ne concerne pas la piste mais vaut d'être noté : l'apprenti instruit à l'atelier garde 48 % des propositions là où le petit modèle publié tel quel n'en garde que 27 %, et l'écart de vitesse va de ×1,64 à ×1,14. La borne de la piste abandonnée valait 8,9 % pour le premier et 4,0 % pour le second — un même mécanisme, deux mondes.

## La suite

Le moteur n'a plus de piste nommée à plus de deux pour cent, et l'atelier non plus. Le carnet quitte donc la vitesse pour de bon. La suite est un sujet neuf : affiner un modèle sur ses propres textes, ou reprendre dans Gulliver les dix mille lignes d'un autre projet qui mesure la sécurité des modèles.
