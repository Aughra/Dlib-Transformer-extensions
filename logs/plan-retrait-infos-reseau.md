# Plan de codage — retirer de la doc et du blog ce qui renseigne sur le réseau

Demande de l'humain, le 2026-12-06 : « enleve toutes les mentions des constructions ip et cloudflare dans les
carnets, ca peut donner des infos aux malveillant », puis, précision du même jour : « je te demande pas de les
enlever ds le program mais ds la doc, et le blog ».

**Périmètre tranché par l'humain** : la documentation et le blog. **Pas le programme** — ni le code, ni les tests,
ni les données d'exemple. Plan relu trois fois ; ce que chaque relecture a changé est dit à la fin. Non envoyé en
relecture, comme le veut la règle « avancer sans s'arrêter ».

## Ce qui est exposé, mesuré

Les carnets publient 74 fichiers sous `gulliver-mac.tortuetech.com` et le blog sous `gulliver-carnet`. Relevé fait
le 2026-12-06 sur le contenu réellement servi, puis remonté aux sources.

| Fichier (source) | Occurrences | Quoi |
|---|---|---|
| `logs/journal-modifications.md` | 4 | l'adresse du M2, ports 8444 et 8445 |
| `logs/nuit-2026-11-19.md` | 3 | l'adresse du Mac mini (port 8444), celle du M2 (SSH) |
| `logs/reprise.md` | 1 | l'adresse du Mac mini, port 8444 |
| `blog/21-le-tableau-de-bord.md` | 1 | l'adresse du M2 |
| `docs/plan-discussion-en-ligne.md` | 1 | le nom de l'équipe Cloudflare Access |
| **Total** | **10** | |

## Le tri : ce qui part, ce qui reste, et pourquoi

Le critère n'est pas le mot mais **ce qu'un inconnu pourrait en tirer**.

| Cas | Exemple | Action |
|---|---|---|
| Adresse réelle d'une machine de la maison | celle du Mac mini, celle du M2 | **retirer** |
| Nom de l'équipe Cloudflare Access | son nom propre | **retirer** |
| Boucle locale | `localhost`, `127.0.0.1` | garder — universel, ne désigne aucune machine |
| Numéro de port | `8444`, `18443`, `8650` | garder — inutile sans l'adresse, et la doc en a besoin |
| Plage privée du code (RFC 1918) | `192.168.0.0`, `10.0.0.0` | garder — **hors périmètre** (programme) |
| Donnée d'exemple de l'anonymisation | `192.168.1.5`, `2001:db8::1` | garder — **hors périmètre**, et fictive |
| Nom d'hôte public | `gulliver.tortuetech.com` | garder — le DNS public et les journaux de certificats le donnent déjà |
| Compte GitHub | `Aughra` | garder — CLAUDE.md l'autorise |

**Convention de remplacement** : celle qui existe déjà dans CLAUDE.md pour le mot-clé « sitelog »,
`http://<adresse du Mac>:8444/carnet/`. On ne l'invente donc pas, on l'étend.

## L'ordre des étapes

1. **Les quatre lignes du journal** (`logs/journal-modifications.md`). L'adresse devient `<adresse du Mac>`, le
   port reste. *Critère* : plus aucune correspondance de `192\.168\.1\.(26|12)` dans le fichier.
2. **Les trois lignes de `logs/nuit-2026-11-19.md`**. Pour la ligne SSH, l'adresse disparaît sans remplacement :
   « (compte `papy cyber`) » se lit très bien seul. *Critère* : idem.
3. **`logs/reprise.md`**. La phrase dit déjà « l'adresse peut changer : voir « sitelog » » : la remplacer par le
   marqueur rend la phrase plus juste qu'avant. *Critère* : idem.
4. **`blog/21-le-tableau-de-bord.md`**. La phrase devient « Depuis l'adresse du Mac sur le réseau, avec `curl` » :
   l'information utile au lecteur était la démarche, pas le chiffre. *Critère* : idem.
5. **`docs/plan-discussion-en-ligne.md`** : le nom de l'équipe Access disparaît de la phrase. *Critère* : plus aucune
   correspondance de ce nom dans le dépôt hors programme.
6. **Vérification d'ensemble**, puis journal, reprise, commit et poussée. La poussée est nécessaire : les carnets
   ne publient que ce que GitHub a reçu, et la copie du soir tourne à 23 h 30.

## Ce qui pourrait casser ailleurs

- **Deux règles d'écriture du fork s'y opposent en apparence** : « un épisode publié ne se réécrit pas, sauf erreur
  de fait » et « l'historique ne se récrit pas » pour le journal. Elles protègent le récit, pas une adresse ; et
  l'ordre de l'humain est explicite. Les deux exceptions sont notées dans le journal avec leur raison.
