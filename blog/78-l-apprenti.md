# Dlib Transformer Extensions sur macOS, épisode 78 : l'apprenti

> **Repère de vitesse** (Mac mini M5 Pro) : inchangé pour les modèles de référence depuis [l'épisode 68](68-la-tete-trop-large.md) : écriture sur le GPU **163 tokens/s** (2B) et **84 tokens/s** (4B), lecture sur le GPU **2 610 tokens/s** sur 512 tokens et **2 397** sur 4 096 (4B). Nouveau à cette étape : avec un apprenti, Qwen2.5-Coder 7B écrit **77,7 tokens/s** au lieu de 65,2, et Qwen3-VL 8B **71,1** au lieu de 61,0.

Suite de [l'épisode 77](77-le-carton-de-dlib.md). Le dépôt rangé, l'humain a demandé ce que voulait dire « fabriquer des modèles », puis de choisir un sujet utile et neuf pour Gulliver. Le sujet retenu : donner un apprenti au modèle.

## Le chef et le commis

Un modèle de langage écrit un mot à la fois, et chaque mot lui coûte une passe entière sur tous ses poids, comme un chef qui dicterait une recette lettre par lettre. Gulliver savait déjà accélérer un cas : quand la réponse recopie un passage de la conversation, il propose la suite d'un coup et le modèle n'a plus qu'à la relire. Mais une réponse libre ne recopie rien.

L'idée est connue sous le nom de décodage spéculatif : un petit modèle de la même famille, bien plus rapide, devine les mots suivants, et le grand les vérifie en une seule passe. Relire cinq mots coûte à peine plus que d'en écrire un. Le grand garde ceux qu'il aurait écrits et refait le premier faux, si bien que la réponse ne change pas. C'est un commis qui prépare les gestes du chef : le chef ne cuisine pas moins bien, il cuisine plus vite.

## Mesurer avant de fabriquer

Avant de fabriquer quoi que ce soit dans l'atelier, il fallait savoir si l'idée payait sur ce Mac. Un petit programme à part fait tourner les deux modèles sur le GPU et écrit chaque réponse deux fois, le grand seul puis le duo, question par question. Il a été lancé sur les 40 questions de l'épreuve des modèles, avec des duos déjà installés.

| Grand modèle | Apprenti | Mots gardés | Gain |
|---|---|---|---|
| Qwen2.5-Coder 7B | Coder 1,5B (5 mots) | 63 % | ×1,25 à ×1,37 |
| Qwen3-VL 8B | Qwen3-VL 2B | 64 % | ×1,33 |
| Granite 4.2 8B | Granite 4.2 3B | 65 % | ×1,06 |
| Qwen3-Coder 30B A3B | Qwen3-VL 2B | 62 % | ×0,74 |

Dans tous les duos, l'apprenti devine juste environ deux fois sur trois. Ce qui fait la différence, c'est son prix. Un 3B coûte presque la moitié d'un 8B à chaque mot, et le gain de Granite fond. Un modèle à experts, lui, n'allume que quelques experts par mot : en vérifier cinq d'un coup en allume beaucoup plus, et la vérification coûte plus que ce qu'elle rapporte. Le commis doit être léger, et le chef doit pouvoir relire vite.

## Une réponse sur quarante

Dans chaque duo, une réponse sur quarante est sortie différente. On a vérifié pourquoi. Sur le duo Coder, la divergence tombe au 152ᵉ mot de la 26ᵉ question : le grand hésitait entre « Don » et « Maint », et les deux scores ne différaient que de 0,0006. Une passe de plusieurs mots additionne dans un autre ordre qu'une passe d'un mot, et cela suffit à faire basculer une égalité. Les brouillons de recopie avaient déjà cette propriété : l'apprenti ne se trompe pas, il tombe sur une pièce posée sur la tranche.

La même vérification a fait apparaître autre chose. Sur le modèle à experts, toutes les réponses changeaient, avec des écarts bien plus grands, et la perplexité de ce modèle passe de 14,18 à 14,27 quand on le fait lire quatre mots à la fois au lieu d'un, sur le processeur comme sur le GPU. Ce n'est pas l'affaire de l'apprenti, mais il fallait comprendre. La réponse est venue d'un calcul exact, où les poids sont développés en nombres pleins : sur un petit modèle à experts, Granite MoE 1B, la perplexité vaut alors 14,1163 par un mot et 14,1169 par quatre, la même chose. Le calcul ordinaire arrondit les entrées sur 8 bits, comme llama.cpp ; cet arrondi tombe un peu autrement selon la taille de la passe, et chez un modèle à experts une infime différence suffit parfois à envoyer un mot chez un autre expert. Les deux chemins restent à 0,4 % au plus de la référence exacte, celui d'un mot étant même le plus éloigné : c'est du bruit amplifié, pas une erreur.

## Le commis entre en cuisine

Le moteur sert plusieurs conversations à la fois. L'apprenti y a donc été branché avec prudence. Au chargement d'un modèle dense, le service présente au moteur les modèles installés qui pèsent au plus 30 % de sa taille, tous passés par les mêmes contrôles que n'importe quel modèle (signature, dossier protégé). Le moteur prend le premier dont le vocabulaire est le même, mot pour mot. La recherche dans la conversation garde la priorité, et l'apprenti prend le relais quand elle ne trouve rien. S'il échoue, il est mis de côté et le modèle écrit sans lui.

Le premier essai dans le moteur n'a gagné que 8 %, contre plus de 30 % dans le programme à part. La cause était une règle faite pour les brouillons de recopie : après un brouillon peu réussi, le moteur raccourcissait le suivant à un seul mot, puis faisait une pause. C'est sage pour la recopie, qui réussit par séries ou pas du tout, mais l'apprenti réussit deux fois sur trois de façon régulière. Une fois l'apprenti exempté de cette règle, le gain est monté à 19 % sur Coder 7B et à 16 % sur Qwen3-VL 8B, mesuré en alternance contre le moteur d'avant, qui avait déjà ses brouillons de recopie.

## Pour les curieux : commandes et chiffres

- Le duo hors du moteur : `build/macos-gulliver/tests/apprenti_runtime grand.gguf apprenti.gguf questions.txt [k] [tokens] [questions]`, glouton, les deux modèles sur le GPU ; il compte les mots proposés et gardés et, pour une réponse qui diffère, donne la place et l'écart des deux meilleurs scores.
- Le duo dans le moteur : `engine_chat … --temperature 0 --max 200 --apprentice petit.gguf`, en alternance sans et avec, deux tours.

| Dans le moteur, 10 questions | Sans apprenti | Avec | Brouillons gardés |
|---|---|---|---|
| Qwen2.5-Coder 7B + 1,5B | 65,0 à 65,4 tokens/s | 77,6 à 77,8 | 562 sur 1 081 (157 sur 371 sans) |
| Qwen3-VL 8B + 2B | 61,0 | 71,0 à 71,1 | 1 144 sur 2 455 (296 sur 660 sans) |

- Longueur du brouillon de l'apprenti, hors du moteur, Coder 7B : 3 mots ×1,31, 5 mots ×1,37, 7 mots ×1,20 ; le moteur en propose 5 au plus.
- Le réglage s'appelle « L'apprenti » dans l'onglet Service (`apprentice`, allumé par défaut, appliqué au redémarrage). Le journal du service dit, au chargement, quel apprenti a été pris.
- Version : Gulliver **8.3.0**. Le service de l'humain la prendra au prochain redémarrage, avec son accord.

## La suite

Granite 4.2 8B n'a pas encore d'apprenti à sa taille : son 3B est trop lourd. C'est la deuxième étape du sujet, et celle qui répond à la question de départ : fabriquer dans l'atelier un petit Granite, aminci puis instruit par le grand, et le rendre à Gulliver.
