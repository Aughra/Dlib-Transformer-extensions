// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.

#include <httplib.h>

#include "anonymisation.h"

#include <cstdlib>
#include <mutex>

// Le code de l'anonymisation, compilé dans le service (fusion, étape 1d) : seul ce fichier l'inclut.
#include "crypto.h"
#include "../anonymisation/host/describer.h"
#include "../anonymisation/host/service.h"
#include "../anonymisation/common/commun.h"

namespace gulliver
{
    namespace
    {
        /*
            Les images des documents décrites par le moteur de Gulliver lui-même, sans passer par son interface
            comme le faisait le service séparé de l'anonymisation, retiré en 4.0.0 : mêmes bornes, même consigne.
        */
        class engine_describer : public anonymisation::picture_describer
        {
        public:
            engine_describer(anonymisation_host::describe_fn describe, std::function<std::string()> model)
                : describe_(std::move(describe)), model_(std::move(model))
            {
            }

            gulliver::json status() override
            {
                const std::string model = model_ ? model_() : std::string();
                gulliver::json j = gulliver::json::object();
                j["enabled"] = enabled_.load();
                j["found"] = !model.empty();
                j["port"] = 0;
                j["model"] = model;
                j["reason"] = model.empty() ? "no model of the computer that reads images is loaded" : "";
                return j;
            }

            void set_enabled(bool on) override { enabled_ = on; }

            std::string describe(const std::string& bytes, const std::string& media_type, const std::string& language,
                std::string& error) override
            {
                if (media_type != "image/png" && media_type != "image/jpeg")
                {
                    error = "Gulliver reads PNG and JPEG pictures only";
                    return std::string();
                }
                if (bytes.size() > (15u << 20))
                {
                    error = "the picture is larger than 15 MB";
                    return std::string();
                }
                const std::string system = std::string("You describe pictures taken from documents whose personal "
                    "data is protected. Write one or two factual sentences in ") +
                    (language == "fr" ? "French" : "English") + ": what the picture shows and its kind (photograph, "
                    "diagram, chart, logo, map, screenshot, scanned page, signature...). Never name a person and never "
                    "copy a name, an address, a number, a plate or an identifier the picture shows: write \"a "
                    "person\", \"a name\", \"a number\" instead. Write the description alone.";
                std::string description;
                // Une description à la fois, comme le faisait le service séparé.
                std::lock_guard<std::mutex> one(request_m_);
                if (!describe_ || !describe_("data:" + media_type + ";base64," + gulliver::base64_encode(bytes),
                        system, stopping_, description, error))
                    return std::string();
                if (description.empty()) error = "Gulliver gave no description";
                return description;
            }

            void stop() { stopping_ = true; }

        private:
            anonymisation_host::describe_fn describe_;
            std::function<std::string()> model_;
            std::atomic<bool> enabled_{ true };
            std::atomic<bool> stopping_{ false };
            std::mutex request_m_;
        };

        const std::string prefix = "/anonymisation";
    }

    struct anonymisation_host::impl
    {
        std::unique_ptr<anonymisation::service> svc;
        std::shared_ptr<engine_describer> describer;
        // Vrai d'open() à close() : les routes gardent le service fermé, sans plus s'en servir.
        std::atomic<bool> open{ false };
        std::string reason = "the anonymisation is not open";
    };

    anonymisation_host::anonymisation_host() : p_(new impl()) {}

    anonymisation_host::~anonymisation_host()
    {
        close();
    }

