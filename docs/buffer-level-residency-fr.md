# Gestion de la résidence au niveau du tampon pour l'extension de la mémoire GPU

> Traduction française du rapport de l'auteur d'origine ([version originale en anglais, PDF](buffer-level-residency.pdf)). En cas de doute, l'original fait foi.

*Faire défiler un réseau à travers un périphérique qui ne peut pas le contenir, sans le dire au réseau*

**Aldric Pierrain**
*Cydral Technology, Paris, France*

8 septembre 2026

## Résumé

L'entraînement et l'inférence des réseaux de neurones modernes sont limités moins par le calcul que par la capacité d'un accélérateur unique. Une décennie de travaux y a répondu en gérant la résidence des tenseurs (tensor residency) à l'intérieur de l'exécuteur du framework, là où le graphe de flot de données (dataflow graph) fournit gratuitement l'identité des tenseurs, leur durée de vie (liveness) et l'intention de lecture ou d'écriture. Nous nous demandons ce qui reste possible un niveau plus bas, à l'intérieur de l'objet tampon (buffer) lui-même, où aucune de ces informations n'existe. Nous décrivons un gestionnaire de résidence qui fait circuler des blocs entre la mémoire du périphérique, la mémoire hôte épinglée (pinned) et un stockage projeté en mémoire (memory-mapped), sous un budget, guidé uniquement par la suite des accès que l'exécution révèle d'elle-même, et qui reconstruit le bit de modification (dirty bit) manquant en calculant une empreinte (fingerprint) de chaque bloc sur le périphérique plutôt qu'en le faisant transiter par le lien pour savoir s'il a changé. Le mécanisme ne demande aucune modification d'aucun réseau, d'aucune couche ni d'aucune boucle d'entraînement ; c'est une option d'exécution, et lorsqu'elle est désactivée, le chemin de l'accesseur coûte un seul branchement prédit. Nous présentons des mesures d'une implémentation au sein d'une bibliothèque C++ d'apprentissage profond, où il coûte 1,4 fois le cas résident en entraînement et 2,7 fois en inférence, avec un budget bien inférieur à l'ensemble de travail (working set), et nous décrivons deux défauts de cette bibliothèque que l'instrumentation construite pour ce travail a mis au jour. La résidence au niveau du tampon (buffer-level residency) prolonge la vie utile des accélérateurs que la plupart des praticiens possèdent déjà ; le matériel à mémoire unifiée (unified memory) répond à la même pénurie en la supprimant, et lorsque ce matériel est disponible, c'est la meilleure réponse.

**Mots-clés :** *gestion de la mémoire GPU, surallocation de la mémoire (memory oversubscription), déchargement de tenseurs (tensor offloading), préchargement (prefetching), prédiction des motifs d'accès, systèmes d'apprentissage profond, calcul frugal*

## 1. Introduction

La mémoire d'un accélérateur unique est devenue la contrainte déterminante de ce qu'un praticien peut entraîner. Un modèle dont les poids tiennent largement peut encore échouer dès que la fenêtre de contexte est élargie ou que le lot (batch) est agrandi, car les gradients, les états de l'optimiseur et les activations croissent avec ces choix, alors que la carte, elle, ne grandit pas. L'écart est le plus grand précisément là où il compte le plus pour l'accessibilité : sur les périphériques de huit à douze gigaoctets qui équipent les ordinateurs portables et les stations de travail d'entrée de gamme, c'est-à-dire ce que la plupart des gens possèdent réellement.

La réponse établie consiste à gérer la résidence : ne garder en mémoire du périphérique que ce qu'un noyau (kernel) s'apprête à lire, et conserver le reste ailleurs. Dix ans de travaux sur les systèmes ont affiné cette approche, et ils l'ont fait de manière constante à un seul niveau de la pile, à l'intérieur de l'exécuteur du framework, là où le graphe de flot de données est disponible. Ce placement est naturel et il est fécond, car le graphe répond gratuitement aux trois questions dont une politique de résidence a besoin : de quel tenseur s'agit-il, quand sera-t-il utilisé la prochaine fois, et cette prochaine utilisation le lira-t-elle ou l'écrira-t-elle.

Cet article pose une autre question. Que peut faire un gestionnaire de résidence s'il se situe sous le graphe, à l'intérieur de l'objet tampon que tout tenseur possède en définitive, là où aucune de ces trois réponses n'est disponible ? Le mécanisme construit pour y répondre s'appelle V²RAM, pour mémoire vidéo virtualisée en logiciel (video memory virtualised in software). La motivation est pratique. Un gestionnaire à ce niveau est indifférent au framework qui se trouve au-dessus. Il fonctionne aussi bien pour l'entraînement que pour l'inférence, pour toute topologie, et pour du code que les auteurs du framework n'avaient jamais prévu, parce qu'il n'apprend jamais ce que tout cela signifie. Le prix à payer est qu'il doit retrouver, à l'exécution et par la seule observation, des informations qu'un gestionnaire au niveau du graphe reçoit tout simplement.

Nous apportons trois contributions. Premièrement, nous montrons que les deux premières questions, l'identité et la prochaine utilisation, peuvent recevoir une réponse par l'observation de la suite des accès, et que la régularité d'un réseau rend cela assez fiable pour piloter à la fois le préchargement et une politique de remplacement optimale, tandis que son absence est détectable et dégrade le fonctionnement sans danger. Deuxièmement, nous montrons que la troisième question, lecture ou écriture, admet une réponse dont les gestionnaires au niveau du graphe n'ont jamais eu besoin et qui est peu coûteuse pour une raison propre aux accélérateurs : lire un bloc là où il se trouve déjà coûte une fraction de ce que coûte son déplacement pour savoir ce qu'il contient. Troisièmement, nous présentons des mesures honnêtes, y compris le coût du mécanisme par rapport au cas où il n'est pas nécessaire, et nous décrivons ce que ce travail a révélé sur la bibliothèque hôte elle-même.

