# Plan — la fuite de mémoire du chemin Metal (2026-12-08)

## Ce qu'on a trouvé, et comment

Trois entraînements complets de l'élève sur le chemin GPU sont morts d'un `SIGKILL` sans trace : le premier au
pas 550, les deux autres juste après le pas 570, avant la validation finale. Aucun rapport de plantage, aucune
entrée du surveillant, et `build/macos-gulliver/bin` figure dans sa liste d'épargnés : ce n'était donc pas lui.

Le relevé de la mémoire prise par le processus, pendant un entraînement court (`ATELIER_PAS=40`), tranche :

| pas | mémoire résidente |
|---|---|
| 1 | 11 915 Mo |
| 6 | 12 927 Mo |
| 14 | 14 880 Mo |
| 24 | 16 064 Mo |

Entre 65 et 180 Mo par pas, sans jamais redescendre. Sur les 570 pas de l'entraînement complet, cela dépasse les
64 Go du Mac mini vers le pas 500 : le noyau tue alors le plus gros consommateur (c'est `jetsam`, qui frappe sans
rapport de plantage, ce qui explique les trois morts muettes).

## La cause

`gulliver/engine/metal_device.swift` est appelé depuis du C++ par des fonctions `@_cdecl`. Les objets de Metal et
de MPS sont des objets Objective-C, et leurs fabriques les rendent *autoreleased* : relâchés non pas tout de
suite, mais au prochain vidage du **pool d'autorelease** du fil. Une application avec une boucle d'événements en
vide un à chaque tour ; un programme en ligne de commande qui part d'un `main()` C++ n'en ouvre **jamais**. Les
objets s'y empilent donc jusqu'à la fin du programme.

C'est une corbeille sans ramassage : chaque objet y est jeté avec l'étiquette « à vider plus tard », et le
« plus tard » n'arrive pas.

Les fabriques en cause, toutes sur le chemin chaud :

- `gulliverMtlGemm` : trois `MPSMatrixDescriptor`, trois `MPSMatrix` et un `MPSMatrixMultiplication` **par
  produit de matrices** — des dizaines par pas ;
- `gulliverMtlFlush` et le constructeur de `MetalCommands` : un `MTLCommandBuffer` et un
  `MTLComputeCommandEncoder` par envoi, et un tampon de commandes retient tout ce qu'on y a encodé ;
- `gulliverMtlUse` : un encodeur de plus quand il n'y en a pas d'ouvert.

Ce n'est **pas** `MetalCommands.sent` : `attendre_gpu()` fait `cmd_.reset()` à chaque attente, donc l'objet et sa
liste meurent à chaque passe. La piste a été vérifiée et écartée.

**Le moteur de Gulliver passe par le même code.** La fuite n'est donc pas propre à l'atelier : toute lecture ou
écriture sur le GPU la subit, et un service qui tourne des heures grossit sans fin. C'est à vérifier dans le même
chantier, et c'est la raison de corriger `metal_device.swift` plutôt que l'atelier.

## Le changement

Un seul fichier : `gulliver/engine/metal_device.swift`. Encadrer d'un `autoreleasepool { }` le corps des
fonctions `@_cdecl` qui fabriquent un objet Objective-C, et **seulement** celles-là :

| fonction | ce qu'elle fabrique | combien d'appels |
|---|---|---|
| `gulliverMtlBegin` | `MetalCommands` → tampon + encodeur | une par passe |
| `gulliverMtlUse` | un encodeur, si aucun n'est ouvert | la plus appelée : n'encadrer que la création |
| `gulliverMtlGemm` | 3 descripteurs, 3 matrices, 1 produit | des dizaines par pas |
| `gulliverMtlFlush` | tampon + encodeur | une par envoi |
| `gulliverMtlFinish` | rien, mais c'est le bon endroit pour vider | une par attente |
| `gulliverMtlAllocate`, `gulliverMtlWrap` | un `MTLBuffer` | rares, mais même défaut |

Laisser `gulliverMtlBind`, `gulliverMtlArgs`, `gulliverMtlGroups`, `gulliverMtlGrid` et `gulliverMtlClose` tels
quels : ils n'appellent que des méthodes sur un encodeur déjà là, ne fabriquent rien, et sont les plus appelées de
toutes — leur ajouter un pool coûterait sans rien rendre.

**Pourquoi vider le pool ne détruit pas ce qu'on garde** : un objet qu'on range dans une propriété Swift est
retenu par ARC en plus du pool. Le vidage ne fait tomber que la référence du pool. `autoreleasepool { }` rend la
valeur de son corps, et Swift la retient avant le vidage : le motif est sûr.

## L'ordre des étapes, et ce qui se vérifie à chacune

1. **Garder la preuve d'avant.** L'entraînement court de 40 pas est lancé : son journal
   (`fuite-train.log`) et son relevé (`fuite-rss.log`) sont la référence, sur la justesse comme sur la mémoire.
2. **Écrire le changement** dans `metal_device.swift`.
3. **Recompiler** : `cmake --build build/macos-gulliver -- -k 0` finit sans erreur.
4. **Mémoire, après.** Le même entraînement de 40 pas : la mémoire résidente doit rester **plate** (quelques
   dizaines de Mo de variation, pas une pente). C'est le critère principal.
