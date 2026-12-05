// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
/*
    Le maître de l'atelier (fork pour macOS, 2026-12-04, étape 1 de « instruire l'apprenti ») : le grand modèle écrit
    lui-même ce que son apprenti apprendra.

        atelier_maitre questions grand.gguf themes.txt questions.txt [par_theme=10]
        atelier_maitre reponses  grand.gguf questions.txt lecons.bin [tokens=400] [debut=0] [nombre=0]

    « questions » : pour chaque thème de themes.txt, le modèle propose par_theme questions variées qu'un utilisateur
    poserait (en français, ou en anglais pour un thème marqué « [en] ») ; une question par ligne dans questions.txt.
    « reponses » : pour chaque question, le prompt rendu avec le format de discussion du modèle, puis sa réponse
    gloutonne (le token le plus probable, celui que l'apprenti doit deviner pour qu'une étape le garde), au plus
    tokens tokens.  lecons.bin reçoit, à la suite, une leçon par question (ajoutée en fin de fichier : une génération
    interrompue reprend avec debut) :

        uint32 tokens du prompt, uint32 tokens de la réponse, puis les int32 du prompt et de la réponse,

    les tokens étant ceux du grand modèle (le token de fin compris quand la réponse s'arrête d'elle-même).  Aucune
    conversation de l'utilisateur n'entre : seulement les thèmes du fichier et ce que le modèle en tire.  Les deux
    commandes écrivent plusieurs séquences à la fois sur le GPU (8, la taille des passes de plusieurs tokens).
*/

#include <algorithm>
#include <chrono>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <memory>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

#include "../common/gguf_reader.h"
#include "../engine/chat_format.h"
#include "../engine/cpu_runtime.h"
#include "../engine/hf_tokenizer.h"
#include "../engine/metal_device.h"
#include "../engine/model_config.h"
#include "../engine/model_file.h"
#include "../engine/thread_pool.h"

using namespace gulliver;

namespace
{
    using clock_type = std::chrono::steady_clock;

    // Le grand modèle, sur le GPU.
    struct maitre
    {
        std::shared_ptr<model_file> file;
        model_config cfg;
        hf_tokenizer tok;
        std::unique_ptr<chat_format> format;
        std::unique_ptr<cpu_runtime> rt;
        std::vector<int> stops;
        std::vector<float> logits;
        // Les questions rendues avec le raisonnement ouvert (commande reponses-raisonnees), pour un apprenti qui
        // doit aussi deviner les raisonnements du modèle.
        bool raisonnement = false;

        maitre(const char* path, thread_pool& pool, metal_device& gpu, long context, long sequences)
        {
            {
                gguf_reader g(path);
                tok.load_from_gguf(g);
            }
            file = std::make_shared<model_file>(path);
            cfg = read_model_config(*file);
            const size_t per_token = 2 * static_cast<size_t>(cfg.n_layers) * static_cast<size_t>(cfg.n_kv_heads)
                * kv_row_bytes(kv_format::f16, cfg.head_dim);
            rt = std::make_unique<cpu_runtime>(file, cfg, pool,
                per_token * static_cast<size_t>((context + 512) * sequences), 256, kv_format::f16);
            rt->set_gpu_prompts(24, context + 64);
            rt->set_gpu(gpu, [](int, const std::string& m) { std::fprintf(stderr, "%s\n", m.c_str()); });
            rt->check_gpu();
            file->warm_up(false);
            format = chat_format::detect(tok, cfg.chat_template);
            stops = format->stop_tokens();
            if (tok.eos_id() >= 0) stops.push_back(tok.eos_id());
        }

        bool stop(int t) const { return std::find(stops.begin(), stops.end(), t) != stops.end(); }

        std::vector<int> prompt(const std::string& question)
        {
            std::vector<chat_message> messages(1);
            messages[0].role = "user";
            messages[0].content = question;
            render_options opt;
            current_dates(opt);
            opt.reasoning = raisonnement && format->supports_reasoning();
            std::vector<prompt_piece> pieces;
            format->render(messages, opt, pieces);
            return chat_format::tokenize(tok, pieces);
        }

        int argmax(long row) const
        {
            const float* p = logits.data() + row * cfg.vocab;
            return static_cast<int>(std::max_element(p, p + cfg.vocab) - p);
        }
    };

    // Une réponse en cours d'écriture.
    struct place
    {
        int seq = -1;
        size_t question = 0;
        std::vector<int> prompt, reponse;
        int next = -1;
    };