## 2. Travaux antérieurs

La gestion de la résidence pour l'apprentissage profond possède une filiation bien définie, et ce travail s'y inscrit.

vDNN [1] a fixé la forme de la solution. Il décharge les cartes d'activation entre couches vers la mémoire hôte pendant la passe avant (forward pass) et les précharge avant que la passe arrière (backward pass) ne les réutilise, au moyen d'un flux (stream) dédié qui alloue de la mémoire hôte épinglée et émet des transferts non bloquants sur PCIe. Les économies rapportées atteignent quatre-vingt-dix pour cent de la mémoire moyenne du périphérique sur des réseaux convolutifs, pour une perte de débit d'environ dix-huit pour cent par rapport à un périphérique hypothétique assez grand pour éviter tout déchargement. Un détail de sa conception est central pour cet article : vDNN peut faire se chevaucher ses transferts sans danger parce que les cartes d'activation sont en lecture seule pendant la passe avant, et il le sait grâce au graphe.

SuperNeurons [4] et moDNN [7] ont affiné la politique, ce dernier déclenchant le déchargement lorsqu'une allocation échoue et notant qu'un bloc déjà déchargé n'a pas besoin d'être réécrit, puisque l'hôte en conserve la copie. SwapAdvisor [3] a planifié l'échange (swapping) par une recherche sur le graphe de flot de données, et des travaux ultérieurs ont automatisé les mêmes décisions au sein d'un framework de production [9]. Ces systèmes partagent la position de vDNN dans la pile et sa dépendance à l'analyse statique.

Capuchin [2] est l'antécédent le plus proche du présent travail et mérite d'être décrit avec précision. Il gère la mémoire par tenseur et non par couche, en combinant éviction, préchargement et recalcul, et sa caractéristique déterminante est que ses décisions proviennent du motif d'accès aux tenseurs suivi à l'exécution. Sa conception repose sur l'observation que ce motif est régulier d'une itération d'entraînement à l'autre, et l'exécution est divisée en une phase mesurée, le premier mini-lot, dont est extraite la suite des accès, et une phase guidée, pilotée par la politique que cette suite a produite. Notre fil d'observation, notre calendrier (schedule) et notre horizon de préchargement relèvent de la même idée. Capuchin est cependant un module interne à un framework et identifie les tenseurs par un identifiant unique fourni par le framework ; il opère au-dessus du niveau qui nous intéresse.

ZeRO-Offload [6] et ZeRO-Infinity [5] traitent la même pénurie du côté de l'entraînement distribué, en répartissant les paramètres, les gradients et les états de l'optimiseur entre le périphérique, l'hôte et un stockage NVMe. La hiérarchie à trois niveaux de ZeRO-Infinity correspond à la nôtre, mais elle est pilotée par un moteur d'entrée-sortie explicite et par des décisions de partitionnement prises en pleine connaissance du modèle.

Deux autres points bornent la nouveauté de tout ce qui se fait dans ce domaine. Un brevet américain délivré [7] couvre des méthodes de fonctionnement d'une unité de traitement graphique pour entraîner un réseau de neurones profond à l'aide de la mémoire locale, y compris l'ordonnancement du déchargement et du préchargement et l'observation qu'un bloc une fois déchargé n'a pas besoin d'être réécrit. Et une prépublication récente sur l'inférence tolérante aux pannes [11] décrit une détection des changements côté périphérique pour la sauvegarde d'état (checkpointing), par comparaison avec une copie fantôme (shadow copy) résidant sur le périphérique, à la bande passante de la HBM, en ne transférant que les pages qui diffèrent, ce qui est le même argument de coût que celui que nous avançons plus loin. Sa copie fantôme double la mémoire du périphérique, ce qui est acceptable pour la sauvegarde d'état et contre-productif pour un système dont le but est de réduire la mémoire du périphérique.

Ce que nous n'avons pas trouvé décrit, c'est un gestionnaire de résidence placé sous le graphe, et la technique que ce placement impose : retrouver le bit de modification par empreinte plutôt que par connaissance ou par copie fantôme. Nous l'énonçons comme une absence dans la littérature que nous avons examinée, non comme une revendication d'antériorité.

| Système | Niveau | Prochaine utilisation tirée de | Intention |
|---|---|---|---|
| vDNN (2016) | graphe | analyse statique | connue |
| SuperNeurons (2018) | graphe | durée de vie (liveness) | connue |
| moDNN (2018) | graphe | calendrier statique | supposée |
| SwapAdvisor (2020) | graphe | recherche sur le graphe | connue |
| Capuchin (2020) | tenseur | trace d'exécution | connue |
| ZeRO-Infinity (2021) | états | plan de partitionnement | connue |
| Ce travail | tampon | trace d'exécution | déduite |

*Tableau 1. Gestionnaires de résidence selon le niveau auquel ils opèrent et l'information disponible à ce niveau.*

## 3. Ce que coûte la position, et ce qu'elle rapporte

Un gestionnaire au niveau du tampon ne peut pas poser les trois questions qu'un gestionnaire au niveau du graphe tient pour acquises. Il voit des allocations, des tailles et des accès, et rien d'autre. La figure 1 met les deux conceptions en regard.

L'identité est la plus facile : un tampon a une adresse et une durée de vie, de sorte qu'un identifiant stable peut lui être attribué à l'allocation et retiré à la destruction. La prochaine utilisation est plus difficile, mais traitable, et la section 4 s'en occupe. L'intention de lecture ou d'écriture est celle qui n'a aucune réponse locale, et la section 5 porte sur ce qu'il faut faire à la place.

Face à ces coûts, la position rapporte trois choses. Le gestionnaire est indifférent à ce qui s'exécute au-dessus de lui, si bien qu'une seule implémentation sert l'entraînement, l'inférence, l'ajustement fin (fine-tuning) et toute topologie, y compris celles écrites après lui. Il ne demande aucune modification, nulle part dans les couches du framework ni dans le code de l'utilisateur, ce qui compte, car la valeur d'un système de mémoire est bornée par la quantité de code disposée à l'adopter. Et il se compose avec le protocole de cohérence propre au framework au lieu de le remplacer, ce qui garde l'argument de correction assez petit pour être vérifié.

