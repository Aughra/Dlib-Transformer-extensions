// Copyright (C) 2026 Cydral Technology (cydraltechnology@gmail.com)
// License: Boost Software License   See LICENSE.txt for the full license.
#include <httplib.h>

#include "pseudonyms.h"

#include <algorithm>
#include <chrono>
#include <cstdlib>
#include <memory>
#include <thread>

#include "../common/log.h"
#include "../common/platform.h"
#include "certificates.h"
#include "crypto.h"
#include "http_fetch.h"
#include "tls_client.h"

namespace gulliver
{

    namespace
    {
        std::mutex test_origin_m;
        std::string test_origin;

        // Les raisons de ne pas joindre Pseudalis que l'état nomme par un code, que l'icône traduit.
        const char* const pseudalis_not_installed = "Pseudalis is not installed";
        const char* const pseudalis_no_authority = "the local authority of Pseudalis is missing";
        const char* const pseudalis_unprotected = "the data folder of Pseudalis is not protected";

        std::string pseudalis_code(const std::string& reason)
        {
            if (reason == pseudalis_not_installed) return "not_installed";
            if (reason == pseudalis_no_authority) return "no_authority";
            if (reason == pseudalis_unprotected) return "unprotected";
            return "failed";
        }

        // Lancée depuis le socket d'un client sur le point de se connecter, une fois les requêtes du service annulées.
        struct request_cancelled
        {
        };

        // Si le point de code cp compte comme un caractère de mot : une lettre, un chiffre ou '_'.
        bool word_code_point(uint32_t cp)
        {
            if (cp < 0x80) return (cp >= '0' && cp <= '9') || (cp >= 'a' && cp <= 'z') || (cp >= 'A' && cp <= 'Z')
                || cp == '_';
            // La ponctuation, les espaces et les symboles du Latin-1, de la ponctuation générale et du CJK.
            if (cp < 0xC0 || cp == 0xD7 || cp == 0xF7) return false;
            if (cp >= 0x2000 && cp <= 0x2BFF) return false;
            if (cp >= 0x3000 && cp <= 0x303F) return false;
            if (cp >= 0xFE30 && cp <= 0xFE4F) return false;
            if (cp >= 0xFF00 && cp <= 0xFF0F) return false;
            return true;
        }

        // Le point de code qui commence en s[i], avec sa longueur dans n ; U+FFFD pour une séquence invalide.
        uint32_t code_point_at(const std::string& s, size_t i, size_t& n)
        {
            const unsigned char c = static_cast<unsigned char>(s[i]);
            n = 1;
            if (c < 0x80) return c;
            size_t len = c >= 0xF0 ? 4 : c >= 0xE0 ? 3 : c >= 0xC0 ? 2 : 0;
            if (len == 0 || i + len > s.size()) return 0xFFFD;
            uint32_t cp = c & (0x7F >> len);
            for (size_t k = 1; k < len; ++k)
            {
                const unsigned char d = static_cast<unsigned char>(s[i + k]);
                if ((d & 0xC0) != 0x80) return 0xFFFD;
                cp = (cp << 6) | (d & 0x3F);
            }
            n = len;
            return cp;
        }

        // Le dernier point de code de s, 0 quand s est vide.
        uint32_t last_code_point(const std::string& s)
        {
            if (s.empty()) return 0;
            size_t i = s.size() - 1;
            while (i > 0 && (static_cast<unsigned char>(s[i]) & 0xC0) == 0x80 && s.size() - i < 4) --i;
            size_t n = 0;
            const uint32_t cp = code_point_at(s, i, n);
            return i + n == s.size() ? cp : 0xFFFD;
        }

        bool begins_with_word(const std::string& token)
        {
            size_t n = 0;
            return !token.empty() && word_code_point(code_point_at(token, 0, n));
        }

        bool ends_with_word(const std::string& token)
        {
            return word_code_point(last_code_point(token));
        }

        // Les mots d'un texte séparés par des espaces.
        std::vector<std::string> words_of(const std::string& text)
        {
            std::vector<std::string> words;
            size_t i = 0;
            while (i < text.size())
            {
                const size_t b = text.find_first_not_of(' ', i);
                if (b == std::string::npos) break;
                const size_t e = std::min(text.find(' ', b), text.size());
                words.push_back(text.substr(b, e - b));
                i = e;
            }
            return words;
        }