- **La version de Gulliver ne bouge pas** : CLAUDE.md dit que les commits qui ne touchent que la doc du fork, le
  journal ou le blog ne changent pas la version. Donc pas de `bump_version`, et pas de section de notes de version.
- **Aucun test ne peut casser** : aucun fichier de programme n'est touché. Inutile de lancer le test complet.
- **Le mot-clé « sitelog »** reste la façon de retrouver l'adresse ; la commande qui la lit est dans CLAUDE.md et
  n'est pas touchée.

## La limite, dite franchement

**L'historique de git garde ces lignes**, et le dépôt est public. Ce retrait les ôte des carnets et de l'état
courant du dépôt, pas des anciens commits. Les effacer de l'historique demanderait de le réécrire et de pousser en
force, ce que les règles du fork interdisent, et ce qui casserait tous les clones. Le gain réel est donc : plus
rien à lire dans les carnets ni dans les fichiers d'aujourd'hui, pour un visiteur qui ne fouille pas l'historique.
Une IP privée n'est de toute façon pas joignable depuis l'extérieur : ce qu'elle livre, c'est la topologie.

## Critères vérifiables

1. `grep -rE "192\.168\.1\.[0-9]+" docs logs blog` : plus aucune adresse réelle, seulement les exemples fictifs.
2. Le nom de l'équipe Access n'apparaît plus dans `docs`, `logs` ni `blog`.
3. Les fichiers de programme sont intacts : `git diff --name-only` ne liste que des `.md`.
4. Les plages RFC 1918 du programme sont intactes (`gulliver/host/web_access.h`, `relay.cpp`).
5. Aucune phrase rendue fausse ou boiteuse : chaque ligne modifiée est relue entière.
6. Le journal et la reprise disent ce qui a été retiré, et les deux exceptions aux règles d'écriture.

## À signaler à l'humain, hors périmètre

- **`gulliver/web/js/service_reseau.js:49`** : la fiche du réglage réseau affiche en exemple l'adresse réelle du M2,
  l'adresse réelle du M2, dans l'interface. C'est du **programme** : non touché, puisque l'humain l'a exclu.
- **miaou** : 2 occurrences d'IP dans `logs/reprise.md` et `logs/journal-modifications.md` de l'autre dépôt,
  publiées sur `miaou-docs.tortuetech.com`. Autre dépôt, à traiter là-bas.

---

## Les trois relectures

**Première relecture — ce qu'elle a supprimé.** Le plan retirait d'abord « toutes les mentions de Cloudflare », au
mot. Supprimé : la doc en deviendrait fausse et le composant `cloudflare/` indocumentable, alors que l'hébergement
Cloudflare se lit en une commande (`dig`, `curl -I`) et n'est donc pas un secret. Le critère devient
l'exploitabilité — ce qu'un inconnu peut en tirer —, ce qui ramène le volet Cloudflare à une seule chose : le nom
de l'équipe Access. Supprimée aussi l'idée de corriger `www/` : il est reconstruit chaque soir depuis GitHub, un
changement y serait effacé le soir même.

**Deuxième relecture — ce qu'elle a ajouté.** Le tableau de tri, parce que sans lui le `grep` suivant aurait
emporté les plages RFC 1918 du programme et cassé la détection de réseau privé ; la vérification des noms de compte
et des adresses MAC, qui aurait été plus grave qu'une IP si elle avait trouvé quelque chose (elle n'a rien trouvé) ;
la section « la limite, dite franchement » sur l'historique public, parce qu'annoncer un retrait sans dire ce qu'il
ne couvre pas donnerait une fausse sécurité ; et la note sur `service_reseau.js`, qui expose la même adresse dans
l'interface mais que le périmètre exclut — la taire reviendrait à la cacher.

**Troisième relecture — ce qu'elle a changé.** Le sort des **ports**. Je les retirais avec les adresses ; ils
restent : sans adresse, un numéro de port ne désigne rien, et la doc d'installation en a besoin pour être utilisable.
Changé aussi le traitement de la ligne SSH de `nuit-2026-11-19.md` : y mettre `<adresse du Mac>` n'aurait rien dit
de plus que « le M2 », déjà nommé dans la phrase — l'adresse part sans remplacement. Enfin, l'ordre des étapes
suit maintenant le nombre d'occurrences décroissant, pour que la vérification d'ensemble porte sur un reste de plus
en plus petit, au lieu de mélanger doc et blog au hasard.
