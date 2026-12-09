# Plan — le cache d'attention en 4 bits (chantier Vitesse, après le pas 8)

> Ouvert le 2026-12-09 au soir, après la mesure 82 : l'étape d'écriture est limitée par la mémoire sur ses
> deux postes, chacun à 90 % ou plus de ce qui lui est accessible, et le seul levier restant est de **lire
> moins d'octets**. Par pas de Qwen3-4B Q4_K_M après 16 384 tokens : 2,50 Go de poids et **1,28 Go de
> cache**. Le cache est le seul des deux dont le fork décide du format.

## Ce qu'on cherche, et le chiffre à battre

Un cache en 8 bits range une ligne de `hd` valeurs en `hd` octets plus `hd/32` échelles en demi-précision,
soit **34 octets pour 32 valeurs** (8,5 bits par valeur). En 4 bits par groupes de 32, ce serait **18
octets** (4,5 bits), soit **53 %** des octets. Sur 1,28 Go par pas, cela retirerait **0,60 Go**, et à
165 Go/s environ **3,6 ms sur 21,5**, soit **−17 % du pas**. C'est plus que les trois versions livrées le
9 décembre réunies.

Mais ce calcul suppose que le noyau garde le même débit en octets par seconde, ce qui n'est **pas** acquis :

1. **Les valeurs se liraient 2 octets par voie** au lieu de 4 (une voie prend `PER = hd/32` valeurs d'une
   ligne partagée ; en 4 bits, `PER/2` octets). Le pas 6 a montré que la granularité compte : les valeurs
   seules sont à 265 Go/s en 4 octets par voie et 170 en 16. Deux octets peuvent être trop peu.
2. **Le dépaquetage coûte** : un décalage et un masque par valeur, là où le 8 bits fait une conversion.
3. **Les échelles passent de 6 à 11 % du volume** et se lisent dans une autre zone : leur part double.

D'où la règle du chantier, apprise au pas 1 et confirmée au pas 8 : **chiffrer le gain dans la sonde avant
d'écrire une ligne dans le moteur**, et dans la **géométrie** réelle du moteur.

## Étape 1 — la sonde (aucun code du moteur touché)

