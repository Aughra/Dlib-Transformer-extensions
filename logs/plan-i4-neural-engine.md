# Plan — I4 : le processeur neuronal, mesuré avant qu'on y croie

> Partie 5 de la feuille de route, idée I4. Écrit le 2026-12-09, après la clôture du chantier du moteur
> (mesures 93 et 94) et l'écartement d'I1. La feuille de route dit d'I4 : « la latence par appel pourrait
> tout manger sur un 350M. **À mesurer avant d'y croire.** » Ce plan ne fait que ça.

## Ce qu'I4 promet, et ce qui en décide

L'idée : faire brouillonner **l'apprenti** sur le processeur neuronal (l'ANE, troisième calculateur de la
puce) pendant que le gros modèle vérifie sur le GPU. Aujourd'hui les deux se disputent le GPU, et le
décodage spéculatif (V7, fait) rend déjà +12 à +35 % selon le duo. Si l'apprenti quittait le GPU, le gros
modèle l'aurait pour lui seul.

**Un seul nombre décide de tout** : le temps d'un appel à l'ANE. L'apprenti écrit ses brouillons **un token
à la fois**, deux à cinq tokens par tour, et le moteur l'appelle donc des milliers de fois par réponse. Si
un appel coûte 3 ms de latence fixe, un apprenti de 350M qui calcule en 1,5 ms sur le GPU devient deux fois
plus lent sur l'ANE, et I4 est morte quels que soient ses autres mérites. Si un appel coûte 0,2 ms, elle vit.

**La référence est déjà là, et ne coûte rien à relever** : le moteur fait tourner l'apprenti sur le GPU
depuis la 8.3.0, et `tests/apprenti_runtime` mesure un duo hors du moteur. Le temps d'un pas d'apprenti sur
le GPU se relève donc **avant** d'installer quoi que ce soit, et c'est lui qui fixe le seuil à battre.

**Le critère, posé d'avance — et il n'est pas celui qu'on croit.** Il serait faux d'écarter I4 dès que l'ANE
est plus lent que le GPU : l'intérêt d'I4 n'est pas que l'apprenti aille plus vite, c'est qu'il **libère le
GPU** pour le gros modèle, qui est le poste lourd. Un apprenti plus lent peut donc rendre l'ensemble plus
rapide. Le bon critère est un bilan :

> I4 vit si le surcoût du pas d'apprenti sur l'ANE reste **inférieur** à ce que le gros modèle gagne en
> ayant le GPU pour lui seul.

Ce que le gros modèle gagne se borne d'avance par ce que l'apprenti lui prend aujourd'hui : c'est mesurable
sans ANE, en comparant une vérification avec et sans brouillons sur le même GPU. **Si le surcoût ANE dépasse
cette borne, I4 est écartée comme I1, avec son chiffre.**

## Le préalable à trancher, et comment je le tranche

Core ML ne sait charger qu'un `.mlpackage` ou un `.mlmodelc`. `coremlcompiler` (Xcode) compile le second
depuis le premier, mais **rien sur la machine ne produit le premier** : c'est le travail de `coremltools`,
une bibliothèque Python.

Or la règle du dépôt est « tout en C++ » : aucun outil neuf ne s'écrit en Python. Deux issues :

| Issue | Pour | Contre |
|---|---|---|
| **A. `coremltools` comme juge extérieur**, au même titre que PyTorch et MLX | conforme à l'exception déjà nommée dans CLAUDE.md (« les juges, puisque PyTorch et MLX ne se pilotent qu'en Python ») ; l'étape 0 coûte une demi-journée au lieu d'une semaine | un venv de plus ; ne servirait qu'à la mesure, pas au produit |
| B. Écrire l'export Core ML en C++ ou en Swift dans Gulliver | pas de dépendance ; c'est ce qu'il faudrait de toute façon si I4 vit | écrire un sérialiseur protobuf pour un format non documenté **avant** de savoir si l'idée tient : exactement l'erreur que les mesures 80 et 86 ont coûté cher |

**Tranché : A pour l'étape 0, B si et seulement si l'étape 0 est favorable.** Raison : `coremltools` n'entre
pas dans Gulliver, il ne sert qu'à fabriquer l'objet de mesure — c'est le statut exact de
`tools/justesse_reference.py` (PyTorch) et de `tools/perplexity_mlx.py` (MLX), que CLAUDE.md autorise
nommément. Et la leçon la plus chère de ce mois est qu'il ne faut pas écrire le chantier avant de savoir ce
qui le borne.

## Les étapes, dans l'ordre

0. **Le préalable, vérifié avant d'installer quoi que ce soit** : l'ANE est-il adressable depuis ce Mac et
   cette version de macOS ? Relever ce que le système en dit (`MLComputeUnits`, présence du service ANE),
   et vérifier qu'un modèle Core ML du système s'exécute dessus. Si l'ANE n'est pas adressable, I4 s'arrête
   sans rien installer. **Vérifiable** : un relevé qui nomme le calculateur réellement employé.
1. **La borne du gain, relevée sans rien installer** : ce que l'apprenti prend au GPU aujourd'hui, par
   `apprenti_runtime` ou `bench_runtime` avec et sans brouillons, mesures alternées. C'est le plafond de
   tout ce qu'I4 peut rapporter, et il peut à lui seul fermer le chantier. **Vérifiable** : deux débits dans
   la même séance, et le temps d'un pas d'apprenti isolé.
