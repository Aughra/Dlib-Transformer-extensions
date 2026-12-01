// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.

/*
    Les titres des discussions (voir titles.h).  Le texte passe par NSString, qui compte en unités UTF-16 comme
    JavaScript, et les expressions par NSRegularExpression (ICU) ; « \s » de JavaScript y est écrit en clair
    (js_space), ICU ayant un autre jeu d'espaces.  Chaque fonction suit sa jumelle de la page ligne à ligne.
*/

#include "titles.h"

#import <Foundation/Foundation.h>

#include <algorithm>
#include <cmath>
#include <vector>

namespace gulliver
{
    namespace
    {
        // Les espaces et fins de ligne de « \s » et de trim() en JavaScript (ECMAScript : WhiteSpace et LineTerminator).
        NSString* const js_space = @"\\t\\n\\x{000B}\\f\\r \\x{00A0}\\x{1680}\\x{2000}-\\x{200A}\\x{2028}\\x{2029}"
            "\\x{202F}\\x{205F}\\x{3000}\\x{FEFF}";

        NSString* ns(const std::string& s)
        {
            NSString* out = [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSUTF8StringEncoding];
            return out ? out : @"";
        }

        std::string utf8(NSString* s)
        {
            NSData* d = [s dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES];
            return d ? std::string(static_cast<const char*>(d.bytes), d.length) : std::string();
        }

        NSRegularExpression* regex(NSString* pattern, NSRegularExpressionOptions options = 0)
        {
            return [NSRegularExpression regularExpressionWithPattern:pattern options:options error:nil];
        }

        // Le motif où « WS » tient lieu de la classe des espaces de JavaScript.
        NSString* with_space(NSString* pattern)
        {
            return [pattern stringByReplacingOccurrencesOfString:@"WS" withString:js_space];
        }

        NSString* replace(NSString* s, NSString* pattern, NSString* with, NSRegularExpressionOptions options = 0)
        {
            return [regex(with_space(pattern), options) stringByReplacingMatchesInString:s options:0
                range:NSMakeRange(0, s.length) withTemplate:with];
        }

        bool matches(NSString* s, NSString* pattern)
        {
            return [regex(with_space(pattern)) firstMatchInString:s options:0 range:NSMakeRange(0, s.length)] != nil;
        }

        NSString* trim(NSString* s)
        {
            return replace(s, @"^[WS]+|[WS]+\\z", @"");
        }

        // keepStart de web/js/context.js.
        NSString* keep(NSString* text, size_t max)
        {
            if (text.length <= max) return text;
            NSString* head = [text substringToIndex:max];
            double end = 0;
            for (NSTextCheckingResult* m in [regex(with_space(@"[.!?\\x{2026}\\x{3002}\\x{FF01}\\x{FF1F}][\"'\\x{00BB}\\x{201D})\\]]*[WS]+|\\n[WS]*\\n"))
                     matchesInString:head options:0 range:NSMakeRange(0, head.length)])
                end = static_cast<double>(NSMaxRange(m.range));
            const double half = static_cast<double>(max) / 2;
            if (end < half)
            {
                const NSRange space = [head rangeOfString:@" " options:NSBackwardsSearch | NSLiteralSearch];
                end = std::max(space.location == NSNotFound ? -1.0 : static_cast<double>(space.location), half);
            }
            return [trim([head substringToIndex:static_cast<NSUInteger>(std::floor(end))]) stringByAppendingString:@" …"];
        }

        // Les mots d'un texte tels que les titres sont comparés (titleWords) : repliés, coupés à leurs cinq premières unités.
        std::vector<std::u16string> title_words(NSString* text)
        {
            NSString* folded = replace([text decomposedStringWithCanonicalMapping], @"[\\x{0300}-\\x{036F}]", @"").lowercaseString;
            std::vector<std::u16string> out;
            for (NSTextCheckingResult* m in [regex(@"[\\p{L}\\p{N}]+") matchesInString:folded options:0
                     range:NSMakeRange(0, folded.length)])
            {
                NSString* w = [folded substringWithRange:NSMakeRange(m.range.location, std::min<NSUInteger>(5, m.range.length))];
                std::u16string u(w.length, u'\0');
                [w getCharacters:reinterpret_cast<unichar*>(u.data()) range:NSMakeRange(0, w.length)];
                out.push_back(std::move(u));
            }
            return out;
        }

