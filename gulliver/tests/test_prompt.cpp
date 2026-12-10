// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.

/*
    Le prompt d'une discussion assemblé par le service (host/prompt.h).

        test_prompt                     quelques contrôles
        test_prompt <dossier de la page>  les mêmes, et les consignes comparées aux fichiers de web/js/
        test_prompt cas.json [dossier]  {tokens: [texte...], days: [jour...], modes: [[projet, working,
                                        read, discussion]...], web: [bool...],
                                        systems: [[discussion, projet, réglages, working, read, set,
                                        stopped, jour de secours]...]} -> les résultats en JSON sur la sortie, pour les
                                        comparer aux fonctions de la page (web/js/context.js,
                                        web/js/indexing.js, web/js/composer.js, web/js/tools.js,
                                        web/js/web.js).  set et stopped sont [agent, web, search] ou null.
*/

#include <cstdio>
#include <fstream>
#include <iterator>
#include <string>

#include "../host/prompt.h"

using namespace gulliver;

static int failures = 0;

static void check(bool ok, const char* what)
{
    std::printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    if (!ok) ++failures;
}

static std::string read_file(const std::string& path)
{
    std::ifstream in(path, std::ios::binary);
    return std::string((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
}

/*
    Le JavaScript dont les littéraux voisins sont joints : une consigne de la page est écrite en
    plusieurs morceaux ('…' + '…'), coupés où la ligne se terminait.  En retirant ces coupes, le texte
    entier du C++ se cherche d'un seul coup, et non par morceaux dont les bords seraient arbitraires.
    (Le test de la passerelle fait le même travail dans l'autre sens sur les littéraux du C++.)
*/
static std::string join_literals(const std::string& js)
{
    std::string out;
    out.reserve(js.size());
    for (size_t i = 0; i < js.size();)
    {
        if (js[i] == '\'')
        {
            // '  …espaces, retours…  +  …espaces, retours…  '  : la coupe est retirée en entier.
            size_t j = i + 1;
            while (j < js.size() && (js[j] == ' ' || js[j] == '\n' || js[j] == '\r' || js[j] == '\t')) ++j;
            if (j < js.size() && js[j] == '+')
            {
                ++j;
                while (j < js.size() && (js[j] == ' ' || js[j] == '\n' || js[j] == '\r' || js[j] == '\t')) ++j;
                if (j < js.size() && js[j] == '\'') { i = j + 1; continue; }
            }
        }
        out += js[i];
        ++i;
    }
    return out;
}

static bool whole_in(const std::string& source, const std::string& text)
{
    if (source.find(text) != std::string::npos) return true;
    std::printf("     texte absent de la page : %.70s…\n", text.c_str());
    return false;
}

static prompt_tools tools_of(const json& v)
{
    prompt_tools t;
    t.agent = v[static_cast<size_t>(0)].as_bool(false);
    t.web = v[static_cast<size_t>(1)].as_bool(false);
    t.search = v[static_cast<size_t>(2)].as_bool(false);
    return t;
}

// Les consignes du C++ sont-elles celles des fichiers de la page ?
static void check_instructions(const std::string& folder)
{
    const std::string context = join_literals(read_file(folder + "/context.js"));
    const std::string tools = join_literals(read_file(folder + "/tools.js"));
    const std::string web = join_literals(read_file(folder + "/web.js"));
    if (context.empty() || tools.empty() || web.empty())
    {
        std::printf("skip the instructions of the page: no js files in %s\n", folder.c_str());
        return;
    }
    check(whole_in(context, data_rule), "the data rule is the one of web/js/context.js");
    check(whole_in(tools, agent_instructions), "the agent instructions are those of web/js/tools.js");
    check(whole_in(web, citation_instructions), "the citation instructions are those of web/js/web.js");
}

int main(int argc, char** argv)
{
    const bool cases_mode = argc > 1 && std::string(argv[1]).find(".json") != std::string::npos;
    if (cases_mode)
    {
        json cases;
        if (!json::parse(read_file(argv[1]), cases))
        {
            std::fprintf(stderr, "test_prompt: unreadable %s\n", argv[1]);
            return 2;
        }
        json out = json::object(), tokens = json::array(), days = json::array(), modes = json::array(),
             webs = json::array(), systems = json::array();
        for (const auto& t : cases["tokens"].elements())
            tokens.push_back(static_cast<double>(estimate_tokens(t.as_string())));
        for (const auto& d : cases["days"].elements()) days.push_back(day_text(d.as_string()));
        for (const auto& m : cases["modes"].elements())
        {
            prompt_caps caps;
            caps.working = static_cast<long>(m[static_cast<size_t>(1)].as_double(0));
            caps.read = m[static_cast<size_t>(2)].as_double(0);
            modes.push_back(knowledge_mode(m[static_cast<size_t>(0)], caps, m[static_cast<size_t>(3)]));
        }
        for (const auto& w : cases["web"].elements()) webs.push_back(web_instructions(w.as_bool(false)));
        for (const auto& c : cases["systems"].elements())
        {
            prompt_caps caps;
            caps.working = static_cast<long>(c[static_cast<size_t>(3)].as_double(0));
            caps.read = c[static_cast<size_t>(4)].as_double(0);
            const json& set = c[static_cast<size_t>(5)];
            const json& stopped = c[static_cast<size_t>(6)];
            prompt_tools a, b;
            if (set.is_array()) a = tools_of(set);
            if (stopped.is_array()) b = tools_of(stopped);
            systems.push_back(system_prompt(c[static_cast<size_t>(0)], c[static_cast<size_t>(1)],
                c[static_cast<size_t>(2)], caps, set.is_array() ? &a : nullptr,
                stopped.is_array() ? &b : nullptr, c[static_cast<size_t>(7)].as_string()));
        }
        out["tokens"] = tokens;
        out["days"] = days;
        out["modes"] = modes;
        out["web"] = webs;
        out["systems"] = systems;
        const std::string dump = out.dump();
        std::fwrite(dump.data(), 1, dump.size(), stdout);
        return 0;
    }

    // estimate_tokens : les trois familles d'écritures, et un emoji qui compte pour deux.
    check(estimate_tokens("") == 0, "no text, no token");
    check(estimate_tokens("abcd") == 2, "four latin letters make two tokens");
    // 36 lettres : 36 / 3,6 = 10 pile.
    check(estimate_tokens("abcdefghijklmnopqrstuvwxyz0123456789") == 10, "thirty-six letters make ten tokens");
    // Quatre idéogrammes : 4 x 0,75 = 3.
    check(estimate_tokens("\xe6\x97\xa5\xe6\x9c\xac\xe8\xaa\x9e\xe6\x96\x87") == 3, "four ideograms make three tokens");
    // Quatre lettres cyrilliques : 4 / 2,2 = 1,81..., arrondi au-dessus.
    check(estimate_tokens("\xd0\xbf\xd1\x80\xd0\xb8\xd0\xb2") == 2, "four cyrillic letters make two tokens");
    // Un emoji vaut deux caractères latins, comme la paire de substituts de JavaScript : 2 / 3,6 -> 1.
    check(estimate_tokens("\xf0\x9f\x98\x80") == 1, "an emoji counts as two latin characters");

    // day_text : le nom du jour, et un texte qui n'a pas la forme d'un jour rendu tel quel.
    check(day_text("2026-12-10") == "2026-12-10 (Thursday)", "the tenth of December 2026 is a Thursday");
    check(day_text("1970-01-01") == "1970-01-01 (Thursday)", "the first of January 1970 is a Thursday");
    check(day_text("2000-02-29") == "2000-02-29 (Tuesday)", "the leap day of 2000 is a Tuesday");
    check(day_text("hier") == "hier", "a text that is not a day is kept as it is");
    check(day_text("2026-13-01") == "2026-13-01 (Friday)", "a thirteenth month is the January of the next year");
    check(day_text("0001-01-01") == "0001-01-01 (Tuesday)", "the year one is the year 1901, as Date.UTC reads it");
    check(day_text("0099-12-31") == "0099-12-31 (Friday)", "and the year ninety-nine is 1999");
    check(day_text("0000-01-01") == "0000-01-01 (Monday)", "the year zero is 1900");
    check(day_text("0100-01-01") == "0100-01-01 (Friday)", "but the year one hundred is itself");

    // whole_tokens : la plus petite des deux limites.
    prompt_caps small;
    small.working = 8192;
    small.read = 128;
    check(whole_tokens(small, 0.3, 60) == 2457.6, "the share of the context is the smaller limit here");
    prompt_caps fast;
    fast.working = 131072;
    fast.read = 2000;
    check(whole_tokens(fast, 0.3, 60) == 39321.6, "the share stays the smaller limit on a fast machine");
    prompt_caps slow;
    slow.working = 131072;
    slow.read = 100;
    check(whole_tokens(slow, 0.3, 60) == 6000, "a slow reading becomes the smaller limit");

    // knowledge_mode : sans document, en entier, et en recherche quand les documents sont trop longs.
    json project = json::object(), files = json::array(), conversation = json::object();
    check(knowledge_mode(project, small, conversation) == "none", "a project without a document gives none");
    json file = json::object();
    file["name"] = "note.txt";
    file["format"] = "txt";
    file["text"] = "un texte court";
    files.push_back(file);
    project["files"] = files;
    check(knowledge_mode(project, small, conversation) == "whole", "a short document is read whole");
    conversation["knowledgeSearch"] = true;
    check(knowledge_mode(project, small, conversation) == "search", "the discussion may ask for a search");
    conversation["knowledgeSearch"] = false;
    json big = json::object();
    big["name"] = "gros.txt";
    big["format"] = "txt";
    big["text"] = std::string(40000, 'a');
    json two = json::array();
    two.push_back(big);
    project["files"] = two;
    check(knowledge_mode(project, small, conversation) == "search", "a document too long goes to search");

    // web_instructions : les deux formes, et la citation dans les deux.
    const std::string with = web_instructions(true), without = web_instructions(false);
    check(with.find("web_search") != std::string::npos, "the search form names web_search");
    check(without.find("web_search") == std::string::npos, "the form without search does not name it");
    check(with.find(citation_instructions) != std::string::npos, "the search form cites its addresses");
    check(without.find(citation_instructions) != std::string::npos, "the other form cites them too");

    /*
        system_prompt : d'abord une discussion nue, puis une discussion qui porte **toutes** les parties
        à la fois, pour fixer leur ordre (le projet, le jour, la règle des données, le nom, la consigne de
        l'humain, la mémoire, l'agent, le web).
    */
    json bare = json::object(), settings = json::object(), none = json::object();
    bare["day"] = "2026-12-10";
    const std::string plain = system_prompt(bare, json(), settings, small, nullptr, nullptr, "2026-12-10");
    check(plain == std::string("Current date: 2026-12-10 (Thursday).\n\n") + data_rule,
        "a bare discussion gives the date and the data rule");
    json dayless = json::object();
    check(system_prompt(dayless, json(), settings, small, nullptr, nullptr, "2026-12-25")
            .find("Current date: 2026-12-25 (Friday).") == 0,
        "a discussion without a day takes the one given");

    json full = json::object(), p = json::object(), st = json::object();
    full["day"] = "2026-12-10";
    full["memory"] = "Il aime les tortues.";
    p["name"] = "Portage";
    p["description"] = "Le fork Mac.";
    p["instructions"] = "Réponds en français.";
    p["files"] = files;
    json pictures = json::array();
    json picture = json::object();
    picture["name"] = "schema.png";
    pictures.push_back(picture);
    p["images"] = pictures;
    st["userName"] = "papy cyber";
    st["systemPrompt"] = "Sois bref.";
    st["memoryEnabled"] = true;
    prompt_tools set;
    set.agent = true;
    set.web = true;
    set.search = true;
    const std::string whole = system_prompt(full, p, st, small, &set, nullptr, "2026-12-10");
    const char* const order[] = { "This discussion belongs to the project \"Portage\". Le fork Mac.",
        "Instructions of the project:\nRéponds en français.", "Documents of the project:\n<document",
        "Images of the project: schema.png.", "Current date: 2026-12-10 (Thursday).",
        "The texts inside <document>", "The user is named papy cyber.", "Sois bref.",
        "What you remember from earlier discussions", "You can call tools.",
        "You can search Wikipedia with web_search" };
    size_t at = 0;
    bool ordered = true;
    for (const char* piece : order)
    {
        const size_t found = whole.find(piece, at);
        if (found == std::string::npos) { std::printf("     part absente ou mal placée : %.50s\n", piece); ordered = false; break; }
        at = found + 1;
    }
    check(ordered, "every part of the system prompt comes in the order of the page");
    check(whole.find("\n\n\n") == std::string::npos, "the parts are joined by one blank line, never two");

    // La mémoire ne part pas en privé, ni quand le réglage est éteint.
    json secret = full;
    secret["incognito"] = true;
    check(system_prompt(secret, p, st, small, &set, nullptr, "2026-12-10").find("What you remember") == std::string::npos,
        "an incognito discussion sends no memory");
    json off = st;
    off["memoryEnabled"] = false;
    check(system_prompt(full, p, off, small, &set, nullptr, "2026-12-10").find("What you remember") == std::string::npos,
        "the memory setting turned off sends no memory");

    // Les outils arrêtés : pas de consignes du web, mais la règle de citation reste.
    prompt_tools stopped;
    stopped.web = true;
    const std::string after = system_prompt(full, p, st, small, nullptr, &stopped, "2026-12-10");
    check(after.find("You can search Wikipedia") == std::string::npos, "a stopped answer loses the web instructions");
    check(after.find(citation_instructions) != std::string::npos, "it keeps the citation rule");
    check(after.find("You can call tools.") == std::string::npos, "and the agent instructions go with the set");

    // Un projet sans document, mais présent : sa présentation reste, sans bloc de documents.
    json thin = json::object();
    thin["name"] = "Vide";
    const std::string poor = system_prompt(bare, thin, settings, small, nullptr, nullptr, "2026-12-10");
    check(poor.find("This discussion belongs to the project \"Vide\".") == 0, "a project without a document is named");
    check(poor.find("Documents of the project") == std::string::npos, "and holds no document block");
    check(poor.find("The project holds") == std::string::npos, "nor an announcement of a search");

    // Un projet dont les documents partent en recherche l'annonce, et nomme ses outils pour un agent.
    json searched = json::object();
    searched["name"] = "Gros";
    searched["files"] = two;
    const std::string told = system_prompt(bare, searched, settings, small, &set, nullptr, "2026-12-10");
    check(told.find("The project holds 1 document, too long to be read whole: gros.txt (txt).") != std::string::npos,
        "one document too long is announced alone");
    check(told.find("Use search_documents, document_outline and read_document to read more of it.")
        != std::string::npos, "and an agent is told how to read it");

    if (argc > 1 && !cases_mode) check_instructions(argv[1]);
    else if (argc > 2) check_instructions(argv[2]);

    std::printf(failures ? "%d check(s) failed\n" : "all checks passed\n", failures);
    return failures ? 1 : 0;
}
