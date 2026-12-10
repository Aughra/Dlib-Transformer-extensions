// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
#ifndef GULLIVER_HOST_PROMPT_H_
#define GULLIVER_HOST_PROMPT_H_

/*
    Le prompt d'une discussion, assemblé par le service (morceau 9 de docs/inventaire-javascript.md), à
    l'identique de la page qui le fait (web/js/context.js) :
      - estimate_tokens : les tokens d'un texte estimés d'après ses caractères, le budget de la page ;
      - whole_tokens : les tokens des documents qu'un modèle lit en entier ;
      - knowledge_mode : « none », « whole » ou « search », selon que les documents du projet tiennent ;
      - day_text : un jour avec son nom en anglais (« 2026-12-10 (Thursday) ») ;
      - system_prompt : le message système, celui qui ne change pas d'une question à la suivante.
    Les textes des consignes sont ceux de la page, mot pour mot : un espace de différence change le prompt,
    et test_prompt les compare aux fichiers de la page quand on lui donne son dossier.
    Les longueurs se comptent comme en JavaScript, en unités UTF-16 (voir titles.h) ; as_data et as_attr,
    dont le message système se sert, sont dans spotlight.h.
*/

#include <map>
#include <set>
#include <string>

#include "../common/json.h"

namespace gulliver
{
    /*
        Les tokens d'un texte, estimés d'après ses caractères, comme la page les compte : 3,6 caractères par
        token dans les alphabets latins (tout ce qui est sous U+0370), trois tokens pour quatre caractères
        pour les kana, les idéogrammes et le hangul (U+3040–U+30FF, U+3400–U+9FFF, U+AC00–U+D7AF,
        U+F900–U+FAFF), et 2,2 caractères par token pour les autres écritures.  Un caractère hors du plan de
        base (un emoji) compte pour **deux** caractères latins, comme la paire de substituts que voit
        JavaScript.  C'est un budget, non un compte : la route /gulliver/v1/count, elle, passe par le
        tokenizer du modèle.
    */
    long estimate_tokens(const std::string& text);

    // Les capacités d'un modèle dont le prompt a besoin : son contexte de travail et sa vitesse de lecture.
    struct prompt_caps
    {
        long working = 8192;
        double read = 128;
    };

    // Les tokens des documents qu'un modèle aux capacités caps lit en entier, dans leur part et leur temps.
    double whole_tokens(const prompt_caps& caps, double share, double seconds);

    /*
        Comment les documents d'un projet arrivent au modèle : « none » sans document, « search » quand la
        discussion le demande (knowledgeSearch) ou qu'ils ne tiennent pas dans leur part du contexte, et
        « whole » quand ils y tiennent.  project et conversation sont les objets de la page.
    */
    std::string knowledge_mode(const json& project, const prompt_caps& caps, const json& conversation);

    // Un jour « AAAA-MM-JJ » suivi de son nom en anglais ; le texte tel quel s'il n'a pas cette forme.
    std::string day_text(const std::string& day);

    // Les consignes du message système, mot pour mot celles de la page.
    extern const char* const data_rule;              // dataRule de web/js/context.js
    extern const char* const agent_instructions;     // agentInstructions de web/js/tools.js
    extern const char* const citation_instructions;  // citationInstructions de web/js/web.js
    // Les consignes des outils web, avec ou sans recherche (instructions de web/js/web.js).
    std::string web_instructions(bool search);

    /*
        Ce que le message système prend de la page et que le service ne déduit pas : les réglages
        (userName, systemPrompt, memoryEnabled) et le jeu d'outils de la question.  Le **jour** est
        toujours une entrée, jamais celui de la machine : la page peut tourner dans un autre fuseau que le
        Mac.
    */
    struct prompt_tools
    {
        bool agent = false, web = false, search = false;
    };