`macos/metal-sonde/att_kernels.metal` : un noyau `read_keys_full4<REP, HD, SGS, VPF>`, copie de
`read_keys_full` dont la seule différence est le format du cache — ligne de `HD/2` octets, deux valeurs par
octet (les 4 bits de poids faible d'abord, comme `q4_0`), `HD/32` échelles en demi-précision. Les clés se
lisent par `uchar4` (8 valeurs d'un coup), les valeurs par `uchar2` (4 valeurs).
`macos/metal-sonde/att_probe.swift` : `makeCache` prend la largeur d'une ligne en octets séparément du
nombre de valeurs, et un palier « cache en 4 bits » mesure, **dans la géométrie du moteur** (34 lancements
de 512 groupes de 256 positions sur des zones distinctes), les trois combinaisons utiles :

| Combinaison | Octets par ligne | Ce qu'on en attend |
|---|---|---|
| clés 8 bits, valeurs 8 bits (référence du pas 8) | 136 + 136 | 0,2085 ms par couche |
| clés 8 bits, **valeurs 4 bits** | 136 + 72 | la variante prudente de llama.cpp (`-ctk q8_0 -ctv q4_0`) |
| **clés 4 bits, valeurs 4 bits** | 72 + 72 | le gain maximal |

**Critère de passage à l'étape 2** : la variante « tout en 4 bits » doit tenir **moins de 0,135 ms par
couche** (soit au moins 35 % de mieux, contre 47 % d'octets en moins, ce qui laisse 12 points au
dépaquetage et aux échelles). Sous ce seuil, le chantier vaut ses deux jours ; au-dessus, on mesure
d'abord la variante prudente, et si elle ne tient pas **0,17 ms**, on renonce et on le dit.

## Étape 2 — la justesse, avant le moteur et sans le toucher

Un cache en 4 bits n'est pas comparable à des poids en 4 bits : il est **relu à chaque pas** et ses erreurs
s'accumulent sur toute la longueur du contexte. Et les clés sont plus fragiles que les valeurs : une erreur
sur une clé entre dans l'exponentielle du softmax, où elle se multiplie, alors qu'une erreur sur une valeur
est moyennée avec des centaines d'autres et se compense. C'est la raison pour laquelle llama.cpp conseille
`-ctk q8_0 -ctv q4_0` et non le 4 bits partout.

Donc, **avant** d'écrire le noyau du moteur : un petit programme hors moteur qui prend le cache déjà
calculé d'un vrai prompt, l'arrondit en 4 bits, et mesure l'écart sur les sorties de l'attention — d'abord
les valeurs seules, puis les clés aussi. Si l'écart dépasse celui que le 8 bits introduit déjà par rapport
à la demi-précision, on saura lequel des deux est en cause avant d'avoir écrit une ligne de noyau.

## Étape 3 — le moteur, et ce qu'elle touche

Dans l'ordre, chaque point compilant et se testant :

1. `metal_device.h` : `bool q8` de `kv_layout` devient un format (`kv_format { half, q8, q4 }`). C'est le
   changement le plus étendu du chantier, parce que `q8` est lu partout ; il se fait seul, sans changer de
   comportement, et se vérifie par un test complet identique.
2. Le pool : la taille d'une ligne et les décalages des échelles suivent le format.
3. `kv_store` : l'écriture en 4 bits.
4. La lecture, un noyau à la fois, chacun mesuré et sa justesse vérifiée : `attention_dec` (l'écriture, le
   poste visé), puis `attention_part`, `attention_mtile`, `attention_flat`, `kv_gather` des accélérateurs.
5. Le chemin processeur, qui doit lire le même cache.
6. Le réglage : le troisième format dans l'onglet « Service » avec sa fiche (hibou, marmotte, abeille),
   `validate_settings`, `web/openapi.json`, le manuel.

## Ce qui pourrait casser, et comment on le verra

- **La justesse en silence.** Le contrôle de justesse du démarrage compare le GPU au processeur ; si les
  deux lisent le même cache en 4 bits, ils seront d'accord **tous les deux faux**. Le juge est donc la
  perplexité (`tools/justesse_moteurs.sh`) et le juge de référence PyTorch, pas l'accord interne.
- **Les caches déjà sur disque.** Un cache enregistré dans un format n'est pas relisible dans un autre : le
  format doit être inscrit à côté des données, et un cache d'un autre format refusé proprement.
- **Les modèles à fenêtre glissante** (Gemma 3) et ceux à têtes de 256 valeurs : `PER` y vaut 8, donc 4
  octets par voie en 4 bits, un cas plus favorable que Qwen. À mesurer aussi, pas à supposer.
- **Les accélérateurs** (`kv_gather`, Metal 4) rassemblent le cache avant l'attention des prompts : s'ils
  ne savent pas lire le 4 bits, la lecture d'un prompt tomberait sur un chemin lent sans que rien n'échoue.

## Relecture 1 — ce qu'elle retire

L'ordre initial faisait de la justesse l'étape 3, après l'écriture du noyau du moteur. C'est retiré : la
justesse est ce qui peut tuer le chantier, donc elle passe **avant** le moteur, et elle se mesure sans lui.
Retirée aussi l'idée d'un format 4 bits « par groupes de 16 » pour gagner en justesse : il ramènerait la
ligne à 20 octets pour 32 valeurs (5 bits), et mangerait un tiers du gain avant de l'avoir mesuré ; on le
garde en réserve pour le cas où le 4 bits par 32 échoue à l'étape 2.

## Relecture 2 — ce qu'elle ajoute

Trois manques. (a) **Un critère chiffré de passage** à l'étape 1, posé avant de mesurer, sinon tout
résultat paraîtra encourageant : 0,135 ms par couche pour le 4 bits partout, 0,17 pour la variante
prudente. (b) La remarque que le **contrôle de justesse interne ne verra rien** si les deux chemins sont
faux ensemble — c'est le piège exact de ce chantier. (c) Le sort des **caches enregistrés** dans l'ancien
format, qui sinon seraient relus comme du 4 bits et donneraient du bruit.

## Relecture 3 — ce qu'elle change

Deux choses. D'abord le **rang des variantes** : la variante prudente (clés en 8, valeurs en 4) n'est plus
un repli mais une candidate à part entière, mesurée dès l'étape 1, parce qu'elle vaut déjà −25 % des octets
du cache (−8 % du pas) pour un risque de justesse bien moindre — et qu'un gain sûr de 8 % vaut mieux qu'un
gain de 17 % qui coûte un chiffre de perplexité. Ensuite l'étape 3 : le passage de `bool q8` à un format
énuméré devient un point **séparé et sans effet**, livré et testé seul, au lieu d'être mêlé au premier
noyau — sans quoi un test qui échoue ne dirait pas lequel des deux changements en est la cause.

---

## Résultat de l'étape 1 : le chantier est abandonné, selon le critère posé avant de mesurer

Mesuré le 2026-12-09 au soir, machine presque libre (charge 0,99), dans la géométrie du moteur
(34 lancements de 512 groupes de 256 positions sur des zones distinctes), le plafond de la puce étant à
276,7 à 290,9 Go/s le même soir. Le temps **par couche**, seul chiffre comparable :

| Cache | Qwen3-4B (HD 128, REP 4) | Gemma 3 4B (HD 256, REP 2) |
|---|---|---|
| 8 bits, la référence | 0,2083 ms | 0,2884 ms |
| 4 bits, 4 positions d'avance | 0,1947 (−6,5 %) | 0,2165 (−24,9 %) |
| **4 bits, 2 positions d'avance** | **0,1862 (−10,6 %)** | **0,2093 (−27,4 %)** |
| Octets d'une ligne | 72 contre 136 (**−47 %**) | 144 contre 272 (−47 %) |

**Le critère du plan n'est pas atteint, et de loin** : il demandait moins de 0,135 ms par couche chez
Qwen (−35 %) ; on obtient 0,1862 (−10,6 %). Et la variante prudente (valeurs seules en 4 bits) ne peut
donner, au mieux, que la moitié de ce gain, soit environ 0,197 ms — au-dessus des 0,17 ms que le plan
posait comme seuil de repli. **Donc on renonce, comme écrit d'avance.**

**Pourquoi, et c'est la confirmation directe du pas 8.** Retirer 47 % des octets ne retire que 10,6 % du
temps : ce noyau n'est donc **pas limité par les octets** dans la géométrie du moteur, il est limité par
l'occupation — le nombre de voies que la puce tient en vol, borné par les registres (pas 6) et par la
petitesse de la grille d'une couche (pas 8). Chez Gemma 3, où les têtes ont 256 valeurs et où un groupe
porte deux fois plus de travail, le noyau est plus proche d'une limite de débit et le gain monte à 27,4 % —
ce qui confirme l'explication plutôt que de la contredire.

**Ce que le gain aurait valu sur le pas**, si on l'avait livré : chez Qwen3-4B Q4_K_M, l'attention passe de
7,759 à 6,94 ms, soit 0,82 ms sur 21,49, **−3,8 % du pas** ; chez Gemma 3, dont l'attention fait 13,7 % du
pas, −27,4 % de cette part valent aussi **−3,8 %**. Quatre pour cent pour un chantier qui touche six noyaux
Metal, le pool, le chemin processeur et le réglage du service, et qui met en jeu la justesse d'un cache relu
à chaque pas : le rapport est mauvais, et la décision ne demande pas de délibérer.

**Ce que l'étape a coûté** : une heure, contre les deux jours qu'aurait pris l'étape 3. C'est le deuxième
chantier de la journée que la sonde arrête avant qu'il n'entre dans le moteur, et le quatrième réglage
qu'elle sauve d'une livraison inutile.

**Ce qui reste vrai et réutilisable** : le noyau `read_keys_full4` et le `makeCache(hd:bits:)` de la sonde
restent en place, mesurables en une commande si le sujet revient (par exemple sur un modèle à têtes de
512 valeurs, où le gain serait plus grand encore que chez Gemma).

**Et la conclusion qui déborde ce chantier** : après les pas 4 à 8 et cette étape, **le pas d'écriture de
Gulliver est près de son plafond architectural**. À 16 384 positions sur Qwen3-4B Q4_K_M, il lit 3,78 Go ;
le plancher absolu à 284 Go/s serait 13,3 ms et il en prend 21,49. L'écart se décompose : environ 4 ms
perdues par l'attention faute d'occupation — et les couches étant séquentielles, aucune réorganisation du
noyau ne les récupère —, environ 1,9 ms sur les poids (90 % du plafond au lieu de 100 %), et environ 2 ms
de petits noyaux. **Les deux seules voies qui restent ne sont pas des réglages mais des changements de
nature** : faire plus de travail par lancement (les brouillons de V8, déjà en place, qui portent la grille
de 512 à 4 096 groupes), ou calculer l'attention d'une étape sur les **accélérateurs neuronaux du M5**
(V5), qui ne sont employés aujourd'hui qu'à la lecture. La seconde est la piste à ouvrir, et elle attaque
précisément le mur nommé au pas 6 : moins de registres par voie.
