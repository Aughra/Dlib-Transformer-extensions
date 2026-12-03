// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
#ifndef GULLIVER_HOST_ANONYMISATION_H_
#define GULLIVER_HOST_ANONYMISATION_H_

/*
    L'anonymisation ouverte dans le service de Gulliver (Gulliver 7.37.0, fusion de l'anonymisation, étape
    1d de docs/anonymisation/fusion-plan.md).  Ce fichier est le seul de Gulliver à connaître le code de l'anonymisation
    (namespace anonymisation, ses en-têtes, son JSON) : le reste du service ne voit que cette classe.

    L'anonymisation s'ouvre seulement quand son dossier existe (anonymisation/ dans celui de Gulliver, 8.0.0), sur ce
    dossier de données (clés, coffre, base,
    lecteur), qu'un verrou réserve à un seul programme : deux services ne le tiennent jamais ensemble (l'ancien
    service séparé de l'anonymisation, retiré en Pseudalis 4.0.0, non plus).  Son moteur est la bibliothèque
    lib/libgulliver-anonymisation.dylib à côté du programme (ou GULLIVER_ANONYMISATION_ENGINE), chargée par dlopen : Gulliver ne
    compile aucune ligne de dlib.  Ses routes sont celles de
    l'ancien service séparé, sous /anonymisation/v1, et sa page est servie sous /anonymisation/ (bin/web/anonymisation).
*/

#include <atomic>
#include <functional>
#include <memory>
#include <string>

namespace httplib { class Server; struct Request; struct Response; }

namespace gulliver
{
    class anonymisation_host
    {
    public:
        /*
            La description d'une image par un modèle de Gulliver qui lit les images : data_url de l'image, la
            consigne du système ; true avec la description, false avec la raison.
        */
        using describe_fn = std::function<bool(const std::string& data_url, const std::string& system,
            const std::atomic<bool>& cancelled, std::string& description, std::string& error)>;

        anonymisation_host();
        ~anonymisation_host();
        anonymisation_host(const anonymisation_host&) = delete;
        anonymisation_host& operator=(const anonymisation_host&) = delete;

        /*
            Ouvre l'anonymisation quand son dossier existe.  Renvoie false avec la raison (reason()) quand il
            n'existe pas, que le dossier est tenu par un autre programme, ou que le moteur ou les données ne
            s'ouvrent pas : Gulliver continue alors sans anonymisation.
            image_model donne le modèle qui lit les images (vide sans lui) ; restart redémarre le service de
            Gulliver, ce que demande un changement de réglage de l'anonymisation qui redémarrait son ancien service séparé
            (lecteur, ordre des dates) : Anonymisation se rouvre alors avec ses nouveaux réglages.
        */
        bool open(describe_fn describe, std::function<std::string()> image_model, std::function<void()> restart);
        // Arrête les tâches de fond et le lecteur de l'anonymisation, et rend son dossier de données.
        void close();
        bool is_open() const;
        // Pourquoi l'anonymisation n'est pas ouverte, vide quand elle l'est.
        std::string reason() const;

        /*
            Les routes /anonymisation/v1/… et la redirection de /anonymisation vers sa page ; tant que l'anonymisation n'est
            pas ouvert, ses routes répondent 503 (code anonymisation_unavailable) avec la raison.
        */
        void install_routes(httplib::Server& srv);
        // Une route de l'anonymisation : /anonymisation ou ce qui commence par /anonymisation/.
        static bool is_route(const std::string& path);
        // Une route de l'interface de l'anonymisation : ce qui commence par /anonymisation/v1/.
        static bool is_api(const std::string& path);
        // Refuse (413, réponse écrite, true) un corps plus gros que ce que prend sa route de l'anonymisation.
        bool body_refused(const httplib::Request& req, httplib::Response& res);

        /*
            Le texte d'une requête du relais, protégé comme /anonymisation/v1/text/anonymize avec "session": true
            (pseudonymes de la clé de séance, valeurs rendues) : answer reçoit la réponse en JSON.  Attend une place de
            travail de l'anonymisation tant que cancelled ne dit pas d'arrêter.  false avec la raison sinon.
        */
        bool relay_text(const std::string& text, const std::function<bool()>& cancelled, std::string& answer,
            std::string& error);

    private:
        struct impl;
        std::unique_ptr<impl> p_;
    };
}

#endif // GULLIVER_HOST_ANONYMISATION_H_
