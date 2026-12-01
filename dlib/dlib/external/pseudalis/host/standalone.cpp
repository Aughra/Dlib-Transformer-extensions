// Copyright (C) 2026 Cydral Technology (cydraltechnology@gmail.com)
// License: Boost Software License   See LICENSE.txt for the full license.

/*
    Le service séparé (pseudalis-service) : le service ouvert par service::open(), avec son serveur HTTPS local
    et, quand le réglage lan l'ouvre, celui du réseau de la maison.  Sorti de service.cpp en Pseudalis 3.8.0 :
    Gulliver, qui ouvre Pseudalis dans son propre service, ne compile ni ce fichier, ni les certificats, ni les
    téléchargements.  Il disparaîtra avec le service séparé.
*/

#include <dlib/external/httplib/httplib.h>

#include "service.h"

#include <chrono>
#include <thread>

#include "../common/log.h"
#include "../common/platform.h"
#include "certificates.h"
#include "http_fetch.h"

namespace pseudalis
{
    namespace
    {
        /*
            Le serveur du réseau de la maison (fork pour macOS) : en HTTP simple sur chaque adresse du Mac, au port
            lan_port, sans mot de passe.  Un port qui ne s'ouvre pas laisse le service au Mac seul, avec un
            avertissement.  Renvoie le serveur, à arrêter et rejoindre par l'appelant, ou rien.
        */
        std::unique_ptr<httplib::Server> start_lan_server(service& svc, const host_settings& st, std::thread& thread)
        {
            if (!st.lan) return nullptr;
            std::unique_ptr<httplib::Server> lan(new httplib::Server);
            lan->set_payload_max_length(static_cast<size_t>(2048 + 1) << 20);
            lan->set_keep_alive_timeout(1);
            lan->set_keep_alive_max_count(20);
            lan->set_read_timeout(30);
            lan->set_write_timeout(60);
            lan->new_task_queue = []() { return new httplib::ThreadPool(4, 16, 32); };
            lan->set_socket_options([](socket_t sock) { httplib::set_socket_opt(sock, SOL_SOCKET, SO_REUSEADDR, 1); });
            if (!lan->bind_to_port("0.0.0.0", st.lan_port))
            {
                log_warning("server: the network access cannot open the port " + std::to_string(st.lan_port));
                return nullptr;
            }
            install_guards(*lan, svc, st.lan_port);
            install_routes(*lan, svc);
            log_warning("server: the network access has no password: every device of the network may use the "
                        "service, at http://<address of the Mac>:" + std::to_string(st.lan_port) + "/");
            httplib::Server* server = lan.get();
            thread = std::thread([server]() { server->listen_after_bind(); });
            return lan;
        }
    }

    bool service::run(std::string& error)
    {
        // Une exécution précédente de ce processus a annulé les téléchargements en s'arrêtant.
        http_restore();
        if (!open(error)) return false;
        const host_settings st = settings_->get();
        bool ok = false;
        std::unique_ptr<httplib::SSLServer> server;
        std::unique_ptr<httplib::Server> lan;
        std::thread lan_thread;
        do
        {
            // Les certificats du serveur local, et la confiance accordée à une nouvelle autorité.
            const std::string cert_dir = join_path(data_dir_, "certificates");
            bool renewed = false;
            if (!ensure_certificates(cert_dir, renewed, error)) break;
            set_http_proxy(st.proxy);

            std::string cert_pem, key_pem;
            if (!read_file(certificate_paths(cert_dir).server_cert, cert_pem) || !read_server_key(cert_dir, key_pem))
            {
                wipe_secret(key_pem);
                error = "the certificate or the key of the local server cannot be read in " + cert_dir;
                break;
            }
            httplib::SSLServer::PemMemory pem = {};
            pem.cert_pem = cert_pem.c_str();
            pem.cert_pem_len = cert_pem.size();
            pem.key_pem = key_pem.c_str();
            pem.key_pem_len = key_pem.size();
            server.reset(new httplib::SSLServer(pem));
            wipe_secret(key_pem);
            if (!server->is_valid())
            {
                error = "the TLS configuration of the server failed";
                break;
            }
            // Au plus la borne des fichiers des réglages (les routes vérifient la borne actuelle) ; une
            // connexion inactive depuis une seconde part, pour que les sondages des icônes ne retiennent
            // aucun worker.
            server->set_payload_max_length(static_cast<size_t>(2048 + 1) << 20);
            server->set_keep_alive_timeout(1);
            server->set_keep_alive_max_count(20);
            server->set_read_timeout(30);
            server->set_write_timeout(60);
            server->new_task_queue = []() { return new httplib::ThreadPool(8, 32, 64); };
            // Permet de reprendre rapidement le port après l'arrêt de l'instance précédente.
            server->set_socket_options([](socket_t sock) {
                httplib::set_socket_opt(sock, SOL_SOCKET, SO_REUSEADDR, 1);
            });
            // L'exécution précédente, ou le processus précédent, peut encore être en train de libérer le
            // port : retenté pendant dix secondes.
            bool bound = false;
            for (int attempt = 0; attempt < 40 && !bound && !stopping_; ++attempt)
            {
                if (attempt > 0) std::this_thread::sleep_for(std::chrono::milliseconds(250));
                bound = server->bind_to_port("127.0.0.1", port_);
            }
            if (!bound)
            {
                error = "the port " + std::to_string(port_) + " is in use or cannot be opened";
                break;
            }
            install_guards(*server, *this);
            install_routes(*server, *this);
            log_info("server: https://localhost:" + std::to_string(port_) + "/");
            lan = start_lan_server(*this, st, lan_thread);
            // stop() arrête les deux serveurs, maintenant ou dès qu'il est appelé.
            httplib::Server* main_server = server.get();
            httplib::Server* lan_server = lan.get();
            set_stop_hook([main_server, lan_server]() {
                main_server->stop();
                if (lan_server) lan_server->stop();
                http_cancel_all("the service stops");
            });
            server->listen_after_bind();
            ok = true;
        } while (false);
        if (lan) lan->stop();
        if (lan_thread.joinable()) lan_thread.join();
        set_stop_hook(nullptr);
        http_cancel_all("the service stops");
        close();
        if (ok) log_info("service: stopped");
        return ok;
    }
}