    /*
        Écrit la réponse gloutonne de chaque question, sequences à la fois ; done(question, prompt, réponse) reçoit
        chacune dès qu'elle est finie (fin du modèle, ou max_new tokens).
    */
    template <typename F>
    void ecrire(maitre& m, const std::vector<std::string>& questions, long max_new, long sequences, F done)
    {
        std::vector<place> places;
        size_t suivante = 0;
        auto remplir = [&]() {
            while (static_cast<long>(places.size()) < sequences && suivante < questions.size())
            {
                place p;
                p.question = suivante++;
                p.prompt = m.prompt(questions[p.question]);
                p.seq = m.rt->create_sequence();
                if (!m.rt->reserve_sequence(p.seq, static_cast<long>(p.prompt.size()) + max_new + 2))
                    throw std::runtime_error("atelier_maitre: no room for the keys and values");
                for (size_t i = 0; i < p.prompt.size(); i += 512)
                {
                    const long n = static_cast<long>(std::min<size_t>(512, p.prompt.size() - i));
                    forward_batch b;
                    b.tokens.assign(p.prompt.begin() + static_cast<long>(i), p.prompt.begin() + static_cast<long>(i) + n);
                    b.segments.push_back({ p.seq, 0, n });
                    b.logit_rows.push_back(n - 1);
                    m.rt->forward(b, m.logits);
                }
                p.next = m.argmax(0);
                places.push_back(std::move(p));
            }
        };
        remplir();
        while (!places.empty())
        {
            // Les réponses finies sortent : fin du modèle ou longueur atteinte.
            for (size_t i = 0; i < places.size();)
            {
                place& p = places[i];
                const bool fin = m.stop(p.next);
                if (fin || static_cast<long>(p.reponse.size()) >= max_new)
                {
                    if (fin) p.reponse.push_back(p.next);
                    done(p.question, p.prompt, p.reponse);
                    m.rt->release_sequence(p.seq);
                    places.erase(places.begin() + static_cast<long>(i));
                }
                else
                    ++i;
            }
            remplir();
            if (places.empty()) break;
            // Une étape : le token suivant de chaque réponse, toutes dans la même passe.
            forward_batch b;
            for (size_t i = 0; i < places.size(); ++i)
            {
                place& p = places[i];
                p.reponse.push_back(p.next);
                b.tokens.push_back(p.next);
                b.segments.push_back({ p.seq, static_cast<long>(i), 1 });
                b.logit_rows.push_back(static_cast<long>(i));
            }
            m.rt->forward(b, m.logits);
            for (size_t i = 0; i < places.size(); ++i) places[i].next = m.argmax(static_cast<long>(i));
        }
    }

    std::vector<std::string> lignes(const char* path)
    {
        std::ifstream in(path);
        if (!in) throw std::runtime_error(std::string("cannot read ") + path);
        std::vector<std::string> out;
        for (std::string line; std::getline(in, line);)
        {
            while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) line.pop_back();
            if (!line.empty() && line[0] != '#') out.push_back(line);
        }
        return out;
    }

    // Une ligne de la liste du modèle, sans sa numérotation ni ses puces ; vide si elle n'est pas une question.
    std::string nettoyer(std::string s)
    {
        size_t i = 0;
        while (i < s.size() && (std::isdigit(static_cast<unsigned char>(s[i])) || s[i] == '.' || s[i] == ')'
               || s[i] == '-' || s[i] == '*' || s[i] == ' ' || s[i] == '\t'))
            ++i;
        s = s.substr(i);
        while (!s.empty() && (s.back() == ' ' || s.back() == '\r')) s.pop_back();
        if (s.size() >= 2 && s.front() == '"' && s.back() == '"') s = s.substr(1, s.size() - 2);
        // Une question ou une demande (« Écris… ») ; pas une ligne d'en-tête (« Voici les questions : »).
        if (s.size() < 20 || s.size() > 400 || s.back() == ':') return {};
        if (s.rfind("Voici", 0) == 0 || s.rfind("Here", 0) == 0 || s.rfind("Sure", 0) == 0) return {};
        if (s.find("**") != std::string::npos || s.find('\t') != std::string::npos) return {};
        return s;
    }
}