[Figure 1 : deux piles côte à côte. À gauche, « Gestionnaires au niveau du graphe » : programme de l'utilisateur ; API de tenseurs du framework ; exécuteur et graphe de flot de données ; « la politique se place ici » : politique de résidence (identité, prochaine utilisation, intention) ; allocateur, pilote CUDA. À droite, « Au niveau du tampon (ce travail) » : programme de l'utilisateur ; API de tenseurs du framework ; exécuteur et graphe de flot de données ; « la politique se place ici » : tampon et gestionnaire (identité et prochaine utilisation seulement) ; allocateur, pilote CUDA. Encadré « Les trois questions dont une politique a besoin » : 1. De quel tenseur s'agit-il ? (attribué à l'allocation) ; 2. Quand sera-t-il utilisé la prochaine fois ? (lu dans la trace) ; 3. L'utilisation écrira-t-elle ? (pas de réponse locale).]

*Figure 1. Là où une politique de résidence est habituellement placée, et là où se trouve celle-ci. La pile de droite n'est pas modifiée au-dessus de l'objet tampon.*

## 4. La résidence à partir d'un calendrier observé

Le gestionnaire place chaque bloc dans l'un de trois niveaux (tiers), présentés à la figure 2. Sur le périphérique, il est lisible par un noyau. Dans le niveau hôte, son tampon sur le périphérique a été libéré et un miroir épinglé le conserve. Dans le niveau de stockage, les deux tampons ont disparu et le contenu réside dans un emplacement (slot) d'un fichier creux (sparse file) projeté en mémoire.

Le stockage mérite un commentaire, car le choix de la projection en mémoire plutôt que d'entrées-sorties explicites est délibéré. Les pages d'une projection font partie du cache de pages (page cache) : tant que la mémoire hôte est disponible, elles restent résidentes et le niveau fonctionne à la vitesse de la mémoire ; quand elle ne l'est plus, le noyau du système les réécrit et les récupère. Le même niveau est donc un cache en mémoire hôte sur une machine qui a de la place, et un débordement sur disque sur une machine qui n'en a pas, sans aucun seuil à choisir. Des tampons explicites ne peuvent pas se comporter ainsi, car la mémoire que le programme détient est une mémoire que le noyau du système n'a pas le droit de récupérer. Une seconde conséquence est qu'un bloc du stockage n'a besoin d'aucune copie pour être lu sur l'hôte : l'accesseur renvoie un pointeur dans la projection, si bien que le chargement d'un modèle écrit directement dans le stockage plutôt que dans des tampons épinglés qu'il faudrait ensuite vider.

Ce qu'une projection ne sait pas faire, c'est bien alimenter un moteur DMA, ses pages étant paginables. Les transferts entre le stockage et le périphérique passent donc par un petit tampon épinglé, par morceaux (chunks), la copie côté hôte d'un morceau chevauchant le transfert du précédent. Ce tampon est la seule allocation épinglée dont la taille ne suit pas celle du modèle.

Un fil d'observation lit une trace des accès sans verrou (lock-free), y cherche une période, et publie un calendrier une fois qu'une période candidate a été confirmée sur deux répétitions complètes (figure 4). Deux détails décident si la recherche trouve quelque chose de réel. Les périodes candidates sont engendrées à partir des écarts entre les répétitions du bloc le plus rare de la fenêtre plutôt que de l'accès le plus récent, car la dernière chose lue avant une frontière de pas est souvent un facteur d'échelle de normalisation que chaque couche lit aussi, dont les écarts sont des espacements de couches et jamais le pas. Et une candidate qui prétend à plus d'un petit nombre d'accès par bloc distinct est rejetée : un pas lit quelques fois chaque tenseur qu'il touche, si bien qu'une période plus longue est une coïncidence que la trace a confirmée par hasard.

Un calendrier publié sert trois buts. Il indique quel bloc arrive, si bien que le fil d'observation peut le faire venir avant son utilisation. Il donne la distance jusqu'à la prochaine utilisation de chaque bloc, ce qui rend possible l'éviction selon la prochaine utilisation la plus lointaine. C'est la politique de remplacement optimale, reconnue comme telle depuis que Belady l'a établie pour la mémoire virtuelle en 1966 [14], et aucun mécanisme dépourvu de prévision ne peut l'implémenter. Enfin, il pilote un horizon plus profond sur lequel les pages du stockage sont signalées à l'avance pour être chargées en mémoire hôte, de sorte que les pages d'un bloc soient résidentes avant que commence le transfert qui les lit.

Lorsqu'aucune période ne se vérifie, le calendrier n'est tout simplement pas publié, l'éviction se replie sur la plus ancienne utilisation (least recent use) et rien n'est préchargé. Ce n'est pas un cas marginal, et nos mesures séparent nettement les cas. Sur un réseau dont la couche feed-forward exécute un nombre de pas qui dépend des données, il n'existe aucune période à trouver, et aucune n'est trouvée : le gestionnaire le signale et se replie. Sur le même réseau, cette couche étant remplacée par une couche fixe, une période de 1400 accès portant sur 285 blocs est identifiée dès les premiers pas et se maintient pour le reste de l'exécution ; le fil d'observation déplace alors un demi-gigaoctet en parallèle du calcul sans en imputer la moindre part au programme. La correction ne dépend jamais de la découverte d'un calendrier ; seule la qualité de la politique en dépend.

Une propriété porte la concurrence de toute la conception : un fil de calcul est le seul acteur à abaisser le niveau d'un bloc, et le fil d'observation ne fait qu'en élever un, et seulement dans la marge que le budget laisse déjà. Un bloc sur le périphérique y reste donc aussi longtemps que le fil qui l'y a placé le regarde, ce qui permet au cas courant de s'exécuter sans prendre de verrou. L'unique exception, la libération de mémoire après une période d'inactivité, est sûre pour la même raison qui la rend utile : rien n'a été accédé, donc aucun noyau n'est en cours.

