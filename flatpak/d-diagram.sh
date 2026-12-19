#!/bin/sh
# Flatpak launcher: keeps the diagram data in the app's private data directory
# (~/.var/app/<app-id>/data/d-diagram) instead of the working directory.
exec /app/bin/diagramm-desktop --data-dir "${XDG_DATA_HOME:-$HOME/.local/share}/d-diagram" "$@"
