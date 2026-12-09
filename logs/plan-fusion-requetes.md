# Plan — fusionner la préparation des requêtes dans la normalisation (une passe au lieu de deux)

**Pourquoi.** La mesure 89 a montré que la lecture d'une question passe 68 % de son temps dans MPS et 10,4 %
à **recopier des données**. Le plus gros de ces recopies est `prepare_queries` : **49,9 ms**, soit 3,5 % du
temps de lecture, à relire toutes les requêtes d'une couche, les multiplier par une échelle et les tourner,
puis les réécrire au même endroit. Or le noyau qui tourne juste avant, `qk_norm_rope`, vient de faire
exactement le même aller-retour sur les mêmes octets, et il tient déjà **toute la ligne en mémoire locale**
(`threadgroup float v[512]`) au moment où il écrit. Les deux passages n'en font donc qu'un, pour qui accepte
d'ajouter une barrière. Le gain visé est tout `prepare_queries` sur le chemin des prompts et sur les pas
d'écriture : 3,5 % de la lecture, du même ordre que les 11 % qui séparent Gulliver de MLX, pour un chantier
sans commune mesure avec le remplacement de MPS.

**L'ordre des opérations qu'il faut préserver exactement.** Aujourd'hui, pour une tête de requête :

1. `qk_norm_rope` : somme des carrés, `v[i] = x * scale * w[i]`, puis la rotation de position (rope) qui lit
   `v[i0]` et `v[i1]` et écrit `r[i]` ;
2. `prepare_queries` : `x = r[i] * factors[t]` si le modèle a une température par token (Mistral 3), puis
   `x * a.scale`, puis — si le cache est en 8 bits — la rotation de Walsh-Hadamard sur la ligne entière.

Tout gain serait nul s'il changeait un seul résultat : la règle du projet veut la perplexité identique, et le
noyau porte déjà l'invariant « mêmes résultats au bit près que `rms_norm` puis `rope` ». La fusion doit donc
appliquer **les mêmes opérations dans le même ordre**, sans en regrouper deux en une seule multiplication.

## Les étapes, dans l'ordre