        // Le texte d'une étiquette [[TYPE:body#CHECK]], vide quand token n'est pas une étiquette.
        std::string tag_body(const std::string& token)
        {
            if (token.size() < 8 || token.compare(0, 2, "[[") != 0 || token.compare(token.size() - 2, 2, "]]") != 0)
                return std::string();
            const size_t colon = token.find(':');
            const size_t hash = token.rfind('#');
            if (colon == std::string::npos || hash == std::string::npos || hash <= colon + 1) return std::string();
            return token.substr(colon + 1, hash - colon - 1);
        }

        std::string error_of(const httplib::Result& r, const json& answer)
        {
            if (!r) return "Pseudalis does not answer";
            const std::string message = answer["error"].is_string() ? answer["error"].as_string()
                : answer["error"]["message"].as_string();
            return "Pseudalis refuses the text (HTTP " + std::to_string(r->status) + ")"
                + (message.empty() ? std::string() : ": " + message.substr(0, 300));
        }
    }

    // ----------------------------------------------------------------------------------------

    namespace
    {
        // Arrête un client depuis un thread à lui, ou sur place quand le système refuse le thread.
        void stop_client(const std::shared_ptr<httplib::Client>& c)
        {
            try
            {
                std::thread([c]() { c->stop(); }).detach();
            }
            catch (const std::exception&)
            {
                c->stop();
            }
        }
    }

    void cancellable::cancel()
    {
        cancelled_ = true;
        std::shared_ptr<httplib::Client> c;
        {
            std::lock_guard<std::mutex> lock(m_);
            c = client_;
        }
        if (c) stop_client(c);
    }

    void cancellable::hold(const std::shared_ptr<httplib::Client>& c)
    {
        {
            std::lock_guard<std::mutex> lock(m_);
            client_ = c;
        }
        // Soit cancel() trouve le client, soit le client trouve le drapeau.
        if (cancelled_) stop_client(c);
    }

    void cancellable::release()
    {
        std::lock_guard<std::mutex> lock(m_);
        client_.reset();
    }

    // ----------------------------------------------------------------------------------------

    std::string pseudalis_client::pseudalis_data_dir()
    {
        const char* home = std::getenv("PSEUDALIS_HOME");
        if (home && *home) return dir_exists(home) ? std::string(home) : std::string();
        const char* user = std::getenv("HOME");
        const std::string dir = user ? join_path(user, ".local/share/pseudalis") : std::string();
        return dir_exists(dir) ? dir : std::string();
    }

    void pseudalis_client::endpoint_for_tests(const std::string& origin)
    {
        std::lock_guard<std::mutex> lock(test_origin_m);
        test_origin = origin;
    }

    bool pseudalis_client::probe(endpoint& e, std::string& reason)
    {
        {
            std::lock_guard<std::mutex> lock(test_origin_m);
            if (!test_origin.empty())
            {
                e.origin = test_origin;
                e.ca.clear();
                return true;
            }
        }
        const std::string dir = pseudalis_data_dir();
        if (dir.empty())
        {
            reason = pseudalis_not_installed;
            return false;
        }
        const std::string settings_path = join_path(dir, "settings.json");
        e.ca = join_path(join_path(dir, "certificates"), "pseudalis-authority.crt");
        if (!file_exists(e.ca))
        {
            reason = pseudalis_no_authority;
            return false;
        }
        /*
            Un dossier, une autorité ou des réglages qu'un autre compte que celui du service ou root
            aurait pu écrire ne sont pas ceux de Pseudalis : les textes iraient à celui qui les a
            placés.  Sur le Mac (fork pour macOS), le dossier et ses certificats sont vérifiés
            eux-mêmes, avec leurs parents (owned_by_system()), sans parcourir le lecteur ni le
            coffre de Pseudalis, comme le ferait folder_admin_only().
        */
        if (!owned_by_system(dir) || !owned_by_system(join_path(dir, "certificates")) || !owned_by_system(e.ca)
            || (file_exists(settings_path) && !owned_by_system(settings_path)))
        {
            reason = pseudalis_unprotected;
            return false;
        }
        int port = 8444;
        std::string text;
        json settings;
        if (read_file(settings_path, text, 1u << 20) && json::parse(text, settings))
        {
            const long long p = settings["port"].as_int(8444);
            port = p >= 1 && p <= 65535 ? static_cast<int>(p) : 8444;
        }
        e.origin = "https://localhost:" + std::to_string(port);
        return true;
    }

