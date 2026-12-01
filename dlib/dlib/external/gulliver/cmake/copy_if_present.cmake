# Copyright (C) 2026  papy cyber
# License: Boost Software License   See LICENSE.txt for the full license.
#
# Copie SOURCE dans le dossier DEST quand il existe, sans rien dire sinon (7.37.0) : le moteur de Pseudalis, bâti
# par une autre construction, n'est pas toujours là.
#
#   cmake -DSOURCE=<fichier> -DDEST=<dossier> -P copy_if_present.cmake

if (EXISTS "${SOURCE}")
   file(MAKE_DIRECTORY "${DEST}")
   file(COPY "${SOURCE}" DESTINATION "${DEST}")
endif()