1. **`gulliver/engine/metal_kernels.metal`, `qk_rope_args`** : trois champs de plus — `q8` (le cache est en
   8 bits), `per_token` (la température par token), `qscale` (l'échelle de `prepare_queries`). Mettre à jour
   la structure jumelle du C++ dans `metal_device.cpp` dans le même geste, sinon les arguments se décalent
   silencieusement et le noyau lit n'importe quoi.
2. **`qk_norm_rope`** : la rope écrit aujourd'hui dans `r[i]`. Elle écrira dans un second tampon local, puis
   une barrière, puis l'échelle, la température et la rotation, puis l'écriture dans `r[i]`. Pour les têtes
   de **clés** (`!is_q`), rien ne change : écriture directe comme aujourd'hui, et pas de second tampon
   touché.
3. **`metal_device.cpp` et `.h`** : passer les trois valeurs à `qk_norm_rope`, avec les mêmes valeurs par
   défaut qu'aujourd'hui, de sorte qu'un appelant qui ne les donne pas garde le comportement actuel.
4. **`cpu_runtime_metal.cpp`** : donner les trois valeurs à l'appel de `qk_norm_rope` (ligne 1283), et ne
   plus appeler `prepare_queries` (ligne 1299) quand la fusion est active. Un témoin
   `GULLIVER_NO_FUSED_Q` remet l'ancien chemin, pour la mesure alternée et pour le cas où un modèle
   surprendrait.
5. **Vérifier la justesse avant de mesurer** : `test_metal` (il compare `qk_norm_rope` à `rms_norm` puis
   `rope`), puis la perplexité sur le GPU (`perplexity_runtime … metal`, par paquets de 8 tokens) identique
   au chiffre d'avant, et le contrôle de justesse de `bench_runtime`.
6. **Mesurer en alternance** (témoin posé / témoin absent, A B A B, même séance, charge relevée), sur la
   lecture de 4 096 et de 16 384 tokens, et sur un pas d'écriture — car le noyau sert aux deux chemins.
7. **Documenter** (changement numéroté dans les notes pour l'auteur, tests de vitesse, tableau des
   différences, mémo pour le témoin, journal, reprise), version `patch`, notes de version, test complet,
   commit et push.

## Ce qui pourrait casser ailleurs

- **La mémoire locale.** Un second tampon de 512 floats ajoute 2 Kio par threadgroup. Sur un noyau dont
  l'occupation compte, c'est le risque principal : la leçon du jour est que ce noyau-ci n'est pas borné par
  les octets mais par l'occupation. À surveiller dans la mesure du point 6, et à abandonner si le pas
  d'écriture ralentit.
- **Les modèles sans normalisation de requêtes.** `qk_norm_rope` n'est employé que par les modèles qui ont
  `qk norm` ; les autres passent par `rms_norm` puis `rope`, et **continueront d'appeler
  `prepare_queries`**. Le chemin non fusionné doit donc rester entier, et être testé : Gemma 3 4B n'a pas de
  normalisation de requêtes, Qwen3-4B en a.
- **Mistral 3** (température par token) et **le cache en demi-précision** (pas de rotation) : deux
  combinaisons où la fusion doit se réduire à moins d'opérations, sans se tromper de branche.
- **Le chemin des étapes** lit `g.q` après coup (ligne 1386) : il attend des requêtes déjà mises à l'échelle
  et tournées. La fusion doit donc écrire le **même** contenu au même endroit, pas un contenu intermédiaire.

## Critères vérifiables

1. La construction finit sans erreur ni avertissement nouveau.
2. `test_metal` passe, invariant de `qk_norm_rope` compris.
3. La perplexité sur le GPU est **identique** au chiffre d'avant, sur un modèle à normalisation de requêtes
   (Qwen3-4B) et sur un modèle sans (Gemma 3 4B).
4. En mesures alternées, la lecture gagne et le pas d'écriture ne perd pas. Sans quoi on abandonne.
5. Avec `GULLIVER_NO_FUSED_Q`, le profil montre de nouveau `prepare_queries`, et sans lui il disparaît.
6. Le test complet passe en entier.

---

## Première relecture

**Retiré** : le point 3 (passer les valeurs par défaut pour qu'un appelant inchangé garde le comportement
actuel) est inutile et trompeur — il n'y a **qu'un** appelant, dans `cpu_runtime_metal.cpp`. Des valeurs par
défaut donneraient l'illusion d'une compatibilité à maintenir et masqueraient un oubli d'argument. Le point
devient : changer la signature franchement, et laisser le compilateur signaler l'appelant.

**Ajouté** : un critère qui manquait, et qui est le vrai verrou. Le gain attendu est la **disparition d'un
aller-retour en mémoire**, soit 134 Mo par couche sur une question de 4 096 tokens. Le critère doit donc
porter sur le relevé par noyau et non seulement sur le temps total : la somme `qk_norm_rope` +
`prepare_queries` d'aujourd'hui (73,3 ms) doit tomber à moins que `qk_norm_rope` seul ne coûtait, plus la
moitié de `prepare_queries` — faute de quoi la barrière et le second tampon ont mangé le gain.

**Changé** : l'ordre des points 5 et 6. Mesurer avant d'avoir la perplexité identique, c'est risquer
d'optimiser un noyau faux et de garder le gain. La justesse d'abord, comme la règle du projet le veut.
C'était déjà l'ordre écrit : la relecture le confirme et ajoute pourquoi.

---

## Deuxième relecture

**Retiré** : rien.

**Ajouté** : une étape 0 qui manque, et qui peut annuler tout le plan. Avant d'écrire une ligne, il faut
vérifier **quelle part de `prepare_queries` est due au chemin des prompts** et quelle part aux pas
d'écriture. Les 49,9 ms sont mesurées sur un envoi de prompt, mais le même noyau tourne à chaque pas
d'écriture, où il ne traite qu'un token : son coût y est minuscule et le gain nul. Si le but est la lecture,
il faut aussi vérifier que `prepare_queries` n'est pas déjà sauté sur le chemin des prompts pour une raison
que je n'ai pas vue — car le chemin des prompts convertit ensuite les requêtes en demi-précision (`to_half`,
ligne 1336), et il serait absurde d'écrire des floats pour les reconvertir aussitôt. **Si `to_half` relit les
requêtes juste après `prepare_queries`, alors la bonne fusion n'est pas celle de ce plan** : c'est
`prepare_queries` **dans `to_half`**, qui ferait disparaître un aller-retour **de plus** et serait bien plus
simple, sans toucher à un noyau porteur d'invariant. Cette vérification coûte deux minutes et peut changer
tout le plan : elle passe en premier.

**Changé** : le titre du plan ne doit pas présumer de la cible. Il reste, mais le plan dit désormais que
l'étape 0 peut le remplacer par une variante plus simple.

---

## Troisième relecture