    bool pseudalis_client::reach(endpoint& e, std::string& error)
    {
        /*
            L'état est vérifié de nouveau une fois par minute, par un seul appelant à la fois et
            hors du verrou, les autres attendant son résultat, qui lit quelques fichiers.
        */
        {
            std::unique_lock<std::mutex> lock(m_);
            checked_cv_.wait(lock, [this]() { return !checking_; });
            if (checked_ && now_unix() - checked_ < 60)
            {
                e = endpoint_;
                error = reason_;
                return found_;
            }
            checking_ = true;
        }
        endpoint found_at;
        std::string why;
        bool found = false;
        // Quoi que lance la recherche, les appelants qui l'attendent reçoivent son résultat.
        try
        {
            found = probe(found_at, why);
        }
        catch (const std::exception& x)
        {
            why = x.what();
        }
        catch (...)
        {
            why = "the search of Pseudalis failed";
        }
        std::lock_guard<std::mutex> lock(m_);
        checking_ = false;
        checked_ = now_unix();
        found_ = found;
        endpoint_ = found_at;
        reason_ = why;
        e = found_at;
        error = why;
        checked_cv_.notify_all();
        return found;
    }

    void pseudalis_client::set_direct(direct_access d)
    {
        std::lock_guard<std::mutex> lock(m_);
        direct_ = std::move(d);
    }

    bool pseudalis_client::direct(direct_access& d)
    {
        {
            std::lock_guard<std::mutex> lock(m_);
            d = direct_;
        }
        return d.available && d.anonymize && d.available();
    }

    json pseudalis_client::status()
    {
        direct_access d;
        if (direct(d))
        {
            // Pseudalis ouvert dans le service (7.38.0) : trouvé, sans port à joindre.
            json j = json::object();
            j["found"] = true;
            j["port"] = 0LL;
            j["reason"] = std::string();
            j["code"] = std::string();
            j["inside"] = true;
            return j;
        }
        endpoint e;
        std::string reason;
        const bool found = reach(e, reason);
        json j = json::object();
        j["found"] = found;
        const size_t colon = e.origin.rfind(':');
        j["port"] = found && colon != std::string::npos ? std::atoll(e.origin.c_str() + colon + 1) : 0LL;
        j["reason"] = found ? std::string() : reason;
        j["code"] = found ? std::string() : pseudalis_code(reason);
        return j;
    }

    bool pseudalis_client::post(const endpoint& e, const std::string& path, const json& body, cancellable* cancel,
        json& answer, std::string& error)
    {
        const std::string payload = body.dump();
        const auto start = std::chrono::steady_clock::now();
        for (;;)
        {
            std::shared_ptr<httplib::Client> c;
            if (!e.ca.empty() && e.origin.compare(0, 8, "https://") == 0)
            {
                // Le certificat nomme localhost, joint en 127.0.0.1 seulement, où aucun autre compte n'écoute ;
                // il est vérifié contre l'autorité de Pseudalis seule, par le TLS d'Apple (tls_client.h).
                tls_route route;
                route.host = "localhost";
                route.address = "127.0.0.1";
                const size_t colon = e.origin.rfind(':');
                route.port = colon != std::string::npos ? std::atoi(e.origin.c_str() + colon + 1) : 443;
                route.ca_path = e.ca;
                route.connect_seconds = 3;
                c = https_client(route, error);
                if (!c) return false;
            }
            else c = std::make_shared<httplib::Client>(e.origin);
            c->set_connection_timeout(3);
            // La détection dans un long texte prend son temps sur le processeur.
            c->set_read_timeout(300);
            c->set_write_timeout(60);
            c->set_keep_alive(false);
            /*
                Pseudalis répond sur cet ordinateur, en mode hors ligne aussi, qui annule les
                téléchargements : l'annulation de sa réponse termine la requête, et l'arrêt du
                service aussi, par son inscription (http_cancel_all()).
            */
            c->set_socket_options([cancel](socket_t sock) {
                if (!(cancel && cancel->cancelled())) return;
                httplib::detail::close_socket(sock);
                throw request_cancelled();
            });
            http_registration registered(c);
            if (cancel) cancel->hold(c);
            httplib::Result r;
            bool thrown = false;
            if (!(cancel && cancel->cancelled()))
            {
                try
                {
                    r = c->Post(path, payload, "application/json");
                }
                catch (...)
                {
                    thrown = true;
                }
            }
            if (cancel) cancel->release();
            if (thrown || (cancel && cancel->cancelled()))
            {
                error = "the request to Pseudalis was cancelled";
                return false;
            }
            answer = r ? json::parse_or_null(r->body) : json();
            if (r && r->status == 200 && answer.is_object()) return true;
            /*
                Pseudalis occupé par des fichiers répond 503 un moment : le texte l'attend, deux
                minutes au plus, à moins que sa requête ne se termine.
            */
            const bool busy = r && r->status == 503;
            if (!busy || std::chrono::steady_clock::now() - start > std::chrono::seconds(120))
            {
                error = busy ? std::string("Pseudalis is busy with other files: try again in a moment")
                    : error_of(r, answer);
                if (!r)
                {
                    // Recherché de nouveau au texte suivant : il s'est peut-être arrêté, ou a changé de port.
                    std::lock_guard<std::mutex> lock(m_);
                    checked_ = 0;
                }
                return false;
            }
            for (int i = 0; i < 20 && !(cancel && cancel->cancelled()); ++i)
                std::this_thread::sleep_for(std::chrono::milliseconds(100));
        }
    }