    bool anonymisation_host::open(describe_fn describe, std::function<std::string()> image_model, std::function<void()> restart)
    {
        // L'anonymisation s'ouvre quand son dossier existe dans celui de Gulliver (8.0.0) : rien ne le crée, si bien
        // que les services d'essai, qui ont leur propre dossier de données, n'y touchent jamais.
        const std::string folder = anonymisation::data_dir();
        if (!gulliver::dir_exists(folder))
        {
            p_->reason = "no folder " + folder + " (create it to open the anonymisation)";
            return false;
        }
        std::unique_ptr<anonymisation::service> svc(new anonymisation::service());
        auto describer = std::make_shared<engine_describer>(std::move(describe), std::move(image_model));
        svc->set_describer(describer);
        // Un redémarrage que l'anonymisation demande (réglages) redémarre Gulliver, une fois ; un arrêt ordinaire, rien.
        anonymisation::service* raw = svc.get();
        auto fired = std::make_shared<std::atomic<bool>>(false);
        svc->set_stop_hook([raw, restart, fired]() {
            if (raw->restart_requested() && restart && !fired->exchange(true)) restart();
        });
        std::string error;
        if (!svc->open(error))
        {
            p_->reason = error;
            return false;
        }
        p_->svc = std::move(svc);
        p_->describer = describer;
        p_->reason.clear();
        p_->open = true;
        return true;
    }

    void anonymisation_host::close()
    {
        p_->open = false;
        if (p_->describer) p_->describer->stop();
        if (p_->svc) p_->svc->close();
    }

    bool anonymisation_host::is_open() const
    {
        return p_->open;
    }

    std::string anonymisation_host::reason() const
    {
        return p_->reason;
    }

    bool anonymisation_host::is_route(const std::string& path)
    {
        return path == prefix || path.compare(0, prefix.size() + 1, prefix + "/") == 0;
    }

    bool anonymisation_host::is_api(const std::string& path)
    {
        return path.compare(0, prefix.size() + 4, prefix + "/v1/") == 0;
    }

    bool anonymisation_host::body_refused(const httplib::Request& req, httplib::Response& res)
    {
        return p_->svc && anonymisation::body_refused(req, res, *p_->svc, prefix);
    }

    bool anonymisation_host::relay_text(const std::string& text, const std::function<bool()>& cancelled, std::string& answer,
        std::string& error)
    {
        if (!p_->open)
        {
            error = "the anonymisation is not open";
            return false;
        }
        anonymisation::service& svc = *p_->svc;
        // Une place de travail, comme la route ; attendue tant que la réponse du relais n'est pas annulée.
        while (!svc.work().acquire(std::chrono::milliseconds(250)))
        {
            if ((cancelled && cancelled()) || !p_->open)
            {
                error = "the pseudonymization was cancelled";
                return false;
            }
        }
        struct release_at_exit
        {
            anonymisation::work_slots& w;
            ~release_at_exit() { w.release(); }
        } release{ svc.work() };
        gulliver::json out;
        gulliver::user_error e;
        if (!svc.text("anonymize_text", text, out, e, svc.settings().get().tags, gulliver::json(), true))
        {
            error = "Anonymisation refuses the text: " + e.text.substr(0, 300);
            return false;
        }
        answer = out.dump();
        return true;
    }

    void anonymisation_host::install_routes(httplib::Server& srv)
    {
        srv.Get(prefix, [](const httplib::Request&, httplib::Response& res) { res.set_redirect(prefix + "/"); });
        if (p_->svc)
        {
            anonymisation::install_routes(srv, *p_->svc, prefix, false);
            return;
        }
        // Sans l'anonymisation, ses routes disent pourquoi plutôt qu'un 404.
        const std::string reason = p_->reason;
        const auto unavailable = [reason](const httplib::Request&, httplib::Response& res) {
            // La forme des erreurs de l'anonymisation (user_error::add_to) : {"error", "code"}.
            gulliver::json j = gulliver::json::object();
            j["error"] = "the anonymisation is not available: " + reason;
            j["code"] = "anonymisation_unavailable";
            res.status = 503;
            res.set_content(j.dump(), "application/json");
        };
        const std::string any = prefix + R"(/v1/.*)";
        srv.Get(any, unavailable);
        srv.Post(any, unavailable);
        srv.Put(any, unavailable);
        srv.Delete(any, unavailable);
    }
}