**Retiré** : le témoin `GULLIVER_NO_FUSED_Q` du point 4, s'il n'est utile qu'à la mesure. La leçon du jour
est qu'un chemin alternatif gardé « au cas où » dans un noyau chaud coûte à chaque changement futur. Il reste
le temps du chantier, pour les mesures alternées du point 6, et il est **retiré au moment du commit** si la
fusion est gardée — exactement l'inverse de ce qui a été fait pour la tuile, où le code sans gain a été
retiré en entier. À dire explicitement dans le journal.

**Ajouté** : le critère 3 demande la perplexité identique, mais ne dit pas ce qu'« identique » veut dire. Le
chiffre doit être le **même à l'affichage** (mêmes décimales publiées), puisque la fusion préserve l'ordre des
opérations flottantes : un écart, même au dernier chiffre, signifierait que l'ordre a changé quelque part et
le gain serait à refuser, non à négocier.

**Changé** : le périmètre du point 6. Mesurer « la lecture de 4 096 et de 16 384 tokens, et un pas
d'écriture » ne suffit pas, puisque la fusion ne s'applique qu'aux modèles à normalisation de requêtes. Il
faut la même mesure sur **Gemma 3 4B**, qui n'en a pas, pour établir que le chemin non fusionné n'a pas
ralenti — c'est le seul moyen de distinguer un vrai gain d'une dérive de la machine, Gemma servant de témoin
inerte dans la même séance.

---

## Révision après l'étape 0 : la cible change, et le plan se simplifie

L'étape 0 imposée par la deuxième relecture a trouvé ce qu'elle cherchait. Sur le chemin des prompts
(`cpu_runtime_metal.cpp`) :

- ligne 1299, `prepare_queries(g.q, …)` lit les requêtes et les **réécrit en place, en float** ;
- ligne 1336, `to_half(g.q, …, g.xh, …)` les **relit** et écrit `g.xh` en demi-précision, qui est ce que
  `attention_flat` consomme.

Le premier aller-retour est donc entièrement évitable : 67 Mo écrits et 67 Mo relus par couche sur une
question de 4 096 tokens, pour rien. **La bonne fusion n'est pas celle du plan ci-dessus** — ce n'est pas
`prepare_queries` dans `qk_norm_rope`, mais `prepare_queries` **dans la conversion en demi-précision**. Elle
est meilleure sur trois points : elle ne touche pas à `qk_norm_rope`, donc ne met pas en jeu son invariant
« au bit près » ; elle ne demande aucun tampon local supplémentaire dans un noyau dont l'occupation compte ;
et elle supprime un aller-retour **de plus** que la fusion d'abord envisagée.

**Un noyau neuf plutôt qu'un noyau élargi.** `to_half` sert quatre fois par couche, à des conversions
ordinaires. Y ajouter l'échelle, la température par token et la rotation alourdirait les trois autres usages.
Le plan crée donc `queries_half` : il lit `g.q` en float, applique dans l'ordre d'aujourd'hui la température
du token, l'échelle, puis la rotation de Walsh-Hadamard si le cache est en 8 bits, et écrit `g.xh` en
demi-précision. `prepare_queries` et `to_half` restent intacts.

**Le repli, qui est le point délicat.** `g.q` n'est plus préparé sur le chemin des prompts. Or
`attention_flat` peut échouer en cours de route (`flat = flat && c->attention_flat(…)`), et le code retombe
alors sur `c->attention(g.q, …)` (ligne 1386), qui attend des requêtes **déjà** mises à l'échelle et tournées.
Comme `queries_half` écrit dans `g.xh` et **ne touche pas** `g.q`, le repli reste possible : il suffit
d'appeler `prepare_queries` à ce moment-là, avant `attention()`. C'est propre, et c'est la raison pour
laquelle cette variante est préférable à l'autre.

**Les étapes révisées** : (1) `queries_half` dans le `.metal`, avec sa structure d'arguments ; (2) son nom
dans la liste de `metal_device.cpp`, son entrée dans l'énumération, sa méthode dans `metal_device.h/.cpp` ;
(3) dans `cpu_runtime_metal.cpp`, appeler `queries_half` à la place de `to_half` quand `flat` est vrai, sauter
`prepare_queries` dans ce cas, et l'appeler au repli ; (4) justesse d'abord (test_metal, perplexité identique
sur Qwen3-4B et Gemma 3 4B), puis mesure alternée, puis documentation, version, test complet, commit.

**Les critères sont inchangés**, sauf le critère ajouté en première relecture, qui devient : la somme
`prepare_queries` + `to_half` d'aujourd'hui (98,6 ms sur une question de 4 096 tokens) doit tomber au-dessous
de `to_half` seul plus la moitié de `prepare_queries`, faute de quoi la rotation dans le noyau de conversion
a mangé le gain.