    bool pseudalis_client::protect(const std::string& text, bool tags, cancellable* cancel, std::string& out,
        std::vector<std::pair<std::string, std::string>>& values, std::string& error)
    {
        // Des pseudonymes seuls, sans étiquettes (fork pour macOS, Pseudalis 3.1.0) : tags est toujours faux ici.
        (void)tags;
        values.clear();
        direct_access d;
        const bool inside = direct(d);
        endpoint e;
        if (!inside && !reach(e, error))
        {
            error = "the pseudonymization is unavailable: " + error;
            return false;
        }
        /*
            La clé de séance de Pseudalis (fork pour macOS) : une même valeur garde le même
            pseudonyme d'un texte à l'autre tant que Pseudalis tourne, et la réponse donne la valeur
            de chaque pseudonyme écrit, en un seul appel.  L'original demandait ces valeurs par un
            second appel à /v1/text/restore, que les pseudonymes sans retour de Pseudalis 3.0.0 ne
            permettent plus.
        */
        json body = json::object();
        body["text"] = text;
        body["session"] = true;
        json answer;
        if (inside)
        {
            // Le même travail que la route, sans HTTPS : Pseudalis ouvert dans le service (7.38.0).
            std::string text_answer;
            if (!d.anonymize(text, cancel, text_answer, error)) return false;
            answer = json::parse_or_null(text_answer);
        }
        else if (!post(e, "/v1/text/anonymize", body, cancel, answer, error))
            return false;
        out = answer["text"].as_string();
        if (!answer["values"].is_array())
        {
            /*
                Un Pseudalis antérieur à 3.1.0 ignore session : ses pseudonymes ne reviendraient pas,
                et une réponse les montrerait.  Le texte ne part pas.
            */
            out.clear();
            error = "the pseudonymization is unavailable: Pseudalis 3.1.0 or later is needed for the relay";
            return false;
        }
        for (const json& v : answer["values"].elements())
        {
            const std::string substitute = v["substitute"].as_string(), value = v["value"].as_string();
            if (!substitute.empty() && !value.empty() && substitute != value
                && out.find(substitute) != std::string::npos)
                values.emplace_back(substitute, value);
        }
        return true;
    }

    // ----------------------------------------------------------------------------------------

    pseudonym_memory::pseudonym_memory() {}

    pseudonym_memory::pseudonym_memory(const limits& l) : limits_(l) {}

    pseudonym_memory::~pseudonym_memory()
    {
        clear();
    }

    int64_t pseudonym_memory::now() const
    {
        return time_for_tests_ ? time_for_tests_ : now_unix();
    }

    void pseudonym_memory::set_time_for_tests(int64_t t)
    {
        std::lock_guard<std::mutex> lock(m_);
        time_for_tests_ = t;
    }

    void pseudonym_memory::drop_text(std::map<std::string, text_entry>::iterator it)
    {
        text_bytes_ -= it->second.bytes;
        text_lru_.erase(it->second.lru);
        texts_.erase(it);
    }