5. **Justesse, après.** Les 40 pas doivent afficher **exactement** les mêmes perte, accord et norme qu'avant : un
   pool d'autorelease ne change aucun calcul. Un seul chiffre différent voudrait dire qu'on a touché autre chose
   que la durée de vie des objets. Comparaison par `diff` des deux journaux, lignes de pas seulement.
6. **Vitesse.** Les tokens/s des deux journaux, comparés : un pool par produit coûte quelques dizaines de
   nanosecondes, donc rien de mesurable est attendu. Une baisse franche se mesurerait en alternance avant de
   garder le changement.
7. **Le moteur.** Relever la mémoire d'une perplexité sur le GPU, avant et après : si elle était en pente et
   devient plate, la fuite du service est corrigée du même coup, et c'est à dire. Justesse : la perplexité doit
   être au même chiffre.
8. **L'entraînement complet**, enfin : les 570 pas plus la validation finale, pour obtenir le chiffre qui manque
   depuis trois passages (`after: validation (239 lessons)`), à comparer à la référence 1,4014 / 66,22 %.
9. **Les documents** : le journal, la reprise, les notes pour l'auteur (une entrée pour cette fuite), le tableau
   des différences, les notes de version, et la version incrémentée (`bump_version patch` : c'est une correction).

## Ce qui pourrait casser ailleurs

- **Un objet relâché trop tôt.** Le risque du motif : vider le pool pendant qu'un objet lui sert encore. Dans
  `gulliverMtlGemm`, `mm.encode(...)` encode tout de suite et Metal retient ce dont il a besoin ; les matrices ne
  servent plus au retour. Si ce raisonnement était faux, le GPU rendrait des résultats faux ou planterait : les
  étapes 5 et 7 le verraient.
- **Le relevé par noyau** (`GULLIVER_GPU_PROFILE`) et `gpu_milliseconds()` lisent `cmds.sent` et
  `cmds.buffer` après coup. On ne vide pas `sent` : rien ne change pour eux. À vérifier quand même par
  `ATELIER_PROFIL=1` sur quelques pas.
- **Le reste du moteur** passe par ce fichier : tout changement y touche la lecture, l'écriture, l'embedding et
  l'anonymisation. Le test complet de Gulliver les couvre, et il est à lancer avant le commit.

---

## Première relecture

- **Retiré** : une étape « chercher d'autres fuites dans le dépôt », qui aurait élargi le sujet sans raison ; la
  fuite trouvée suffit à expliquer les trois morts, et le reste se verra au relevé du moteur (étape 7).
- **Ajouté** : l'étape 5, la comparaison chiffre à chiffre des 40 pas. C'est le garde-fou le plus fort du
  changement et le premier jet l'avait oublié : il ne parlait que de mémoire et de vitesse. Un correctif de
  mémoire qui changerait un résultat serait un correctif raté.
- **Ajouté** : la raison de ne pas toucher `gulliverMtlBind` et ses voisines. Sans elle, une relecture future
  « compléterait » le changement en les encadrant aussi, et paierait un pool sur le chemin le plus chaud du
  moteur.
- **Changé** : l'ordre. Le premier jet relançait l'entraînement complet avant de regarder le moteur ; or
  l'entraînement dure quarante minutes et le relevé du moteur deux. On vérifie d'abord ce qui est court.

## Deuxième relecture

- **Ajouté** : la vérification que ce n'est pas `sent` qui fuit, et pourquoi (`cmd_.reset()`). Le premier jet
  donnait la conclusion sans la piste écartée ; or c'était la piste la plus naturelle, et quelqu'un qui relit le
  code la reprendrait du début.
- **Ajouté** : l'étape 1, garder le journal d'avant. Sans elle, l'étape 5 n'aurait rien à comparer, et il
  faudrait refaire quarante pas sur l'ancien binaire — qui n'existerait plus.
- **Changé** : « la mémoire doit rester plate » est devenu chiffré (« quelques dizaines de Mo de variation, pas
  une pente »). Un critère qu'on ne peut pas trancher d'un coup d'œil n'est pas un critère ; la mémoire d'un
  processus bouge toujours un peu, et il faut dire d'avance ce qu'on accepte.
- **Retiré** : « corriger aussi l'atelier au cas où », reste du premier jet. Le défaut est dans un seul fichier ;
  le corriger à deux endroits aurait masqué lequel des deux agissait.

## Troisième relecture

- **Ajouté** : le fait que le moteur subit la même fuite, en tête du plan et non en dernière étape. Ce n'est pas
  un effet de bord agréable : c'est peut-être le vrai sujet. Un service de chat qui grossit de 100 Mo par
  conversation finirait tué comme l'entraîneur, et personne ne l'a mesuré jusqu'ici.
- **Changé** : l'image du pool d'autorelease. Le premier jet disait « une pile d'objets à relâcher », ce qui ne
  dit rien à qui ne connaît pas Objective-C ; la corbeille qu'on ne vide jamais se comprend sans le mot
  « référence ».
- **Ajouté** : la raison d'être de l'étape 9, la version incrémentée en `patch`. Une fuite qui tue le programme
  au bout de quarante minutes est une correction, pas une fonction nouvelle, même si elle change beaucoup pour
  l'usage.
- **Retiré** : deux phrases qui annonçaient le gain avant de l'avoir mesuré (« l'entraînement tiendra donc dans
  12 Go »). On ne l'écrit qu'après l'étape 4.