2. **L'objet de mesure, le plus petit qui soit honnête** : un venv `build/coreml-venv` avec `coremltools`,
   et un `.mlpackage` d'un réseau de la forme d'un pas d'apprenti. **Pas** le vrai apprenti : une pile de
   produits de matrices aux dimensions de Granite 4.0 350M (largeur 1 024, 32 couches, vocabulaire 100 352),
   un seul token en entrée. Ce qu'on mesure n'est pas seulement la latence d'appel mais le **temps d'un pas
   complet** — latence, lecture des poids et calcul —, parce que c'est lui qui décide ; les poids peuvent
   être quelconques, mais leur **volume** doit être celui du vrai apprenti, puisqu'il faut les lire.
3. **La mesure**, en Swift, dans `macos/ane-sonde/` (dossier neuf, propre au fork, sur le modèle de
   `macos/metal-sonde/`) : charger le `.mlmodelc`, appeler mille fois avec
   `MLComputeUnits.cpuAndNeuralEngine`, puis mille fois avec `.cpuAndGPU`, dans la même séance, en
   alternance, et rendre les médianes et les déciles. **Vérifiable** : deux médianes et le calculateur
   employé, relevés dans la même séance, charge notée.
4. **Trancher**, sur le critère posé plus haut. Favorable → le chantier I4 s'écrit, et son premier pas est
   l'export Core ML en Swift (issue B). Défavorable → I4 est écartée comme I1, avec son chiffre, et la
   feuille de route le dit.
5. **Documents et commit** dans tous les cas : notes pour l'auteur (mesure nouvelle), feuille de route,
   tests de vitesse si un chiffre de vitesse en sort, journal, reprise. Aucune version nouvelle si aucun
   code de Gulliver ne change.

## Ce qui pourrait casser ailleurs, et les pièges connus

- **Rien dans Gulliver** : les étapes 0 à 4 n'écrivent aucune ligne dans `gulliver/`. C'est voulu.
- **Le piège de la sonde** (mesures 80 et 86, deux fois payé) : une sonde doit reproduire **ce qui borne**
  le vrai usage, non seulement sa forme. Ici le régime est « un token, des milliers d'appels d'affilée »,
  pas « un gros lot une fois » : la mesure doit donc appeler en boucle, sans recharger le modèle, et jeter
  les premiers appels (compilation et chargement paresseux).
- **Le piège du calculateur réellement employé** : Core ML choisit seul où il exécute, et retombe
  silencieusement sur le GPU ou le processeur si une opération ne passe pas sur l'ANE. Une mesure qui croit
  mesurer l'ANE et mesure le GPU est pire qu'aucune mesure. **Il faut nommer le calculateur employé**, par
  un relevé du système, et non le déduire du réglage demandé.
- **Le coût en mémoire, à ne pas oublier dans le bilan** : Core ML garde les poids dans son propre format
  compilé, donc un apprenti de 350 M en demi-précision occuperait environ 700 Mo **en plus** de sa copie
  GGUF, et le gros modèle est déjà le gros consommateur de la machine. À porter au débit d'I4, même si
  l'étape 0 est favorable.
- **La quantification contrainte** : l'ANE ne prend pas tous les formats. L'étape 1 s'en tient à la
  demi-précision, qui passe partout ; le format du vrai apprenti (Q8_0) est un problème de l'étape suivante,
  s'il y en a une.
- **Le surveillant** : la sonde ne tourne pas 30 minutes et n'emploie pas plus de deux cœurs ; rien à
  demander.


## Révision après l'étape 0 (2026-12-09) : la borne n'est pas celle que le plan disait

L'étape 0 est **favorable** : l'ANE est présent et adressable sur ce Mac (`AppleH16ANE`, nœuds `ANE0` et
`ane0` dans `ioreg`, framework `ANEClientSignals` du système, macOS 27.2). Rien n'empêche de l'adresser.

**Mais en la faisant, un défaut du plan est apparu, et il touche le critère.** Le plan supposait que
déplacer l'apprenti sur l'ANE libérerait le GPU pour le gros modèle, et que le gain serait ce que le gros
modèle y gagne. C'est faux tel quel : **le décodage spéculatif est séquentiel.** L'apprenti doit avoir fini
ses k brouillons avant que le gros modèle les vérifie, et le gros modèle doit avoir vérifié avant que
l'apprenti reprenne. Déplacer l'apprenti sur un autre calculateur ne recouvre donc **rien** par soi-même :
le temps d'un tour reste `k × t_apprenti + t_vérification`, où que chacun calcule.

Pour qu'I4 rapporte quelque chose, il faut **aussi** que l'apprenti brouillonne **en avance** — qu'il
prépare le tour suivant pendant que le gros modèle vérifie le tour courant, sur une suite encore non
confirmée. C'est ce que le texte d'I4 sous-entend (« brouillonnerait sur l'ANE **pendant que** le modèle
vérifie sur le GPU »), mais c'est un changement de l'algorithme, pas un changement de calculateur : il faut
jeter le brouillon d'avance quand la vérification rejette un token.

**Donc la borne du gain est la part du temps d'un tour que l'apprenti consomme**, et rien de plus. Si
l'apprenti pèse 30 % du tour, un recouvrement parfait — gratuit, sans latence ANE, sans brouillon jeté —
rendrait au mieux 30 %. Et le vrai gain sera plus bas de trois façons : la latence de l'ANE s'ajoute, les
brouillons d'avance faits pour rien sont perdus, et l'ANE est probablement plus lent que le GPU sur ce
calcul.

**Nouveau critère, qui remplace celui du plan** :

> I4 vit si la part du temps d'un tour consommée par l'apprenti est assez grande pour qu'il en reste
> quelque chose après avoir payé la latence de l'ANE et les brouillons jetés.

**C'est cette part qu'il faut mesurer d'abord, et elle se mesure sans ANE, sans Core ML et sans rien
installer.** Elle devient l'étape 1, et elle peut fermer le chantier à elle seule — comme la borne de 5 à
20 % a fermé I1.