    void pseudonym_memory::drop_value(std::map<std::string, value_entry>::iterator it)
    {
        value_bytes_ -= it->second.bytes;
        value_lru_.erase(it->second.lru);
        wipe_secret(it->second.value);
        values_.erase(it);
    }

    void pseudonym_memory::trim()
    {
        const int64_t t = now();
        while (!text_lru_.empty())
        {
            auto it = texts_.find(text_lru_.back());
            if (texts_.size() <= limits_.texts && text_bytes_ <= limits_.text_bytes
                && t - it->second.used < limits_.max_idle)
                break;
            drop_text(it);
        }
        while (!value_lru_.empty())
        {
            auto it = values_.find(value_lru_.back());
            if (values_.size() <= limits_.values && value_bytes_ <= limits_.value_bytes
                && t - it->second.used < limits_.max_idle)
                break;
            drop_value(it);
        }
    }

    bool pseudonym_memory::protect(const std::string& text, bool tags, pseudalis_client& client,
        cancellable* cancel, std::string& out, std::map<std::string, std::string>& values, std::string& error)
    {
        const std::string key = sha256_hex(std::string(tags ? "1" : "0") + text);
        {
            std::lock_guard<std::mutex> lock(m_);
            trim();
            auto it = texts_.find(key);
            if (it != texts_.end())
            {
                // Un texte dont toutes les valeurs restent : celles des autres ont été oubliées depuis.
                bool whole = true;
                for (const std::string& token : it->second.tokens) whole = whole && values_.count(token) > 0;
                if (whole)
                {
                    const int64_t t = now();
                    it->second.used = t;
                    text_lru_.splice(text_lru_.begin(), text_lru_, it->second.lru);
                    for (const std::string& token : it->second.tokens)
                    {
                        value_entry& v = values_[token];
                        v.used = t;
                        value_lru_.splice(value_lru_.begin(), value_lru_, v.lru);
                        values[token] = v.value;
                    }
                    out = it->second.out;
                    return true;
                }
                drop_text(it);
            }
        }
        std::vector<std::pair<std::string, std::string>> found;
        if (!client.protect(text, tags, cancel, out, found, error)) return false;
        std::lock_guard<std::mutex> lock(m_);
        const int64_t t = now();
        text_entry entry;
        entry.out = out;
        entry.used = t;
        entry.bytes = key.size() + out.size();
        for (auto& f : found)
        {
            values[f.first] = f.second;
            entry.tokens.push_back(f.first);
            entry.bytes += f.first.size();
            auto v = values_.find(f.first);
            if (v == values_.end())
            {
                value_entry ve;
                ve.value = f.second;
                ve.bytes = f.first.size() + f.second.size();
                value_lru_.push_front(f.first);
                ve.lru = value_lru_.begin();
                ve.used = t;
                value_bytes_ += ve.bytes;
                values_.emplace(f.first, std::move(ve));
            }
            else
            {
                if (v->second.value != f.second)
                {
                    value_bytes_ = value_bytes_ - v->second.bytes + f.first.size() + f.second.size();
                    wipe_secret(v->second.value);
                    v->second.value = f.second;
                    v->second.bytes = f.first.size() + f.second.size();
                }
                v->second.used = t;
                value_lru_.splice(value_lru_.begin(), value_lru_, v->second.lru);
            }
            wipe_secret(f.second);
        }
        // Un texte plus grand que la mémoire elle-même est protégé à chacun de ses envois.
        if (entry.bytes <= limits_.text_bytes)
        {
            auto old = texts_.find(key);
            if (old != texts_.end()) drop_text(old);
            text_lru_.push_front(key);
            entry.lru = text_lru_.begin();
            text_bytes_ += entry.bytes;
            texts_.emplace(key, std::move(entry));
        }
        trim();
        return true;
    }

    void pseudonym_memory::clear()
    {
        std::lock_guard<std::mutex> lock(m_);
        for (auto& v : values_) wipe_secret(v.second.value);
        values_.clear();
        value_lru_.clear();
        value_bytes_ = 0;
        texts_.clear();
        text_lru_.clear();
        text_bytes_ = 0;
    }

    json pseudonym_memory::stats()
    {
        std::lock_guard<std::mutex> lock(m_);
        trim();
        json j = json::object();
        j["texts"] = static_cast<long long>(texts_.size());
        j["values"] = static_cast<long long>(values_.size());
        j["bytes"] = static_cast<long long>(text_bytes_ + value_bytes_);
        return j;
    }

