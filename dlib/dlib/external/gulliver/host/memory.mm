// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.

/*
    Les règles de texte de la mémoire (voir memory.h), chacune à côté de sa jumelle de web/js/memory.js.  Les
    expressions sont celles de la page, réécrites pour ICU : « \s » devient WS, « \b » sans drapeau u devient JB,
    « \d » [0-9], « . » [^\n\r\x{2028}\x{2029}] et « $ » \z, pour garder le sens qu'elles ont en JavaScript.
*/

#include "memory.h"

#include "js_text.h"
#include "titles.h"

#include <algorithm>
#include <cmath>
#include <unordered_set>

namespace gulliver
{
    namespace
    {
        using namespace js;

        // La langue de la mémoire, celle de l'interface, nommée en anglais pour le modèle : le français.
        const std::string memory_language = "French";

        std::string sensitive_rule(bool sensitive)
        {
            return sensitive ? "Information the user shares about themselves may be kept, sensitive or not. "
                : "Leave out sensitive information: health, finances, passwords, keys and identifiers, political, "
                  "religious or philosophical opinions, sexual orientation, private matters, and information about "
                  "other people. ";
        }

        // evidenceText : en minuscules, une seule sorte d'apostrophe, sans guillemets doubles, les espaces réduites.
        NSString* evidence_text(NSString* s)
        {
            s = replace(s.lowercaseString, @"[\\x{2018}\\x{2019}\\x{201A}\\x{201B}\\x{2032}`\\x{00B4}]", @"'");
            s = replace(s, @"[\"\\x{201C}\\x{201D}\\x{201E}\\x{201F}\\x{00AB}\\x{00BB}\\x{2033}]", @"");
            return trim(replace(s, @"[WS]+", @" "));
        }

        const std::unordered_set<std::string>& request_openers()
        {
            static const std::unordered_set<std::string> set = [] {
                std::unordered_set<std::string> out;
                const char* const words = "ecris ecrivez cree creez fais faites genere generez calcule calculez explique "
                    "expliquez decris decrivez donne donnez montre montrez liste listez resume resumez traduis traduisez "
                    "convertis convertissez corrige corrigez reecris reecrivez redige redigez dessine dessinez trouve "
                    "trouvez cherche cherchez dis dites aide aidez implemente implementez ajoute ajoutez supprime "
                    "supprimez verifie verifiez resous resolvez analysez comparez preparez concois concevez developpe "
                    "developpez optimisez proposez suggere suggerez completez simplifie simplifiez ameliore ameliorez "
                    "peux pourrais pouvez pourriez";
                std::string w;
                for (const char* p = words;; ++p)
                {
                    if (*p == ' ' || *p == '\0')
                    {
                        out.insert(w);
                        w.clear();
                        if (!*p) break;
                    }
                    else
                        w += *p;
                }
                return out;
            }();
            return set;
        }

        bool request_pronoun(const std::string& w)
        {
            static const char* const all[] = { "moi", "toi", "nous", "vous", "le", "la", "les", "lui", "leur", "en", "y" };
            return std::find_if(std::begin(all), std::end(all), [&](const char* x) { return w == x; }) != std::end(all);
        }

        // asksForTask : la proposition commence par une demande, seule ou avant les pronoms d'un impératif.
        bool asks_for_task(NSString* clause)
        {
            NSArray<NSString*>* words = split(trim(replace(fold(clause), @"[^\\p{L}WS'-]+", @" ")), @"[WS]+");
            NSUInteger k = 0;
            if ([words[0] isEqualToString:@"s'il"] && words.count > 1
                && ([words[1] isEqualToString:@"te"] || [words[1] isEqualToString:@"vous"]))
                k = 3;
            const std::string w = k < words.count ? utf8(words[k]) : std::string();
            if (request_openers().count(w)) return true;
            NSArray<NSString*>* parts = [ns(w) componentsSeparatedByString:@"-"];
            if (parts.count <= 1 || !request_openers().count(utf8(parts[0]))) return false;
            for (NSUInteger i = 1; i < parts.count; ++i)
                if (!request_pronoun(utf8(parts[i]))) return false;
            return true;
        }

