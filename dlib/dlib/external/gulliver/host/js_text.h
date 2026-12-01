// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
#ifndef GULLIVER_HOST_JS_TEXT_H_
#define GULLIVER_HOST_JS_TEXT_H_

/*
    Le texte comme JavaScript le voit, pour les règles reprises de la page (titles.mm, memory.mm) : NSString compte en
    unités UTF-16 comme JavaScript ; NSRegularExpression (ICU) sert les expressions, où « WS » tient lieu des espaces
    de JavaScript (ICU en a un autre jeu) et « JB » de sa limite de mot sans drapeau u (ASCII seulement).  En-tête
    Objective-C++ : seuls les fichiers .mm l'incluent.
*/

#import <Foundation/Foundation.h>

#include <string>

namespace gulliver::js
{
    // Les espaces et fins de ligne de « \s » et de trim() en JavaScript (ECMAScript : WhiteSpace et LineTerminator).
    inline NSString* const space = @"\\t\\n\\x{000B}\\f\\r \\x{00A0}\\x{1680}\\x{2000}-\\x{200A}\\x{2028}\\x{2029}"
        "\\x{202F}\\x{205F}\\x{3000}\\x{FEFF}";
    // « \b » de JavaScript sans drapeau u : entre un caractère de mot ASCII et un autre.
    inline NSString* const boundary = @"(?:(?<=[A-Za-z0-9_])(?![A-Za-z0-9_])|(?<![A-Za-z0-9_])(?=[A-Za-z0-9_]))";

    inline NSString* ns(const std::string& s)
    {
        NSString* out = [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSUTF8StringEncoding];
        return out ? out : @"";
    }

    inline std::string utf8(NSString* s)
    {
        NSData* d = [s dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES];
        return d ? std::string(static_cast<const char*>(d.bytes), d.length) : std::string();
    }

    inline NSString* pattern(NSString* p)
    {
        return [[p stringByReplacingOccurrencesOfString:@"WS" withString:space]
            stringByReplacingOccurrencesOfString:@"JB" withString:boundary];
    }

    inline NSRegularExpression* regex(NSString* p, NSRegularExpressionOptions options = 0)
    {
        return [NSRegularExpression regularExpressionWithPattern:pattern(p) options:options error:nil];
    }

    inline NSString* replace(NSString* s, NSString* p, NSString* with, NSRegularExpressionOptions options = 0)
    {
        return [regex(p, options) stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0, s.length)
            withTemplate:with];
    }

    inline NSTextCheckingResult* first(NSString* s, NSString* p, NSRegularExpressionOptions options = 0)
    {
        return [regex(p, options) firstMatchInString:s options:0 range:NSMakeRange(0, s.length)];
    }

    inline bool test(NSString* s, NSString* p, NSRegularExpressionOptions options = 0)
    {
        return first(s, p, options) != nil;
    }

    inline NSString* trim(NSString* s)
    {
        return replace(s, @"^[WS]+|[WS]+\\z", @"");
    }

    // fold de web/js/lists.js : décomposé, sans ses accents, en minuscules.
    inline NSString* fold(NSString* s)
    {
        return replace([s decomposedStringWithCanonicalMapping], @"[\\x{0300}-\\x{036F}]", @"").lowercaseString;
    }

    // Les morceaux de s entre les correspondances de p, comme String.prototype.split(regex) sans groupe.
    inline NSArray<NSString*>* split(NSString* s, NSString* p)
    {
        NSMutableArray<NSString*>* out = [NSMutableArray array];
        NSUInteger from = 0;
        for (NSTextCheckingResult* m in [regex(p) matchesInString:s options:0 range:NSMakeRange(0, s.length)])
        {
            if (m.range.length == 0) continue;
            [out addObject:[s substringWithRange:NSMakeRange(from, m.range.location - from)]];
            from = NSMaxRange(m.range);
        }
        [out addObject:[s substringFromIndex:from]];
        return out;
    }

    // La première unité en majuscule (charAt(0).toLocaleUpperCase() + slice(1)).
    inline NSString* capitalized(NSString* s)
    {
        if (!s.length) return s;
        return [[[s substringToIndex:1] uppercaseString] stringByAppendingString:[s substringFromIndex:1]];
    }
}

#endif  // GULLIVER_HOST_JS_TEXT_H_
