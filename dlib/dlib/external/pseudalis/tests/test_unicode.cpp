// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.

/*
    Les outils de texte de Pseudalis (common/unicode_text.h, Pseudalis 3.6.0) comparés à ceux de dlib/privacy dont
    ils sont la copie : chaque caractère d'Unicode passe par chaque test et chaque changement de casse, et des textes
    au hasard (UTF-8 valide ou abîmé) par le décodage, les clés des lexiques et les changements de casse des textes.
    Les termes et les colonnes imposés en dépendent : leurs doublons doivent se reconnaître comme avant.
*/

#include <cstdio>
#include <random>
#include <string>

#include <dlib/privacy/unicode_text.h>

#include "../common/unicode_text.h"

namespace a = pseudalis::unicode;
namespace b = dlib::privacy_impl;

int main()
{
    long long cases = 0, failures = 0;
    for (char32_t c = 0; c <= 0x10FFFF; ++c)
    {
        failures += a::is_invisible_mark(c) != b::is_invisible_mark(c);
        failures += a::is_ascii_digit(c) != b::is_ascii_digit(c);
        failures += a::is_space(c) != b::is_space(c);
        failures += a::is_line_break(c) != b::is_line_break(c);
        failures += a::is_apostrophe(c) != b::is_apostrophe(c);
        failures += a::is_hyphen(c) != b::is_hyphen(c);
        failures += a::is_letter(c) != b::is_letter(c);
        failures += a::is_word_char(c) != b::is_word_char(c);
        failures += a::to_lower(c) != b::to_lower(c);
        failures += a::to_upper(c) != b::to_upper(c);
        failures += a::is_upper(c) != b::is_upper(c);
        failures += a::is_lower(c) != b::is_lower(c);
        failures += a::strip_accent(c) != b::strip_accent(c);
        std::string x, y;
        a::utf8_append(x, c);
        b::utf8_append(y, c);
        failures += x != y;
        cases += 14;
    }
    // Des textes faits de morceaux choisis : ASCII, lettres accentuées, grec, cyrillique, espaces et marques
    // invisibles, apostrophes, ligatures, octets isolés ou tronqués, et caractères au hasard.
    const char* pieces[] = { "a", "Z", " ", "  ", "\t", "\n", "\r\n", "'", "-", "é", "É", "ß", "Œ", "æ", "İ", "ı", "ſ",
                             "Ÿ", "ÿ", "Ω", "ς", "Ά", "Ж", "Ѐ", "ѣ", "Ḁ", "ẞ", "\xE2\x80\x99", "\xCA\xBC", "\xE2\x80\x90",
                             "\xC2\xA0", "\xE2\x80\xAF", "\xE2\x80\x8B", "\xC2\xAD", "\xEF\xBB\xBF", "\xEF\xBF\xBD",
                             "\x80", "\xC3", "\xE2\x82", "\xF0\x9F\x98", "\xF0\x9F\x98\x80", "\xED\xA0\x80",
                             "\xC0\xAF", "\xF4\x90\x80\x80", "0", "9", "中", "한" };
    const size_t npieces = sizeof(pieces) / sizeof(pieces[0]);
    std::mt19937_64 rng(20261201);
    for (int i = 0; i < 200000; ++i)
    {
        std::string s;
        const int n = static_cast<int>(rng() % 12);
        for (int k = 0; k < n; ++k)
        {
            if (rng() % 4 == 0)
            {
                char32_t c = static_cast<char32_t>(rng() % 0x110000);
                if (c >= 0xD800 && c <= 0xDFFF) c = 'x';
                b::utf8_append(s, c);
            }
            else
                s += pieces[rng() % npieces];
        }
        failures += a::utf8_valid(s) != b::utf8_valid(s);
        failures += a::fold_key(s) != b::fold_key(s);
        failures += a::lowercase(s) != b::lowercase(s);
        failures += a::uppercase(s) != b::uppercase(s);
        failures += a::titlecase(s) != b::titlecase(s);
        for (bool detection : { false, true })
        {
            const a::utf8_text ta(s, detection);
            const b::utf8_text tb(s, detection);
            failures += ta.cps != tb.cps || ta.offsets != tb.offsets;
        }
        std::size_t ia = 0, ib = 0;
        bool same = true;
        while (ia < s.size() && same)
        {
            same = a::utf8_next(s, ia) == b::utf8_next(s, ib) && ia == ib;
        }
        failures += !same;
        cases += 8;
    }
    std::printf("%lld comparisons, %lld differences\n", cases, failures);
    if (failures) return 1;
    std::printf("all checks passed\n");
    return 0;
}
