# Plan — valider le chantier X9 par un entraînement complet

> Écrit le 2026-12-08 vers 1 h 20, avant de lancer quoi que ce soit. Relu trois fois ; ce que chaque passe a
> changé est dit à la fin. Aucune ligne de code n'est prévue : c'est une **vérification**, et son plan sert à
> ne pas la rendre vaine.

## Pourquoi maintenant

Le chantier X9 a onze étapes faites et annonce **×2,82** (548,25 → 1 545 tokens/s). Mais son deuxième critère
vérifiable, dans la feuille de route, n'est **pas atteint** :

> « gradients identiques au chemin processeur dans une tolérance écrite noir sur blanc ; **un entraînement
> complet refait l'élève 2 avec le même accord à peu de chose près** ; vitesse mesurée en alternance »

Ce qui a été vérifié jusqu'ici, à chaque étape, ce sont les **dix premiers pas**, identiques chiffre pour
chiffre. Dix pas sur 1 140. Or l'entraînement est un système qui **accumule** : une différence au dernier bit
du pas 11 se propage, et rien ne dit qu'elle reste invisible 1 129 pas plus loin. Tant que ce passage complet
n'est pas fait, le ×2,82 est un gain mesuré sur un calcul dont on n'a pas prouvé qu'il mène au même modèle.

C'est donc le bon moment : la machine est calme (charge 1,16), il est 1 h du matin, les agents de la semaine
ont fini (lundi 7 décembre, 9 h), et l'humain dort.

## Le juge, et il est meilleur que le critère

`build/atelier/eleve4.log` garde la trace **complète** de l'entraînement de référence, fait le 2026-12-06 par
le binaire 8.6.0 — c'est-à-dire **avant** les étapes 4, 4bis, 4ter, 7, 8, 10 et 11 du chantier. Elle donne, à
chacun des 1 140 pas, la **perte**, l'**accord** et la **norme du gradient** à quatre décimales, plus douze
validations intermédiaires et la validation finale :

```
epoch 1 step 10/570: loss 1.7901, agreement 60.80 %, gradient norm 7.836, rate 1.67e-05, 551 tokens/s
after: validation (239 lessons) loss 1.4014, agreement 66.22 %
```

Le critère de la feuille de route demande « le même accord à peu de chose près ». La trace permet beaucoup
mieux : **les 1 140 lignes comparées une à une**. Je prends le critère fort et je dirai où il tient.

## La commande, reconstituée et non devinée

L'élève 4 vient de `atelier_eleve instruire`, 2 époques, pas 5·10⁻⁵, lots de 16, λ = 1,0
(`logs/nuit-2026-12-06.md`, § 5), sur l'apprenti Granite 4.0 350M Q8_0 et le corpus des **4 788 leçons avec
distributions**. Le corpus est `lecons-dist-mixtes.bin` : 222 964 580 octets = 173 099 120 + 49 865 460,
soit exactement `lecons-dist.bin` suivi de `lecons-dist-raisonnees.bin`, et ses journaux de dictée donnent
3 830 + 958 = **4 788** leçons, le nombre que la première ligne de `eleve4.log` annonce.

```
nice -n 10 build/macos-gulliver/bin/atelier_eleve instruire \
  build/apprentis/granite-4.0-350m-Q8_0.gguf \
  build/atelier/lecons-dist-mixtes.bin \
  build/atelier/granite-4.0-350m-eleve5-pipeline.gguf \
  2 5e-5 16 1.0
```

**`nice -n 10`** comme pour l'élève 4 (même raison : si l'humain se lève, son service passe devant).

**Le nom de sortie est neuf, et c'est le point à ne pas rater** : `-eleve5-pipeline.gguf`. Écrire sur
`granite-4.0-350m-eleve4.gguf` détruirait le modèle que l'humain doit encore installer (sujet 3.2), et avec lui
le seul exemplaire du résultat de référence. Les élèves 1 à 4 restent intacts.

## Les critères, du plus fort au plus faible

| # | Ce qui est comparé | Verdict |
|---|---|---|
| 1 | les **1 140 lignes de pas** (perte, accord, norme), et les 12 validations intermédiaires | **identique mot pour mot** → la justesse du chantier est prouvée sur un entraînement entier, pas sur dix pas |
| 2 | la validation finale : `loss 1.4014, agreement 66.22 %` | identique → le critère de la feuille de route est atteint |
| 3 | les octets du GGUF produit | identiques → le plus fort possible ; **une différence ici n'est pas un échec en soi** (voir ci-dessous) |
| 4 | le temps mural et les tokens/s affichés | **n'établit rien à lui seul** (voir « ce que le temps ne prouve pas ») |

