// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.

/*
    Les deux modèles appris du moteur (phase 2 de la fusion, étapes 2.5 et 2.6) comparés à ceux de dlib : le marqueur
    de séquences et le modèle des passages, lus des mêmes octets (les modèles compilés dans le moteur), doivent
    trouver les mêmes passages, au même octet, avec la même étiquette et la même confiance (au bit près), sur les
    textes du corpus du juge et sur des milliers de textes composés au hasard de données personnelles inventées.

        test_modeles_moteur [CORPUS] [graine] [--detail]

    Avec --detail, les trois premiers textes qui diffèrent sont écrits avec leurs passages des deux côtés.
*/

#include <cstdio>
#include <dirent.h>
#include <fstream>
#include <random>
#include <sstream>
#include <string>
#include <vector>

#include <dlib/base64.h>
#include <dlib/privacy.h>
#include <dlib/privacy/pii_recognizers.h>

#include "../engine/base/base64.h"
#include "../engine/zip/deflate.h"
#include "../engine/privacy/pii_recognizers.h"

#include PSEUDALIS_MODELS_HEADER

namespace
{
    std::string dlib_model(const std::string& text)
    {
        dlib::base64 coder;
        std::istringstream in(text);
        std::ostringstream packed;
        coder.decode(in, packed);
        return dlib::zlib_decompress(packed.str());
    }

    std::string psd_model(const std::string& text) { return psd::zlib_decompress(psd::base64_decode(text)); }

    template <typename A, typename B>
    bool same_spans(const std::vector<A>& a, const std::vector<B>& b)
    {
        if (a.size() != b.size()) return false;
        for (std::size_t i = 0; i < a.size(); ++i)
            if (a[i].begin != b[i].begin || a[i].end != b[i].end || a[i].label != b[i].label ||
                static_cast<int>(a[i].type) != static_cast<int>(b[i].type) || a[i].confidence != b[i].confidence)
                return false;
        return true;
    }

    const char* const fragments[] = {
        "Jean Dupont", "Marie-Claire Lefèvre", "M. Karim Benali", "Mme Camille Rousseau", "le Dr. Antoine Petit",
        "Léa Fontaine", "Hélène Garnier", "Thomas Moreau", "Paul Girard", "Sophie Martin", "lucie.bernard@laposte.net",
        "jean.dupont@exemple.fr", "06 12 34 56 78", "+33 1 42 68 53 00", "04 42 00 00 00", "07 98 76 54 32",
        "FR76 3000 6000 0112 3456 7890 189", "FR7630006000011234567890189", "BIC AGRIFRPP", "2 81 04 69 123 456 78",
        "SIRET 552 100 554 00025", "AB-123-CD", "192.168.1.24", "2001:db8::1", "12 rue de la Paix, 75002 Paris",
        "45 avenue Jean Jaurès, 69007 Lyon", "8 bis chemin des Vignes, 13100 Aix-en-Provence", "né le 03/04/1981",
        "le 15 mars 2024", "le 2 décembre 2025", "https://intranet.exemple.fr/dossiers/rousseau", "CHU de Bordeaux",
        "Facture n° 2025-0412", "permis 12AB34567", "adhérent 123456789", "Société Atelier Bois SARL", "Rennes",
        "Nantes", "Marseille", "Bonjour,", "Objet : demande de rendez-vous", "Je reste joignable au", "ou à",
        "Signature :", "Fait à", "nom;prenom;email", "Dupont;Jean;jean.dupont@exemple.fr;0612345678", "client:",
        "  nom: Thomas Moreau", "{\"nom\": \"Karim Benali\"}", "<nom>Hélène Garnier</nom>", "réunion du conseil",
        "le présent contrat", "Madame, Monsieur,", "Cordialement", "Patient : Sophie Martin, 7 ans", "tél.",
    };
    const char* const separators[] = { " ", " ", " ", ", ", ".\n", "\n", "\t", "; ", " : ", "\r\n", "  " };
}