int main(int argc, char** argv)
{
    try
    {
        const std::string commande = argc > 1 ? argv[1] : "";
        if (argc < 5 || (commande != "questions" && commande != "reponses" && commande != "reponses-raisonnees"))
        {
            std::printf("usage: atelier_maitre questions grand.gguf themes.txt questions.txt [par_theme=10]\n"
                        "       atelier_maitre reponses grand.gguf questions.txt lecons.bin [tokens=400] [debut=0] [nombre=0]\n"
                        "       atelier_maitre reponses-raisonnees ... (the same, with the reasoning of the model open)\n");
            return 2;
        }
        std::string why;
        std::unique_ptr<metal_device> gpu = metal_device::open(why);
        if (!gpu) { std::printf("no GPU: %s\n", why.c_str()); return 1; }
        thread_pool pool(static_cast<int>(std::thread::hardware_concurrency()));
        const long sequences = metal_device::max_tokens;
        const auto t0 = clock_type::now();

        if (commande == "questions")
        {
            const long par_theme = argc > 5 ? std::atol(argv[5]) : 10;
            maitre m(argv[2], pool, *gpu, 2048, sequences);
            std::vector<std::string> themes = lignes(argv[3]), demandes;
            for (const std::string& t : themes)
            {
                const bool en = t.rfind("[en] ", 0) == 0;
                const std::string sujet = en ? t.substr(5) : t;
                demandes.push_back("Write " + std::to_string(par_theme) + " varied and precise questions that a user "
                    "could ask an AI assistant about the following topic: " + sujet + ". Mix practical questions, "
                    "requests for explanations, small tasks (write, summarize, compare, fix, give examples) and "
                    "questions for beginners and for experts. Write them in " + (en ? "English" : "French")
                    + ", one per line, without numbering and without any other text.");
            }
            std::ofstream out(argv[4], std::ios::trunc);
            long total = 0;
            ecrire(m, demandes, 900, sequences,
                [&](size_t q, const std::vector<int>&, const std::vector<int>& rep) {
                    std::vector<int> texte(rep);
                    if (!texte.empty() && m.stop(texte.back())) texte.pop_back();
                    const std::string s = m.tok.decode(texte);
                    size_t debut = 0;
                    while (debut < s.size())
                    {
                        size_t fin = s.find('\n', debut);
                        if (fin == std::string::npos) fin = s.size();
                        const std::string l = nettoyer(s.substr(debut, fin - debut));
                        if (!l.empty()) { out << l << '\n'; ++total; }
                        debut = fin + 1;
                    }
                    out.flush();
                    std::fprintf(stderr, "theme %zu/%zu: %ld questions so far\n", q + 1, themes.size(), total);
                });
            std::printf("%ld questions from %zu themes in %.0f s\n", total, themes.size(),
                        std::chrono::duration<double>(clock_type::now() - t0).count());
            return 0;
        }

        const long max_new = argc > 5 ? std::atol(argv[5]) : 400;
        const long debut = argc > 6 ? std::atol(argv[6]) : 0;
        const long nombre = argc > 7 ? std::atol(argv[7]) : 0;
        std::vector<std::string> questions = lignes(argv[3]);
        if (debut > 0) questions.erase(questions.begin(), questions.begin() + std::min<long>(debut, static_cast<long>(questions.size())));
        if (nombre > 0 && nombre < static_cast<long>(questions.size())) questions.resize(static_cast<size_t>(nombre));
        maitre m(argv[2], pool, *gpu, 2048 + max_new, sequences);
        m.raisonnement = commande == "reponses-raisonnees";
        if (m.raisonnement && !m.format->supports_reasoning())
            throw std::runtime_error("the model does not reason");
        std::ofstream out(argv[4], std::ios::binary | std::ios::app);
        if (!out) throw std::runtime_error(std::string("cannot write ") + argv[4]);
        long faites = 0, tokens = 0;
        ecrire(m, questions, max_new, sequences,
            [&](size_t, const std::vector<int>& prompt, const std::vector<int>& rep) {
                const uint32_t np = static_cast<uint32_t>(prompt.size()), nr = static_cast<uint32_t>(rep.size());
                out.write(reinterpret_cast<const char*>(&np), 4);
                out.write(reinterpret_cast<const char*>(&nr), 4);
                out.write(reinterpret_cast<const char*>(prompt.data()), static_cast<std::streamsize>(np * 4));
                out.write(reinterpret_cast<const char*>(rep.data()), static_cast<std::streamsize>(nr * 4));
                out.flush();
                ++faites;
                tokens += nr;
                if (faites % 50 == 0)
                {
                    const double s = std::chrono::duration<double>(clock_type::now() - t0).count();
                    std::fprintf(stderr, "%ld/%zu answers, %ld tokens, %.0f tokens/s\n", faites, questions.size(),
                                 tokens, tokens / s);
                }
            });
        const double s = std::chrono::duration<double>(clock_type::now() - t0).count();
        std::printf("%ld answers, %ld tokens written in %.0f s (%.0f tokens/s)\n", faites, tokens, s, tokens / s);
        return 0;
    }
    catch (const std::exception& e)
    {
        std::printf("atelier_maitre: %s\n", e.what());
        return 1;
    }
}