        bool standing(NSString* s)
        {
            return test(s, @"JB(always|never|from now on|toujours|jamais|desormais|dorenavant|a l'avenir|immer|nie"
                "|niemals|ab jetzt|kunftig|sempre|mai|d'ora in poi|siempre|nunca|a partir de ahora|de ahora en adelante)JB");
        }

        bool statement_opener(NSString* s)
        {
            return test(s, @"^(as an? |en tant qu|in qualita di |als |i am |i'm |i work |i use |i develop "
                "|i teach |i study |i manage |i lead |je suis |je travaille |j'utilise |je developpe |j'enseigne |j'etudie "
                "|je dirige |ich bin |ich arbeite |ich nutze |ich verwende |ich entwickle |ich unterrichte |ich studiere |sono "
                "|lavoro |insegno |studio |soy |trabajo |utilizo |desarrollo |enseno |estudio )");
        }

        // statedIn : la citation se trouve dans une partie de phrase qui ne demande rien.
        bool stated_in(NSString* quote, NSString* where)
        {
            const NSRange found = quote.length ? [where rangeOfString:quote options:NSLiteralSearch] : NSMakeRange(NSNotFound, 0);
            if (found.location == NSNotFound) return false;
            const NSUInteger at = found.location;
            NSUInteger clause = at;
            while (clause > 0 && !test([where substringWithRange:NSMakeRange(clause - 1, 1)], @"[.!?:;,\\x{2026}]")) --clause;
            NSString* said = [where substringWithRange:NSMakeRange(clause, at + quote.length - clause)];
            if (asks_for_task(said) && !standing(said)) return false;
            const bool personal = statement_opener(quote);
            const NSUInteger end = at + quote.length;
            for (NSTextCheckingResult* m in [regex(@"[^.!?:;\\x{2026}]+[.!?:;\\x{2026}]*") matchesInString:where options:0
                     range:NSMakeRange(0, where.length)])
            {
                const NSUInteger from = std::max(at, m.range.location);
                const NSUInteger to = std::min(end, NSMaxRange(m.range));
                if (from >= to || (test([where substringWithRange:m.range], @"\\?[WS]*\\z") && !personal)) continue;
                NSString* part = trim(replace([where substringWithRange:NSMakeRange(from, to - from)],
                    @"[.!?;:,\\x{2026}]+\\z", @""));
                NSUInteger words = 0;
                for (NSString* w in [part componentsSeparatedByString:@" "])
                    if (w.length) ++words;
                if (words >= 3 || part.length >= 12) return true;
            }
            return false;
        }

        // quotePieces : les morceaux d'une citation raccourcie, chacun dans les questions, dans leur ordre ; nil sinon.
        NSArray<NSString*>* quote_pieces(NSString* quote, NSString* where)
        {
            NSMutableArray<NSString*>* pieces = [NSMutableArray array];
            for (NSString* x in split(quote, @"[WS]*(?:\\x{2026}|\\.\\.\\.)[WS]*"))
            {
                NSString* t = trim(x);
                if (t.length) [pieces addObject:t];
            }
            NSUInteger from = 0;
            for (NSString* piece in pieces)
            {
                const NSRange r = [where rangeOfString:piece options:NSLiteralSearch range:NSMakeRange(from, where.length - from)];
                if (r.location == NSNotFound) return nil;
                from = r.location + piece.length;
            }
            return pieces;
        }

        // Les caractères hors ASCII que la casse d'ICU rapproche de lettres ASCII, ce que JavaScript sans drapeau u ne
        // fait pas (ſ, K, İ, ı) : remplacés par un caractère sans lettre avant les motifs des secrets.
        NSString* ascii_case_safe(NSString* s)
        {
            return replace(s, @"[\\x{017F}\\x{212A}\\x{0130}\\x{0131}]", @"\\x{0001}");
        }