    /*
        Le message système d'une discussion : le projet et ses documents d'abord, que les discussions du
        projet partagent, puis le jour où elle a commencé, la règle des contenus donnés au modèle (R34 du
        guide ANSSI-PA-119), le nom de l'utilisateur, la consigne de l'humain, la mémoire telle qu'elle
        était alors, et les consignes des outils pour finir.  Les parties sont jointes par une ligne vide.
        today est le jour à écrire quand la discussion n'en porte pas (le « c.day || today() » de la page) :
        c'est une entrée, pour que le service ne lise pas l'horloge du Mac à la place de celle du navigateur.
        conversation, project et settings sont les objets de la page (project nul ou vide quand la
        discussion n'a pas de projet, ou que son projet a été supprimé).  set porte les outils de la
        question ; quand il est nul (la dernière étape d'une réponse dont les outils se sont arrêtés),
        stopped garde les règles de citation si les étapes d'avant avaient le web.
    */
    std::string system_prompt(const json& conversation, const json& project, const json& settings,
        const prompt_caps& caps, const prompt_tools* set, const prompt_tools* stopped,
        const std::string& today);

    /*
        Les images que porte une requête (media de la page).  read dit que le modèle les lit.  urls donne
        l'URL de données d'une image par son identifiant ; une clé absente est le « null » de la page, et
        l'image reçoit alors son nom.  placeholders est la variante des estimations (estimateMedia de
        web/js/context.js) : **toute** image rend une URL vide, qui n'est pas nulle, si bien que l'image
        compte sans porter ses données.
    */
    struct prompt_media
    {
        bool read = false;
        bool placeholders = false;
        std::map<std::string, std::string> urls;
    };

    /*
        Les raccourcissements que l'ajustement décide (cuts de web/js/generation.js, fitContext).  La page
        les tient dans une Map dont les clés sont tantôt des chaînes (une pièce jointe, une question),
        tantôt **des objets** (une étape, un appel d'outil) ; un objet ne traverse pas le JSON en gardant
        son identité, et ces deux-là sont donc désignés par leur position dans la discussion, comptée
        depuis contextStart comme api_messages la compte.
          - texts : par identifiant, les clés que la page a déjà en chaînes (a.id et m.id) ;
          - results : le résultat d'un appel, qui garde son début, par « message/étape/appel » ;
          - no_reasoning : les étapes qui perdent leur raisonnement, par « message/étape » (la page n'y met
            jamais qu'une longueur nulle : shortenOldest enlève un raisonnement en entier) ;
          - summary : la longueur gardée du résumé, -1 pour aucune coupe (le null de la page) ;
          - steps : les étapes les plus anciennes omises de la réponse en cours d'écriture.
        Un objet vide (aucune coupe) est le cas le plus fréquent : l'ajustement commence par là.
    */
    struct context_cuts
    {
        std::map<std::string, long> texts;
        std::map<std::string, long> results;
        std::set<std::string> no_reasoning;
        long summary = -1;
        long steps = 0;
    };

    // La clé de position d'une étape (« message/étape ») et d'un appel d'outil (« message/étape/appel »).
    std::string step_key(long message, long step);
    std::string call_key(long message, long step, long call);

    /*
        Le texte d'une question pour le modèle (userContent de web/js/context.js) : le jour où elle a été
        posée quand elle en porte un, ses documents joints (annoncés seulement quand ils sont trop longs
        pour être lus en entier), ses extraits, puis son texte.  cuts raccourcit les textes par leur fin.
        message est l'index de la question, compté depuis contextStart, pour les clés de cuts.
    */
    std::string user_content(const json& message, const context_cuts* cuts);

    /*
        Les messages d'une requête (apiMessages de web/js/context.js), la liste exacte que reçoit le
        moteur : le message système, puis les échanges depuis contextStart, le résumé de ceux qui sont
        partis en tête de la première question qui reste.  Les images d'une question passent avant son
        texte, les dix plus récentes de la discussion, parmi elles les images du projet trouvées pour
        chaque question ; un modèle qui ne lit pas les images, et une image que le navigateur n'a pas,
        reçoivent leurs noms.  L'ordre des clés de chaque message est celui de la page, parce que c'est
        l'ordre que le moteur reçoit.
    */
    json api_messages(const json& conversation, const std::string& system, const context_cuts* cuts,
        const prompt_media& media);
}

#endif  // GULLIVER_HOST_PROMPT_H_
