// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
#ifndef GULLIVER_HOST_SWIFT_BRIDGE_H_
#define GULLIVER_HOST_SWIFT_BRIDGE_H_

/*
    La frontière entre le C++ de Gulliver et son code Swift (Gulliver 7.39.0, qui remplace l'Objective-C++) : des
    fonctions C, que Swift exporte par @_cdecl.  Un texte entre en pointeur et longueur d'octets UTF-8 ; un texte
    sort dans un tampon pris par malloc côté Swift, avec sa longueur, que take() copie puis rend par free.  Les
    entiers sont des long (Int de Swift).
*/

#include <cstdlib>
#include <string>

namespace gulliver::swift_bridge
{
    // Le texte rendu par Swift, copié, son tampon libéré ; vide pour un pointeur nul.
    inline std::string take(char* data, long size)
    {
        std::string s;
        if (data)
        {
            s.assign(data, static_cast<size_t>(size));
            std::free(data);
        }
        return s;
    }
}

#endif  // GULLIVER_HOST_SWIFT_BRIDGE_H_