        bool secret(NSString* s)
        {
            NSString* safe = ascii_case_safe(s);
            const NSRegularExpressionOptions i = NSRegularExpressionCaseInsensitive;
            return test(safe, @"JB(mots? de passe|passwords?|passw[o\\x{00F6}]rt|kennwort|contrase[n\\x{00F1}]as?"
                       "|parol[ae] d'ordine|passphrase|passcode)JB", i)
                || test(safe, @"JB(pin|cvv|cvc|iban|bic|swift)JB", i)
                || test(safe, @"JB(api[ _-]?keys?|cl[e\\x{00E9}]s? d'api|access[ _-]?tokens?|bearer|secret[ _-]?keys?"
                       "|private[ _-]?keys?|cl[e\\x{00E9}]s? priv[e\\x{00E9}]es?)JB", i)
                || test(s, @"JB(?:[0-9][ -]?){13,19}JB")
                || test(s, @"[A-Za-z0-9+/=_-]{32,}");
        }

        NSString* sentence(NSString* s)
        {
            NSString* x = trim(replace(s, @"[WS]+", @" "));
            x = replace(x, @"^[-*\\x{2022}][WS]*", @"");
            x = trim(replace(x, @"^[\"'\\x{00AB}\\x{201C}\\x{201E}]+|[\"'\\x{00BB}\\x{201D}]+\\z", @""));
            if (!x.length) return @"";
            x = capitalized(x);
            return test(x, @"[.!?\\x{2026}]\\z") ? x : [x stringByAppendingString:@"."];
        }

        std::vector<std::string> sentences(NSString* text, bool sensitive)
        {
            std::vector<std::string> out;
            for (NSString* raw in [text componentsSeparatedByString:@"\n"])
            {
                NSString* line = trim(raw);
                if (!line.length) continue;
                if (test(line, @"^[-*\\x{2022}][WS]*[^WS]"))
                {
                    NSString* x = sentence(line);
                    if (x.length && (sensitive || !secret(x))) out.push_back(utf8(x));
                    continue;
                }
                for (NSString* piece in split(line, @"(?<=[.!?\\x{2026}])[WS]+(?=[^WS])"))
                {
                    NSString* x = sentence(piece);
                    if (x.length && (sensitive || !secret(x))) out.push_back(utf8(x));
                }
            }
            return out;
        }

        std::set<std::u16string> fact_words(const std::string& line)
        {
            NSString* s = replace([ns(line).lowercaseString decomposedStringWithCanonicalMapping], @"[\\x{0300}-\\x{036F}]", @"");
            s = replace(s, @"[^\\p{L}\\p{N}]+", @" ");
            std::set<std::u16string> out;
            for (NSString* w in [s componentsSeparatedByString:@" "])
            {
                if (w.length <= 2) continue;
                NSString* five = [w substringToIndex:std::min<NSUInteger>(5, w.length)];
                std::u16string u(five.length, u'\0');
                [five getCharacters:reinterpret_cast<unichar*>(u.data()) range:NSMakeRange(0, five.length)];
                out.insert(u);
            }
            return out;
        }

        // Number() d'une suite de chiffres, bornée pour rester un entier.
        long long number_of(NSString* digits)
        {
            long long v = 0;
            for (NSUInteger i = 0; i < digits.length; ++i)
            {
                v = v * 10 + ([digits characterAtIndex:i] - u'0');
                if (v > (1LL << 53)) return 1LL << 53;
            }
            return v;
        }
    }

    long memory_limit_words(long context_tokens)
    {
        const double c = context_tokens ? static_cast<double>(context_tokens) : 8192.0;
        return std::max(30L, std::min(400L, static_cast<long>(std::floor(0.04 * c * 0.7))));
    }

    std::string sentence_of(const std::string& text)
    {
        @autoreleasepool
        {
            return utf8(sentence(ns(text)));
        }
    }

    std::vector<std::string> memory_sentences(const std::string& text, bool sensitive)
    {
        @autoreleasepool
        {
            return sentences(ns(text), sensitive);
        }
    }

    bool list_memory(const std::string& text)
    {
        @autoreleasepool
        {
            return test(ns(text), @"(?:^|(?<=[\\n\\r\\x{2028}\\x{2029}]))[WS]*[-*\\x{2022}][WS]*[^WS]");
        }
    }

    long word_count(const std::vector<std::string>& lines)
    {
        @autoreleasepool
        {
            std::string all;
            for (size_t i = 0; i < lines.size(); ++i) all += (i ? " " : "") + lines[i];
            long n = 0;
            for (NSString* w in split(ns(all), @"[WS]+"))
                if (w.length) ++n;
            return n;
        }
    }