[Figure 2 : encadré « géré par le sous-système » contenant trois niveaux : PÉRIPHÉRIQUE (lisible par un noyau) en haut, relié par des flèches dans les deux sens à HÔTE (miroir épinglé) et à STOCKAGE (emplacement dans un fichier projeté) ; mention « un niveau détient toujours le contenu courant ». Sous le stockage, encadré « géré par le noyau » : cache de pages, puis disque (la résidence ne nous appartient pas). Légende « Les deux transferts numérotés » : 1. Éviction et restauration, par morceaux, à travers un anneau épinglé dont la taille ne suit pas celle du modèle. 2. Réécriture et récupération, décidées par le système d'exploitation. Le stockage est de la RAM tant qu'il y a de la place pour lui, et du disque quand il n'y en a pas, sans aucun seuil fixé.]

*Figure 2. Les trois niveaux et les invariants qui les relient. Le stockage est une projection en mémoire, si bien que sa résidence en mémoire hôte relève de la décision du noyau du système.*

[Figure 4 : encadré « fil d'observation » contenant trois étapes successives : 1. Trace des accès (anneau sans verrou) ; 2. Recherche de période (ancrée sur le bloc le plus rare) ; 3. Vérification (deux répétitions complètes). Il en sort « Calendrier publié (cycle et positions) », qui alimente deux branches : « Éviction selon la prochaine utilisation la plus lointaine » et « Préchargement, et préchauffage des pages du stockage ». Mention « Quand aucune période ne se vérifie : rien n'est publié, l'éviction se replie sur la plus ancienne utilisation et rien n'est préchargé. Jamais d'erreur. »]

*Figure 4. Le fil d'observation. Un calendrier n'est publié qu'après la confirmation d'une période candidate sur deux répétitions.*

## 5. Reconstruire le bit de modification

L'accesseur qui fournit un pointeur vers le périphérique ne peut pas savoir si l'appelant lira ou écrira à travers lui. Le caractère const (const-ness) est un signal faible, et en pratique trompeur : un framework transmet à une couche ses paramètres par un accesseur non const parce que la couche les possède, non parce qu'elle a l'intention de les modifier. Un gestionnaire qui ne dispose pas de meilleure information doit supposer que chaque accès au périphérique est une écriture, et donc que chaque éviction exige de redescendre le bloc au niveau inférieur.

Pour l'inférence, cette hypothèse est presque toujours fausse et presque toujours coûteuse. Les poids d'un modèle sont lus à chaque pas et modifiés à aucun, et pourtant chaque éviction paie un transfert complet sur le lien pour préserver des octets qui n'ont pas changé.

L'autre voie consiste à déterminer plutôt qu'à supposer, et l'argument de coût est propre aux accélérateurs. Lire un bloc là où il se trouve déjà se fait à la bande passante de la mémoire du périphérique, plusieurs centaines de gigaoctets par seconde ; déplacer ce même bloc pour savoir ce qu'il contient se fait à la bande passante du lien, environ un ordre de grandeur de moins. Une empreinte calculée sur le périphérique remplace donc un transfert par une comparaison de seize octets (figure 3).

L'empreinte est une paire d'accumulateurs de soixante-quatre bits calculés sur le bloc lu comme une suite de mots de trente-deux bits. Chaque mot est mélangé avec son propre indice par une fonction de finalisation (finalizer), afin qu'une permutation ne passe pas inaperçue, et les valeurs mélangées sont combinées à la fois par OU exclusif et par addition. Les deux opérations de combinaison sont associatives et commutatives, ce qui permet à la réduction de se dérouler dans l'ordre que l'ordonnanceur choisit entre les fils et les blocs ; en utiliser deux ne coûte rien et fait se comporter la paire comme une valeur de cent vingt-huit bits. La réduction entre blocs est achevée sur l'hôte à partir de résultats partiels, puisque la synchronisation intra-bloc ordonne les fils au sein d'un même bloc et rien au-delà.

Deux blocs de contenus différents entrent donc en collision avec une probabilité de l'ordre de `2^-128`, ce qui est inférieur de nombreux ordres de grandeur à la probabilité d'une erreur mémoire non détectée sur les mêmes données. Nous avons validé la construction sur les propriétés dont dépend le chemin d'éviction : des données identiques donnent une empreinte identique, une modification d'une unité de dernière position (one unit in the last place, ULP) sur un seul mot est détectée, deux mille inversions d'un seul bit à des positions aléatoires sont toutes détectées, une transposition de deux mots est détectée, et aucune collision ne s'est produite sur douze millions et demi de paires de blocs distincts. Douze géométries de grille, réduites dans un ordre mélangé, ont toutes concordé avec une référence séquentielle.

Le seuil en dessous duquel le calcul d'empreinte cesse d'être rentable ne peut pas être choisi à l'avance. Une empreinte coûte un lancement de noyau, le même montant fixe quel que soit le contenu du bloc, tandis que le déplacement du bloc coûte sa taille divisée par le débit du lien ; les deux se croisent à l'équivalent d'un lancement en bande passante, une quantité qui dépend du périphérique, du pilote et de l'emplacement du stockage. Nous l'avons fixé à quatre mégaoctets lors d'une première tentative et avons doublé le trafic d'une exécution ; le gestionnaire mesure désormais les deux termes et en déduit le seuil, qui converge entre 634 et 654 kilooctets sur trois exécutions indépendantes sur notre machine de test, et se stabilise à quelques pour cent près de cette valeur sur toutes les configurations que nous avons mesurées ensuite.

[Figure 3 : diagramme du chemin d'éviction. « Victime choisie (prochaine utilisation la plus lointaine) » mène au losange « La copie sur le périphérique a-t-elle changé ? (pas de réponse locale sous le graphe) ». Encadré « l'enquête » : « Calculer l'empreinte du bloc là où il se trouve déjà ». Deux issues : « identique » mène à « Abandonner le tampon (aucun transfert, aucune écriture) » ; « différente » mène à « Redescendre et écrire (enregistrer l'empreinte) ». Encadré « Là où l'enquête cesse d'être rentable » : un lancement de noyau, quel que soit le contenu du bloc, contre sa taille divisée par le débit du lien. « Le point de croisement est mesuré pendant l'exécution, non choisi. »]

*Figure 3. Le chemin d'éviction. La question de la deuxième case n'a pas de réponse locale sous le graphe de flot de données.*

## 6. Implémentation et évaluation

V²RAM a été implémenté au sein de Dlib [13], une bibliothèque C++ d'apprentissage automatique dont le module d'apprentissage profond fait passer toute allocation sur le périphérique par une unique classe de tampon. Cette bibliothèque est ici un moyen plutôt qu'une fin : ce qu'elle fournit est un cadre réaliste pour mesurer si un tel mécanisme peut être ajouté à une pile existante sans la perturber, et comment il se comporte sur de vraies charges d'entraînement et d'inférence. L'implémentation touche la classe de tampon, l'allocateur et un nouveau gestionnaire ; aucune couche, aucune définition de réseau ni aucune boucle d'entraînement n'a été modifiée.

Lorsque le mécanisme n'est pas activé, chaque accesseur effectue un seul test sur un pointeur nul. Mesuré sur quatre cent mille appels d'accesseur, cela coûte 1,47 nanoseconde par appel, soit le coût d'un branchement prédit, et le comportement de la bibliothèque est inchangé.

Toutes les mesures ci-dessous ont été prises sur un périphérique de classe portable doté de douze gigaoctets de mémoire, relié par PCIe, avec le stockage placé sur un système de fichiers en mémoire afin que la vitesse du volume sous-jacent n'entre pas dans la comparaison ; chaque configuration a été exécutée trois fois et la médiane est rapportée. Les exécutions où le stockage se trouvait sur un support plus lent étaient dominées par la réécriture (writeback) des exécutions précédentes et sont exclues, puisqu'elles mesurent le volume plutôt que le mécanisme.

Le tableau 2 donne le coût du mécanisme par rapport au maintien de tout en résidence, sur deux modèles. Les chiffres sont le prix de la capacité, non une régression : dans les deux cas, le modèle tient sur le périphérique et le budget a été délibérément fixé en dessous, pour forcer le mécanisme à travailler.

Le tableau 3 décompose un pas. Les transferts sur le chemin critique s'exécutent à un débit proche de ce que fournit le lien, ce qui indique que le coût restant tient aux octets eux-mêmes et non à la manière de les déplacer. Le volume est déjà à son plancher : un ensemble de travail d'environ 200 MiB sous un budget de 128 MiB doit faire entrer au moins 72 MiB par pas, et le chiffre mesuré est de 70.

Le tableau 4 isole l'empreinte. Lorsqu'elle est désactivée, chaque éviction relit son bloc à travers le lien pour préserver un contenu qui, dans une boucle de génération, ne change jamais.

Deux résultats méritent une mention à part, car aucun n'était attendu. Le premier est que le mécanisme coûte moins en entraînement qu'en inférence, 1,4 contre 2,7 fois le cas résident, parce qu'un pas d'entraînement effectue bien plus de calcul par octet déplacé. C'est l'inverse de ce que nous attendions, et cela favorise le cas que l'approche est là pour servir.

Le second est qu'agrandir le budget peut ralentir une exécution d'entraînement. L'augmenter de moitié, tout en élargissant la fenêtre qui protège les blocs récemment touchés, a coûté 1,8 fois le temps et multiplié par trois et demi le trafic revenant du périphérique. Un bloc qui reste résident plus longtemps a plus de chances d'avoir été écrit entre deux évictions, si bien que l'empreinte cesse d'être rentable : la part des évictions qu'elle a réglées est tombée de 43 pour cent à 3. Un cache s'améliore normalement avec sa taille ; un gestionnaire de résidence dont l'économie repose sur la reconnaissance des blocs inchangés, non, et le budget a un optimum plutôt qu'une direction.

| Configuration | Budget | Résident | Avec gestionnaire | Rapport |
|---|---|---|---|---|
| Inférence, ensemble de 200 MiB | 128 MiB | 13,2 ms | 35,2 ms | 2,7x |
| Entraînement, ensemble de 1186 MiB | 128 MiB | 256,6 ms | 353,7 ms | 1,4x |

*Tableau 2. Millisecondes par pas, médiane de trois exécutions, stockage sur un système de fichiers en mémoire. Le budget est délibérément fixé en dessous de l'ensemble de travail.*

| Composante | Part d'un pas |
|---|---|
| Calcul, d'après l'exécution résidente | 37,5 % |
| Attente des transferts, à 7,0 GiB/s | 49,0 % |
| Calcul d'empreinte | 8,0 % |
| Synchronisation du périphérique | 4,1 % |
| Verrous et tenue des comptes | 1,4 % |
| Préchargement, concurrent, non imputé | 0 % |

*Tableau 3. Où passe un pas d'inférence de 35,2 ms. Le préchargement s'exécute sur le fil d'observation et n'est pas imputé au pas.*

| | Empreinte désactivée | Empreinte activée |
|---|---|---|
| Évictions réglées sans transfert | 0 sur 3512 | 1282 sur 3512 |
| Déplacé par exécution | 25 005 MiB | 12 419 MiB |
| Temps par pas | 45,7 ms | 35,2 ms |
| Seuil | non appliqué | 634-654 KiB |

*Tableau 4. Effet de l'empreinte sur l'inférence, même session, même budget. Le seuil est déduit de l'exécution plutôt que choisi.*

## 7. L'instrumentation comme sous-produit

Un gestionnaire de résidence voit chaque accès aux tenseurs qu'effectue un programme, ce qui en fait un instrument autant qu'un mécanisme, et l'instrumentation construite pour le régler s'est révélée capable de répondre à des questions sur la bibliothèque hôte que le profilage au niveau du framework n'avait pas soulevées. Nous en donnons brièvement deux exemples, non parce qu'ils relèvent du système de mémoire, mais parce qu'ils illustrent un usage que nous n'avions pas prévu.

Le décompte, par bloc, des accès côté hôte qui forcent un transfert de retour depuis le périphérique a révélé un aller-retour inutile à l'intérieur d'une opération CUDA élément par élément : des pointeurs hôtes étaient récupérés et jamais lus, vestige d'une implémentation CPU de la même fonction, et l'un d'eux invalidait la copie sur le périphérique, si bien que le noyau suivant renvoyait les mêmes octets. Chaque appel faisait traverser le lien deux fois à sa destination, pour rien.

Le même compteur a désigné une couche de calcul adaptatif [12], qui permet à un réseau d'apprendre combien de pas consacrer à chaque position. Sa logique d'arrêt (halting), une petite mise à jour par position, s'exécutait sur l'hôte, et sa passe arrière y effectuait des boucles élément par élément sur des tenseurs d'état complets. Sur une configuration représentative, cela faisait traverser le lien à 1,41 GiB par pas d'entraînement ; déplacer la logique sur le périphérique a ramené ce volume à 288 octets. L'audit de la couche a aussi révélé une erreur sans rapport avec le placement : un réseau appliqué à plusieurs pas recevait le gradient de paramètres d'un seul pas plutôt que leur somme.

Aucune de ces trouvailles ne concerne l'extension de la mémoire, et toutes deux affectent les exécutions où le mécanisme est désactivé. Ce qu'elles illustrent est un point général : un composant qui doit observer chaque accès pour placer les données peut indiquer, sans coût supplémentaire, où un programme dépense son lien, et il le fait à une granularité plus fine que celle que rapporte un profileur de framework.

| Mesure | Avant | Après |
|---|---|---|
| Accès hôte sur 100 pas | 12 792 | 3 224 |
| Octets par accès | 33 KiB | 3,9 |
| Appels à `host()` dans la couche | 23 | 3 |
| Gradient de transition | dernier pas | somme des pas |

*Tableau 5. Couche de calcul adaptatif, avant et après le déplacement de sa machine à états sur le périphérique. Les accès résiduels correspondent à un compteur de quatre octets lu une fois par pas et par couche, qui constitue la sortie anticipée de la boucle des pas.*

## 8. Ce que le mécanisme rapporte

Les mesures ci-dessus disent ce que coûte l'approche. Ce à quoi elle sert, c'est la capacité, et celle-ci se mesure en demandant quelle taille d'ensemble de travail une carte donnée peut porter. Nous avons entraîné un modèle à attention groupée (grouped-query) de 270 millions de paramètres, avec quatre experts par couche, sur un périphérique de 12288 MiB, en augmentant le lot jusqu'à ce que l'exécution n'aboutisse plus, avec un budget de 8192 MiB confié au gestionnaire.

En l'absence du mécanisme, l'exécution ne démarre pas du tout, quelle que soit la taille du lot. La bibliothèque donne à chaque tenseur un tampon sur le périphérique et une copie épinglée sur l'hôte dès sa construction, de sorte qu'un ensemble de travail de six gigaoctets en demande six sur la carte et six de plus en mémoire hôte, qui ne peuvent jamais être évincés vers le disque ; c'est l'hôte qui s'épuise le premier. Sous le gestionnaire, aucune des deux copies n'est prise tant que rien n'en a besoin.

Avec le mécanisme, l'ensemble de travail croît linéairement avec le lot : 4416 MiB de poids, de gradients et de moments de l'optimiseur qui n'en dépendent pas, et 1637 MiB d'activations par unité de lot. Le plus grand ensemble porté a été de 17506 MiB : 2,14 fois le budget confié au gestionnaire et 1,42 fois la carte sur laquelle il s'exécutait. Le palier suivant a été tué, son ensemble de travail dépassant la mémoire hôte plutôt que celle du périphérique.

Deux chiffres de ce tableau méritent l'attention. L'occupation maximale de la carte diminue quand le lot augmente, de 10748 MiB à 9092, parce qu'un ensemble de travail plus grand laisse moins de place à la réserve de tampons (buffer pool) et que le gestionnaire rend cette place avant d'évincer quoi que ce soit de vivant. Et le plafond n'est pas le périphérique : au lot 16, l'exécution est morte faute de mémoire hôte, ce qui est la limite honnête d'un mécanisme dont les niveaux inférieurs sont l'hôte et un fichier qui s'y trouve.

[Figure 5 : graphique « Ensemble de travail porté, sur une carte de 12 GiB ». En abscisse, la taille du lot (1, 2, 4, 8, 16) ; en ordonnée, de 5 GiB à 20 GiB. La courbe monte d'environ 6 GiB (lot 1) à environ 7,7 GiB (lot 2), 11 GiB (lot 4) et 17,5 GiB (lot 8) ; au lot 16, un point marqué « tué ». Deux lignes horizontales pointillées : « la carte, 12288 MiB » et « budget confié, 8192 MiB ». Notes sous le graphique : « Sans le mécanisme, rien ne s'est exécuté : chaque tenseur prenait un tampon sur le périphérique et une copie épinglée dès sa construction, et l'hôte a lâché le premier, au lot 1. » « Avec lui, 17506 MiB de tenseurs ont été portés sur une carte de 12288 MiB : **2,14 fois le budget confié, 1,42 fois la carte.** »]

*Figure 5. Ensemble de travail porté en fonction de la taille du lot. Le mécanisme maintient un ensemble de travail plus grand que la carte en ne gardant résident que ce qu'un noyau s'apprête à lire.*

| Lot | Ensemble de travail | Maximum sur la carte | Résultat |
|---|---|---|---|
| aucun | 6028 MiB | n'a pas démarré | mémoire hôte épuisée |
| 1 | 6028 MiB | 10748 MiB | exécuté |
| 2 | 7709 MiB | 10170 MiB | exécuté |
| 4 | 10984 MiB | 9568 MiB | exécuté |
| 8 | 17506 MiB | 9178 MiB | exécuté |
| 16 | 30600 est. | 9092 MiB | tué |

*Tableau 6. Un modèle de 270 M de paramètres entraîné sur une carte de 12288 MiB avec un budget de 8192 MiB. La première ligne correspond à la même exécution en l'absence du mécanisme.*

## 9. Limites

V²RAM étend la capacité et n'améliore pas le débit. Sur un modèle qui tient en mémoire, il coûte entre deux et neuf fois le cas résident selon la distance entre le budget et l'ensemble de travail, et ce coût est presque irréductible : les transferts s'exécutent déjà à la vitesse du lien et le volume est proche de son plancher théorique.

La moitié prédictive est inopérante sur les réseaux dont le flot de contrôle dépend de leur entrée, et le modèle de la section précédente en est un : un mélange d'experts (mixture of experts) oriente chaque token vers deux experts sur quatre, si bien que les poids qu'un pas touche sont fonction des données et qu'aucune période n'est à trouver. Une couche dont la profondeur s'adapte à son entrée produit le même effet. Le gestionnaire détecte l'absence, renonce à publier un calendrier et se replie sur la plus ancienne utilisation, si bien que rien ne casse ; mais l'éviction selon la prochaine utilisation la plus lointaine et le préchargement sont tous deux indisponibles précisément là où la capacité compte le plus. C'est une propriété du principe plutôt qu'un défaut de l'implémentation, et la responsabilité va dans le bon sens : une couche qui veut être préchargée doit présenter une suite d'accès stable.

Là où un calendrier est trouvé, il rapporte moins qu'il ne pourrait. Entre cinq et sept pour cent des restaurations ont été anticipées dans nos exécutions d'inférence, avec un horizon délibérément maintenu court. Le préchargeur se dispute le même lien que les transferts que le programme attend, si bien que charger plus loin en avance prendrait de la bande passante à un travail dont on sait déjà qu'il est nécessaire. Où trouver l'équilibre entre les deux est une question que nos mesures posent plutôt qu'elles ne la résolvent.

Le budget ne peut être respecté qu'à concurrence de la taille totale des blocs qui ne sont jamais évincés. Un seuil protège les petits tenseurs, dont le coût de transfert domine l'empreinte mémoire (footprint), et l'abaisser pour récupérer leur place a ralenti une exécution en rendant les activations évinçables.

Un pilote d'affichage qui pagine supprime l'échec net sur lequel le mécanisme compte pour son propre diagnostic. Une allocation au-delà de la mémoire physique est satisfaite en mémoire hôte plutôt que refusée, si bien qu'un budget fixé au-dessus de ce que le périphérique annonce comme libre est silencieusement honoré ailleurs, et l'exécution ne fait que ralentir. Le gestionnaire avertit lorsque le budget dépasse la mémoire libre annoncée au démarrage, ce qui est tout ce qu'il peut faire depuis l'intérieur de l'environnement d'exécution.

Le gestionnaire gouverne un seul périphérique. Les blocs alloués ailleurs sont laissés tels quels. L'activation est une décision unique prise avant qu'aucun tenseur n'existe, et il n'y a aucun moyen de désactiver le mécanisme en cours d'exécution, car cela exigerait de ramener tous les blocs à la fois, ce qui est précisément l'opération dont l'impossibilité justifie l'existence du mécanisme.

Deux leviers que ce travail n'actionne pas méritent d'être distingués, car un seul d'entre eux est fermé à un gestionnaire dans cette position. Le recalcul, que SuperNeurons [4] et Capuchin [2] mettent en balance avec le déplacement d'un tenseur et qu'ils préfèrent souvent, exige de savoir quelle opération a produit ce tenseur. C'est un fait qui relève du graphe, et il n'y a aucun moyen de le retrouver à partir d'une suite d'accès ; il est donc réellement indisponible ici.

La compression, elle, ne l'est pas. Un codec placé entre le tampon du périphérique et l'emplacement du stockage lit des octets et écrit des octets ; il n'a besoin de rien savoir de leur signification, si bien qu'il se loge entièrement à l'intérieur du gestionnaire et ne coûte rien à la transparence. Des travaux antérieurs l'ont appliquée à la parcimonie (sparsity) des activations [8] et aux tenseurs échangés en général [10]. Ce que nos mesures n'établissent pas, c'est qu'elle serait rentable : le taux qu'atteint un codec sans perte sur des tenseurs à virgule flottante est médiocre sauf lorsqu'ils sont creux, ce qui explique pourquoi les travaux cités visaient les activations plutôt que les poids, et un codec doit aller plus vite que le lien qu'il épargne. Une observation rend la question peu coûteuse à trancher. La passe d'empreinte lit déjà chaque octet d'un bloc sur le périphérique, à la bande passante du périphérique, avant tout transfert ; elle pourrait indiquer à quel point le bloc est compressible pour un coût supplémentaire quasi nul, et la décision de compresser pourrait alors être prise bloc par bloc, sur mesure plutôt que par hypothèse.

Réduire la précision au repos, en stockant un bloc sur une largeur moitié moindre et en l'élargissant au retour, est encore une tout autre proposition. Elle ne dépend pas davantage du graphe qu'un codec sans perte, si bien qu'elle ne soulève aucune question de transparence, mais elle change les valeurs qu'un programme lit et donc les calculs qu'il effectue. Cela relève de l'appelant plutôt que du système de mémoire, et devrait être demandé explicitement plutôt qu'appliqué parce que cela se trouverait économiser de la bande passante.

Enfin, l'empreinte est probabiliste. Nous jugeons acceptable une probabilité de collision de l'ordre de `2^-128` au regard de l'autre voie, mais elle n'est pas nulle, et un mode de vérification qui contrôle chaque décision par comparaison complète est fourni précisément pour cette raison.

## 10. Disponibilité du code

L'implémentation décrite ici fait partie d'un fork public de la bibliothèque Dlib et est distribuée sous la licence Boost Software License, à l'adresse github.com/Cydral/Dlib-Transformer-extensions. Elle comprend le gestionnaire de résidence, ses noyaux CUDA, les deux implémentations (backends) qu'exige la règle de la bibliothèque selon laquelle le comportement doit être identique sur l'hôte et sur le périphérique, et un exemple exécutable qui reproduit les mesures rapportées ci-dessus au moyen d'options en ligne de commande pour le budget, l'emplacement du stockage, l'horizon de préchargement et l'empreinte. Le mode de vérification évoqué à la section 8 est exposé par la même interface, si bien que la correction de chaque décision fondée sur l'empreinte peut être revérifiée sur n'importe quel modèle par comparaison complète.

## 11. Conclusion

Les systèmes à mémoire unifiée dissiperont l'essentiel de ce que traite cet article. Là où le processeur et l'accélérateur partagent une même mémoire physique, la résidence cesse d'être une question, et l'entraînement de grands modèles sur une seule machine devient une affaire de bande passante plutôt que de capacité. Ce matériel existe, et il fonctionne.

Il est aussi cher et peu répandu, et l'évolution du prix des composants n'est pas encourageante. La conséquence pratique est que, pendant quelques années encore, la majorité des personnes qui veulent entraîner ou ajuster un modèle le feront sur un périphérique de huit à douze gigaoctets. Ce qu'on peut y faire tourner détermine donc qui participe, et continuera de le faire tant que c'est le matériel que la plupart ont entre les mains.

Nous avons soutenu qu'un gestionnaire de résidence peut être placé plus bas dans la pile que là où la convention le met, que l'information qu'il y perd peut être retrouvée par l'observation et grâce à l'accélérateur lui-même, et que le mécanisme qui en résulte est assez transparent pour être adopté sans modifier aucun modèle. Le coût est réel et ce rapport le mesure. Ce que l'approche offre, c'est la portée. Elle repousse la frontière de ce qu'une machine modeste peut tenter, et elle se paie en temps.

Cela nous semble valoir la peine pour soi-même. Un domaine dont le progrès dépend d'un matériel que de moins en moins de gens peuvent acheter est un domaine qui se rétrécit. La frugalité maintient l'innovation entre davantage de mains, et c'est pourquoi elle mérite qu'on conçoive pour elle.

## Références

[1] M. Rhu, N. Gimelshein, J. Clemons, A. Zulfiqar et S. W. Keckler. vDNN: Virtualized Deep Neural Networks for Scalable, Memory-Efficient Neural Network Design. In Proc. MICRO, 2016.

[2] X. Peng, X. Shi, H. Dai, H. Jin, W. Ma, Q. Xiong, F. Yang et X. Qian. Capuchin: Tensor-based GPU Memory Management for Deep Learning. In Proc. ASPLOS, pp. 891-905, 2020.

[3] C.-C. Huang, G. Jin et J. Li. SwapAdvisor: Pushing Deep Learning Beyond the GPU Memory Limit via Smart Swapping. In Proc. ASPLOS, pp. 1341-1355, 2020.

[4] L. Wang, J. Ye, Y. Zhao, W. Wu, A. Li, S. L. Song, Z. Xu et T. Kraska. SuperNeurons: Dynamic GPU Memory Management for Training Deep Neural Networks. In Proc. PPoPP, 2018.

[5] S. Rajbhandari, O. Ruwase, J. Rasley, S. Smith et Y. He. ZeRO-Infinity: Breaking the GPU Memory Wall for Extreme Scale Deep Learning. In Proc. SC, pp. 1-14, 2021. arXiv:2104.07857.

[6] J. Ren, S. Rajbhandari, R. Y. Aminabadi, O. Ruwase, S. Yang, M. Zhang, D. Li et Y. He. ZeRO-Offload: Democratizing Billion-Scale Model Training. In Proc. USENIX ATC, pp. 551-564, 2021.

[7] X. Chen, D. Z. Chen et X. S. Hu. moDNN: Memory Optimal DNN Training on GPUs. In Proc. DATE, 2018. Voir aussi le brevet américain US Patent 11,599,798 B2, Methods of operating a graphics processing unit to train a deep neural network using a GPU local memory.

[8] M. Rhu, M. O'Connor, N. Chatterjee, J. Pool, Y. Kwon et S. W. Keckler. Compressing DMA Engine: Leveraging Activation Sparsity for Training Deep Neural Networks. In Proc. HPCA, 2018. arXiv:1705.01626.

[9] T. D. Le, H. Imai, Y. Negishi et K. Kawachiya. Automatic GPU Memory Management for Large Neural Models in TensorFlow. In Proc. ISMM, pp. 1-13, 2019.

[10] P. Chen, S. He, X. Zhang, S. Chen, P. Hong, Y. Yin, X.-H. Sun et G. Chen. CSWAP: A Self-Tuning Compression Framework for Accelerating Tensor Swapping in GPUs. In Proc. IEEE CLUSTER, 2021.

[11] Concordia: JIT-Compiled Persistent-Kernel Checkpointing for Fault-Tolerant LLM Inference. Prépublication, arXiv:2606.23521, 2026.

[12] A. Graves. Adaptive Computation Time for Recurrent Neural Networks. Prépublication, arXiv:1603.08983, 2016.

[13] D. E. King. Dlib-ml: A Machine Learning Toolkit. Journal of Machine Learning Research, 10:1755-1758, 2009.

[14] L. A. Belady. A Study of Replacement Algorithms for a Virtual-Storage Computer. IBM Systems Journal, 5(2):78-101, 1966.