int main(int argc, char** argv)
{
    const std::string corpus = argc > 1 ? argv[1] : "build/pseudalis-juge/corpus";
    std::mt19937_64 rng(argc > 2 ? std::stoull(argv[2]) : 20261202);
    const bool detail = argc > 3 && std::string(argv[3]) == "--detail";
    const auto show = [&](const char* who, const std::string& text, const auto& a, const auto& b) {
        std::fprintf(stderr, "--- %s : %s\n", who, text.substr(0, 300).c_str());
        for (std::size_t k = 0; k < std::max(a.size(), b.size()); ++k)
        {
            if (k < a.size()) std::fprintf(stderr, "  dlib [%zu,%zu) %s %.17g\n", a[k].begin, a[k].end, a[k].label.c_str(), a[k].confidence);
            if (k < b.size()) std::fprintf(stderr, "  psd  [%zu,%zu) %s %.17g\n", b[k].begin, b[k].end, b[k].label.c_str(), b[k].confidence);
        }
    };

    // Les mêmes modèles, lus par dlib et par le moteur.
    dlib::pii_sequence_tagger dlib_tagger;
    psd::pii_sequence_tagger psd_tagger;
    {
        std::istringstream a(dlib_model(anonymizer_models::tagger())), b(psd_model(anonymizer_models::tagger()));
        deserialize(dlib_tagger, a);
        deserialize(psd_tagger, b);
    }
    std::istringstream sa(dlib_model(anonymizer_models::span_model())), sb(psd_model(anonymizer_models::span_model()));
    const dlib::pii_span_recognizer dlib_span(sa);
    const psd::pii_span_recognizer psd_span(sb);

    std::vector<std::string> texts;
    if (DIR* d = opendir(corpus.c_str()))
    {
        while (dirent* x = readdir(d))
        {
            const std::string name = x->d_name;
            static const char* const ext[] = { ".txt", ".csv", ".md", ".json", ".html", ".xml", ".tsv", ".yaml", ".log" };
            for (const char* e : ext)
                if (name.size() > std::strlen(e) && name.compare(name.size() - std::strlen(e), std::strlen(e), e) == 0)
                {
                    std::ifstream f(corpus + "/" + name, std::ios::binary);
                    std::stringstream s;
                    s << f.rdbuf();
                    texts.push_back(s.str());
                }
        }
        closedir(d);
    }
    const std::size_t from_corpus = texts.size();
    const std::size_t nf = sizeof(fragments) / sizeof(fragments[0]), ns = sizeof(separators) / sizeof(separators[0]);
    for (int i = 0; i < 4000; ++i)
    {
        std::string t;
        // Des textes courts, et quelques longs qui passent par plusieurs fenêtres du modèle des passages.
        const int parts = i % 50 == 0 ? 200 + static_cast<int>(rng() % 300) : 1 + static_cast<int>(rng() % 12);
        for (int k = 0; k < parts; ++k)
        {
            if (k) t += separators[rng() % ns];
            t += fragments[rng() % nf];
        }
        texts.push_back(t);
    }

    long differ_tagger = 0, differ_span = 0, spans_tagger = 0, spans_span = 0;
    for (std::size_t i = 0; i < texts.size(); ++i)
    {
        const auto ta = dlib_tagger.find(texts[i]);
        const auto tb = psd_tagger.find(texts[i]);
        spans_tagger += static_cast<long>(ta.size());
        if (!same_spans(ta, tb) && differ_tagger++ < 10)
        {
            std::fprintf(stderr, "DIFF marqueur, texte %zu (%zu contre %zu passages)\n", i, ta.size(), tb.size());
            if (detail && differ_tagger <= 3) show("marqueur", texts[i], ta, tb);
        }
        const auto pa = dlib_span.find(texts[i]);
        const auto pb = psd_span.find(texts[i]);
        spans_span += static_cast<long>(pa.size());
        if (!same_spans(pa, pb) && differ_span++ < 10)
        {
            std::fprintf(stderr, "DIFF passages, texte %zu (%zu contre %zu passages)\n", i, pa.size(), pb.size());
            if (detail && differ_span <= 3) show("passages", texts[i], pa, pb);
        }
    }
    std::printf("test_modeles_moteur: %zu textes (%zu du corpus) ; marqueur : %ld passages, %ld textes qui diffèrent ; "
                "modèle des passages (%s) : %ld passages, %ld textes qui diffèrent\n",
        texts.size(), from_corpus, spans_tagger, differ_tagger, psd_span.size().c_str(), spans_span, differ_span);
    return differ_tagger + differ_span == 0 ? 0 : 1;
}
