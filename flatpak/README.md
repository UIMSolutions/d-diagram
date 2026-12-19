# D-Diagram als Flatpak

App-ID: `io.github.UIMSolutions.d_diagram` · Runtime: GNOME 51 · Compiler: ldc (SDK-Erweiterung 26.08)

| Datei | Zweck |
|---|---|
| `io.github.UIMSolutions.d_diagram.yml` | Flatpak-Manifest (baut die `desktop`-Konfiguration) |
| `dub-sources.json` | dub-Abhängigkeiten als Offline-Quellen (generiert) |
| `generate-dub-sources.py` | erzeugt `dub-sources.json` aus `../dub.selections.json` |
| `d-diagram.sh` | Starter: Daten in `~/.var/app/<app-id>/data/d-diagram` |
| `*.desktop`, `*.metainfo.xml` | Menüeintrag und AppStream-Metadaten |

## Bauen und installieren

```bash
# einmalig: Runtime, SDK und Compiler-Erweiterungen
flatpak install --user flathub org.gnome.Sdk//51 org.gnome.Platform//51 \
    org.freedesktop.Sdk.Extension.ldc//26.08 org.freedesktop.Sdk.Extension.llvm22//26.08

# im Projektverzeichnis
flatpak-builder --user --install --force-clean --state-dir=.flatpak-builder \
    build-dir flatpak/io.github.UIMSolutions.d_diagram.yml
flatpak run io.github.UIMSolutions.d_diagram
```

## Weitergeben (Bundle)

```bash
flatpak-builder --force-clean --state-dir=.flatpak-builder --repo=repo \
    build-dir flatpak/io.github.UIMSolutions.d_diagram.yml
flatpak build-bundle repo D-Diagram.flatpak io.github.UIMSolutions.d_diagram \
    --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo
# Zielrechner:
flatpak install --user D-Diagram.flatpak
```

## Hinweise

- Nach jeder Änderung an `dub.selections.json`: `./flatpak/generate-dub-sources.py`.
- Die Sandbox hat **keinen Netzwerkzugriff**. Der eingebaute Server lauscht auf
  `127.0.0.1:8097` im eigenen Netzwerk-Namespace der Sandbox. Damit gibt es keinen Konflikt
  mit einer Instanz auf dem Host. `GIO_USE_PROXY_RESOLVER=dummy` und
  `GIO_USE_NETWORK_MONITOR=base` sind nötig, weil die Portale sonst „NotAllowed“ melden und
  WebKit die Seite nicht lädt.
- Ressourcen (`public/`, `config/`) liegen unter `/app/share/diagramm/`. Der Fenstertitel wird
  beim Bauen in der installierten `config/default.json` auf „D-Diagram“ gesetzt.
- Für Flathub muss die Quelle im Manifest von `type: dir` auf ein `git`-Tag umgestellt werden.