    long learned_room(long words, const std::vector<std::string>& pinned)
    {
        return std::max(words - word_count(pinned), static_cast<long>(std::floor(static_cast<double>(words) / 2)));
    }

    std::string memory_paragraph(const std::vector<std::string>& in, long words, const std::set<std::string>& pinned)
    {
        std::vector<std::string> list = in;
        while (list.size() > 1 && word_count(list) > words)
        {
            const auto k = std::find_if(list.begin(), list.end(), [&](const std::string& x) { return !pinned.count(x); });
            if (k == list.end()) break;
            list.erase(k);
        }
        std::string out;
        for (size_t i = 0; i < list.size(); ++i) out += (i ? " " : "") + list[i];
        return out;
    }

    bool same_fact(const std::string& a, const std::string& b)
    {
        @autoreleasepool
        {
            const std::set<std::u16string> x = fact_words(a), y = fact_words(b);
            if (x.empty() || y.empty()) return false;
            size_t shared = 0;
            for (const auto& w : x) shared += y.count(w);
            return static_cast<double>(shared) / static_cast<double>(x.size() + y.size() - shared) >= 0.7;
        }
    }

    grounded grounded_facts(const std::string& answer, const std::string& read, bool sensitive)
    {
        @autoreleasepool
        {
            grounded g;
            NSString* where = fold(evidence_text(ns(read)));
            std::set<std::string> cited;
            for (NSString* raw in [ns(answer) componentsSeparatedByString:@"\n"])
            {
                NSString* line = trim(raw);
                if (!test(line, @"^[-*\\x{2022}][WS]*[^WS]")) continue;
                ++g.proposed;
                NSTextCheckingResult* m = first(line, @"^[-*\\x{2022}][WS]*(?:\\[([0-9]+)\\][WS]*)?"
                    "([^\\n\\r\\x{2028}\\x{2029}]+?)[WS]*\\|[WS]*([^\\n\\r\\x{2028}\\x{2029}]+)\\z");
                NSString* quote = m ? trim(replace(fold(evidence_text([line substringWithRange:[m rangeAtIndex:3]])),
                    @"[.!?;:,\\x{2026}]+\\z", @"")) : @"";
                NSArray<NSString*>* pieces = quote.length ? quote_pieces(quote, where) : nil;
                NSString* longest = @"";
                for (NSString* p in pieces)
                    if (p.length > longest.length) longest = p;
                if (!m || !trim([line substringWithRange:[m rangeAtIndex:2]]).length || !pieces
                    || cited.count(utf8(quote)) || !stated_in(longest, where))
                {
                    ++g.discarded;
                    continue;
                }
                cited.insert(utf8(quote));
                const NSRange number = [m rangeAtIndex:1];
                const long long replaces = number.location == NSNotFound ? 0 : number_of([line substringWithRange:number]);
                for (const std::string& x : sentences(sentence([line substringWithRange:[m rangeAtIndex:2]]), sensitive))
                    g.facts.push_back({ x, replaces });
            }
            return g;
        }
    }

    bool translated_sentences(const std::vector<std::string>& lines, const std::string& answer,
        std::vector<std::string>& out)
    {
        @autoreleasepool
        {
            out = lines;
            int found = 0;
            for (NSString* raw in [ns(answer) componentsSeparatedByString:@"\n"])
            {
                NSTextCheckingResult* m = first(raw, @"^[WS]*\\[([0-9]+)\\][WS]*([^\\n\\r\\x{2028}\\x{2029}]+)\\z");
                if (!m) continue;
                const long long k = number_of([raw substringWithRange:[m rangeAtIndex:1]]) - 1;
                if (k < 0 || k >= static_cast<long long>(lines.size())) continue;
                std::string joined;
                for (const std::string& x : sentences([raw substringWithRange:[m rangeAtIndex:2]], true))
                    joined += (joined.empty() ? "" : " ") + x;
                if (joined.empty()) continue;
                out[static_cast<size_t>(k)] = joined;
                ++found;
            }
            return found > 0;
        }
    }

