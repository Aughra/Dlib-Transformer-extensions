// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
#ifndef ANONYMISATION_HOST_DESCRIBER_H_
#define ANONYMISATION_HOST_DESCRIBER_H_

#include <string>

#include "../../common/json.h"

namespace gulliver::anonymisation
{
    /*
        Qui décrit les images des documents (Pseudalis 3.8.0) : Gulliver, qui ouvre Anonymisation dans son propre service,
        les décrit lui-même (le service séparé, retiré en 4.0.0, le joignait par son interface).  Le service
        de l'anonymisation ne connaît que cette interface.
    */
    class picture_describer
    {
    public:
        virtual ~picture_describer() = default;
        // {"enabled", "found", "port", "model", "reason"}
        virtual json status() = 0;
        virtual void set_enabled(bool on) = 0;
        // La description, ou une chaîne vide avec la raison dans error.
        virtual std::string describe(const std::string& bytes, const std::string& media_type,
            const std::string& language, std::string& error) = 0;
    };

    // Aucune description : le service ouvert sans hôte qui décrit les images.
    class no_describer : public picture_describer
    {
    public:
        json status() override
        {
            json j = json::object();
            j["enabled"] = false;
            j["found"] = false;
            j["reason"] = "no picture describer";
            return j;
        }
        void set_enabled(bool) override {}
        std::string describe(const std::string&, const std::string&, const std::string&, std::string& error) override
        {
            error = "no picture describer";
            return std::string();
        }
    };
}

#endif // ANONYMISATION_HOST_DESCRIBER_H_