    // ----------------------------------------------------------------------------------------

    stream_restorer::stream_restorer(const std::map<std::string, std::string>& values) : by_byte_(256)
    {
        for (const auto& kv : values)
        {
            // Un substitut d'un octet remplacerait des lettres : sa valeur reste à l'écart.
            if (kv.first.size() >= 2 && kv.first != kv.second) add(kv.first, kv.second, true);
            const std::string body = tag_body(kv.first);
            if (body.size() >= 4 && body != kv.second) add(body, kv.second, true);
        }
        // Les mots des substituts de plusieurs mots, chacun avec le mot de sa valeur.
        for (const auto& kv : values)
        {
            const std::string body = tag_body(kv.first);
            const std::vector<std::string> from = words_of(body.empty() ? kv.first : body);
            const std::vector<std::string> to = words_of(kv.second);
            if (from.size() < 2 || from.size() != to.size()) continue;
            for (size_t i = 0; i < from.size(); ++i)
                if (from[i].size() >= 4 && from[i] != to[i]) add(from[i], to[i], false);
        }
        for (size_t i = 0; i < tokens_.size(); ++i)
            if (!ambiguous_[i]) by_byte_[static_cast<unsigned char>(tokens_[i].first[0])].push_back(i);
        for (auto& list : by_byte_)
            std::stable_sort(list.begin(), list.end(),
                [this](size_t a, size_t b) { return tokens_[a].first.size() > tokens_[b].first.size(); });
    }

    stream_restorer::~stream_restorer()
    {
        for (auto& t : tokens_) wipe_secret(t.second);
        wipe_secret(pending_);
        wipe_secret(tail_);
    }

    void stream_restorer::add(const std::string& token, const std::string& value, bool whole)
    {
        auto it = index_.find(token);
        if (it == index_.end())
        {
            index_[token] = tokens_.size();
            tokens_.emplace_back(token, value);
            ambiguous_.push_back(false);
            whole_.push_back(whole);
            return;
        }
        // Un substitut entier garde sa valeur ; un mot qui représente deux valeurs n'en représente aucune.
        const size_t i = it->second;
        if (whole_[i] || tokens_[i].second == value) return;
        ambiguous_[i] = true;
    }

    std::string stream_restorer::feed(const std::string& chunk)
    {
        pending_ += chunk;
        return run(false);
    }

    std::string stream_restorer::finish()
    {
        std::string out = run(true);
        pending_.clear();
        return out;
    }

    std::string stream_restorer::run(bool end)
    {
        std::string out;
        size_t i = 0;
        const size_t n = pending_.size();
        while (i < n)
        {
            const auto& candidates = by_byte_[static_cast<unsigned char>(pending_[i])];
            bool matched = false, wait = false;
            if (!candidates.empty())
            {
                const bool word_before = word_code_point(last_code_point(tail_));
                for (size_t c : candidates)
                {
                    const std::string& token = tokens_[c].first;
                    if (word_before && begins_with_word(token)) continue;
                    const size_t left = n - i;
                    if (left < token.size())
                    {
                        // Le début d'un substitut plus long, que le morceau suivant peut compléter.
                        if (!end && token.compare(0, left, pending_, i, left) == 0)
                        {
                            wait = true;
                            break;
                        }
                        continue;
                    }
                    if (pending_.compare(i, token.size(), token) != 0) continue;
                    if (ends_with_word(token))
                    {
                        if (i + token.size() == n && !end)
                        {
                            // Le caractère qui suit dit si le mot finit là.
                            wait = true;
                            break;
                        }
                        size_t len = 0;
                        if (i + token.size() < n && word_code_point(code_point_at(pending_, i + token.size(), len)))
                            continue;
                    }
                    out += tokens_[c].second;
                    tail_ = token.substr(token.size() >= 4 ? token.size() - 4 : 0);
                    i += token.size();
                    matched = true;
                    break;
                }
            }
            if (wait) break;
            if (matched) continue;
            out += pending_[i];
            tail_ += pending_[i];
            if (tail_.size() > 8) tail_.erase(0, tail_.size() - 4);
            ++i;
        }
        pending_.erase(0, i);
        return out;
    }

}