    std::string memory_reading(const std::vector<memory_item>& items, long chars, std::vector<memory_mark>& marks)
    {
        @autoreleasepool
        {
            marks.clear();
            std::string read;
            size_t parts = 0;
            long used = 0;
            for (const memory_item& item : items)
            {
                size_t taken = 0;
                for (const memory_question& a : item.asked)
                {
                    NSString* part = ns("User: " + keep_start(a.text, 1500));
                    if (parts && used + static_cast<long>(part.length) + 2 > chars) break;
                    read += (parts ? "\n\n" : "") + utf8(part);
                    ++parts;
                    used += static_cast<long>(part.length) + 2;
                    ++taken;
                }
                if (taken == item.asked.size())
                {
                    marks.push_back({ item.id, item.to });
                    continue;
                }
                if (taken) marks.push_back({ item.id, item.asked[taken - 1].to });
                break;
            }
            return read;
        }
    }

    std::string memory_delta_instructions(long words, bool sensitive)
    {
        // La langue de l'interface est le français : l'exemple montre un message en anglais et ses faits en français.
        const std::string a = "Travaille comme infirmière à Lyon.", b = "Préfère les réponses courtes.";
        const std::string message = "I am a nurse in Lyon and I prefer short answers. What does triage mean?";
        const std::string qa = "I am a nurse in Lyon", qb = "I prefer short answers";
        const std::string request = "Write a Python program that computes the integral of x squared between 0 and 1.";
        return "You keep a short memory about the user for the future discussions of an assistant. From the new messages "
            "of the user, write the lasting facts about the user that the memory does not hold yet, those that will help "
            "in other discussions: the role, the profession and the field of the user, the organization they work for, "
            "their projects and the goals of these projects, the languages, tools, frameworks, systems and computers they "
            "use, their level of expertise, their habits of work, and the way they want to be answered (language, length, "
            "format, style), with their standing instructions (\"always...\", \"never...\"). A fact says who the user is, what "
            "the user does, uses or wants over time, as the user says it about themselves, even inside a question (\"As a "
            "teacher, how do I...\"). A request of the user (write, create, explain, translate or compute something) and the "
            "topic of a question are not facts about the user: leave them out, whatever their words. Leave out what serves "
            "one discussion only, the content of documents, and what the memory already holds, even in other words. "
            + sensitive_rule(sensitive)
            + "Write each new fact on a line of its own: \"- \", the fact as a short sentence in " + memory_language
            + " about the user, without naming the user, \" | \", then the statement of the user that says it, copied "
            "exactly as the user wrote it, in its language, between double quotes; a request of the user states no fact. "
            "The facts of the memory are numbered: a new fact that changes one of them, a new role or another preference, "
            "starts with its number between brackets, \"- [3] \", and replaces it. A fact the user did not state in so many "
            "words is left out. The facts take at most " + std::to_string(words) + " words in all. For example, for the message \""
            + message + "\":\n"
            + "- " + a + " | \"" + qa + "\"\n"
            + "- " + b + " | \"" + qb + "\"\n"
            + "For the message \"" + request + "\": NONE\n"
            + "When there is no new fact, answer NONE.";
    }

    std::string memory_compact_instructions(long words, bool sensitive)
    {
        return "You keep a short memory about the user for the future discussions of an assistant. Rewrite it in at most "
            + std::to_string(words) + " words, as short sentences one after the other in a single paragraph, without a list, a bullet or a "
            "line break: merge the sentences that say the same thing, keep the most lasting facts about the user, those "
            "that help in any discussion first (role, field, projects, tools, standing preferences), the newest last, and "
            "leave out the requests and the tasks of past discussions. " + sensitive_rule(sensitive)
            + "Write every sentence in " + memory_language + ", the sentences written in another language included. "
            "Answer with the paragraph alone.";
    }

    std::string memory_translate_instructions()
    {
        return "You keep a short memory about the user for the future discussions of an assistant. Its sentences are "
            "numbered. Rewrite each of them in " + memory_language + ", on a line of its own that starts with its number "
            "between brackets, as \"[1] \": translate the sentences written in another language, and keep the sentences "
            "already written in " + memory_language + " as they are. Answer with the numbered lines alone.";
    }
}