**Si le critère 1 échoue**, le premier suspect est nommé d'avance : l'étape 4ter a remplacé la somme
séquentielle de la norme des gradients par une somme **par blocs de taille fixe**. Une somme réassociée ne rend
pas le même dernier bit, et cette norme sert à **écrêter** les gradients : un dernier bit différent peut donc
changer la trajectoire. Le témoin existe déjà dans le binaire — `ATELIER_NORME_SEQ=1` — et c'est par lui que
je trancherais : si la trajectoire redevient identique avec le témoin, la cause est là, elle est connue, et
elle est le prix assumé des +2,8 % ; sinon il faut chercher ailleurs, et je le dirai sans l'habiller.

**Ce que le temps ne prouve pas.** Ce passage ne mesure pas le ×2,82 : il tourne une seule fois, sans
alternance, sur une machine dont la charge n'est pas celle du dimanche après-midi où l'élève 4 a été fait. Le
×2,82 a été établi ailleurs, par quatre tours alternés dans la même séance. Je relèverai le temps mural comme
un **ordre de grandeur cohérent ou non**, jamais comme une mesure.

## Pendant que ça tourne

Rien qui prenne du processeur ou du GPU. Surtout **pas** le test de la page (Chrome, un modèle chargé) : il
fausserait l'entraînement et serait lui-même faussé. Donc : écriture de documents seulement. Le sujet 1.11
(l'étape instable du test de la page) sera traité **après**, parce que sa vérification demande la machine.

## Ce qui pourrait casser ailleurs

| Risque | Ce que j'en fais |
|---|---|
| **Écraser l'élève 4** | nom de sortie neuf, vérifié avant lancement |
| **Le surveillant arrête l'entraînement** | il ne peut pas : `build/macos-gulliver/bin` est dans sa liste épargnée (`surveillant.h`). En revanche il **enverra peut-être un mail** à l'humain si le Mac reste « en souci » 30 min — informatif, et c'est le fonctionnement qu'il a demandé |
| **Le service de l'humain devient poussif** | `nice -n 10`, et il dort |
| **La session est coupée avant la fin** | l'entraînement tourne en arrière-plan avec sa sortie dans un fichier (`build/atelier/eleve5-pipeline.log`) : il survit, et la comparaison se refait à partir du fichier |
| **Les leçons ou l'apprenti ont changé depuis** | dates vérifiées avant lancement : `lecons-dist-mixtes.bin` du 6 à 9 h 51, l'apprenti du 4 à 5 h 49, tous deux antérieurs à l'élève 4 (6 à 13 h 45) |

## Ensuite

Selon le résultat : entrée au journal, à la reprise, et dans la feuille de route (critère 2 du chantier 2
atteint ou non), sujet 1.1 mis à jour (« validation encore à faire » barrée ou précisée). Pas d'incrément de
version : rien du programme ne change. Puis le sujet **1.11**, qui demande la machine.

---

## Les trois relectures

**Première passe — retirer.** Le premier jet prévoyait de comparer aussi les tokens/s de chaque pas à ceux de
`eleve4.log`, et d'en tirer un rapport. **Retiré** : ce serait un rapport entre deux séances différentes, et
c'est exactement l'erreur que la règle de mesure du projet interdit. Le temps est relevé, il n'est pas
interprété. **Retiré aussi** : l'idée de lancer en parallèle le témoin `ATELIER_PIPELINE=0` pour comparer les
deux dans la même séance — deux entraînements concurrents se voleraient la machine et aucun des deux ne
vaudrait rien.

**Deuxième passe — ajouter.** Trois manques. (1) **Le nom de sortie** : le premier jet reprenait
`granite-4.0-350m-eleve4.gguf`, ce qui aurait détruit le modèle que l'humain doit installer **et** la
référence. C'est le défaut le plus grave que ces relectures ont attrapé. (2) **Le suspect nommé d'avance**
(l'étape 4ter et son témoin `ATELIER_NORME_SEQ`) : sans lui, un échec du critère 1 aurait lancé une enquête à
l'aveugle à 2 h du matin. (3) **La vérification des dates** du corpus et de l'apprenti : comparer une
trajectoire à une référence suppose les mêmes entrées, et cela se constate au lieu de se supposer.

**Troisième passe — changer.** Deux choses mal posées. (1) Le plan faisait du GGUF identique au bit le critère
de réussite ; **changé** : le critère de la feuille de route est l'accord, et une différence d'octets due à une
réassociation **connue et assumée** (la norme par blocs) ne serait pas un échec du chantier mais un fait à
écrire. L'ordre des critères va donc du plus fort au plus faible, avec ce que chacun autorise à conclure.
(2) Le plan ne disait pas quoi faire **pendant** les 45 minutes ; il interdit maintenant explicitement le test
de la page, qui était précisément ce que j'allais enchaîner — il aurait faussé les deux.