        std::u16string joined(const std::vector<std::u16string>& words, size_t count)
        {
            std::u16string out;
            for (size_t i = 0; i < std::min(count, words.size()); ++i) out += (i ? u" " : u"") + words[i];
            return out;
        }
    }

    std::string js_trim(const std::string& text)
    {
        @autoreleasepool
        {
            return utf8(trim(ns(text)));
        }
    }

    size_t js_length(const std::string& text)
    {
        @autoreleasepool
        {
            return ns(text).length;
        }
    }

    std::string keep_start(const std::string& text, size_t max)
    {
        @autoreleasepool
        {
            return utf8(keep(ns(text), max));
        }
    }

    std::string clean_title(const std::string& text)
    {
        @autoreleasepool
        {
            NSString* title = @"";
            for (NSString* line in [ns(text) componentsSeparatedByString:@"\n"])
            {
                NSString* l = trim(line);
                if (l.length)
                {
                    title = l;
                    break;
                }
            }
            title = replace(title, @"^(title|titre|titel|titolo|t[i\\x{00ED}]tulo)[WS]*:[WS]*", @"",
                NSRegularExpressionCaseInsensitive);
            title = replace(title, @"[*#_`]+", @"");
            title = replace(title, @"^[\"'\\x{00AB}\\x{201C}\\x{201E}WS]+|[\"'\\x{00BB}\\x{201D}WS]+\\z", @"");
            title = trim(replace(title, @"[.!?:;,\\x{2026}]+\\z", @""));
            // Un identifiant écrit en guise de titre (ReverseWordsInSentence) devient des mots.
            if (!matches(title, @"[WS]") && matches(title, @"[a-z][A-Z]"))
                title = replace(title, @"([a-z0-9])([A-Z])", @"$1 $2");
            if (title.length)
                title = [[[title substringToIndex:1] uppercaseString] stringByAppendingString:[title substringFromIndex:1]];
            if (title.length > 70) title = replace(keep(title, 70), @"[WS]*\\x{2026}\\z", @"");
            return utf8(title);
        }
    }

    bool poor_title(const std::string& title, const std::string& question)
    {
        @autoreleasepool
        {
            const std::vector<std::u16string> words = title_words(ns(title));
            if (words.empty() || words.size() > 10) return true;
            const std::vector<std::u16string> asked = title_words(ns(question));
            return asked.size() >= 3 && joined(words, words.size()) == joined(asked, words.size());
        }
    }

    json title_messages(const std::string& question, bool again)
    {
        // Des exemples de titres, qui montrent à un petit modèle qu'un titre nomme le sujet du message en quelques mots
        // et dans sa langue, sans sa réponse ni ses premiers mots.  Le français est la seule langue du fork.
        static const char* const examples[][3] = {
            { "French", "Je suis infirmière à Lyon. En une ligne, c'est quoi le triage ?", "Définition du triage" },
            { "French", "Peux-tu m'expliquer comment fonctionne la photosynthèse ?", "Fonctionnement de la photosynthèse" },
            { "French", "Calcule 15 % de 80 et explique le calcul.", "Calcul de pourcentage" },
            { "French", "Écris un court poème sur la mer.", "Poème sur la mer" },
            { "French", "Comment inverser une liste chaînée en Java ?", "Inversion d'une liste en Java" }
        };
        json out = json::array();
        const auto message = [](const char* role, const std::string& content) {
            json m = json::object();
            m["role"] = role;
            m["content"] = content;
            return m;
        };
        out.push_back(message("system", "You give a short title to a discussion from its first message. The title names "
            "the topic in two to six words, as a noun phrase, in the language given. It never answers the message and "
            "never copies it. Answer with the title alone."));
        for (const auto& e : examples)
        {
            out.push_back(message("user", std::string("Language: ") + e[0] + "\nMessage: " + e[1]));
            out.push_back(message("assistant", e[2]));
        }
        out.push_back(message("user", "Language: French\nMessage: " + question
            + (again ? "\nThe title uses other words than the message: it names the kind of request." : "")));
        return out;
    }
}
