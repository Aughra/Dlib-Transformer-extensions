// Copyright (C) 2026 Cydral Technology (cydraltechnology@gmail.com)
// License: Boost Software License   See LICENSE.txt for the full license.
#ifndef ANONYMISATION_HOST_PROXY_H_
#define ANONYMISATION_HOST_PROXY_H_

#include <string>

namespace gulliver::anonymisation
{
    struct proxy_address
    {
        std::string host;
        int port = 0;
        std::string user;
        std::string password;
    };

    // [http://][user[:password]@]host[:port][/] ; false pour une autre forme.
    bool parse_proxy(std::string text, proxy_address& p);

    // Si une valeur du réglage "proxy" est valide : "", "none" ou une adresse que lit parse_proxy().
    bool valid_proxy_setting(const std::string& setting);
}

#endif // ANONYMISATION_HOST_PROXY_H_
