// Copyright (C) 2026 Cydral Technology (cydraltechnology@gmail.com)
// License: Boost Software License   See LICENSE.txt for the full license.
#ifndef PSEUDALIS_COMMON_VERSION_H_
#define PSEUDALIS_COMMON_VERSION_H_

/*
    L'anonymisation de Gulliver (ex-Pseudalis, dont le fork numérotait les versions à part jusqu'à 4.1.1) porte la
    version de Gulliver depuis 8.0.0 : une seule application, un seul numéro.
*/
#include "../../common/version.h"

#define PSEUDALIS_VERSION GULLIVER_VERSION
#define PSEUDALIS_PRODUCT_NAME "Anonymisation"
#define PSEUDALIS_FULL_NAME "Anonymisation de Gulliver"
#define PSEUDALIS_EDITION GULLIVER_EDITION
#define PSEUDALIS_COPYRIGHT GULLIVER_COPYRIGHT
#define PSEUDALIS_AUTHOR_NAME GULLIVER_AUTHOR_NAME

#endif // PSEUDALIS_COMMON_VERSION_H_
