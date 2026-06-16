# Pendel

Een macOS-menubalk-app die je volgende metro, tram, bus of trein toont — plus de
bijbehorende marketingwebsite.

De repo is opgesplitst in twee mappen:

| Map | Inhoud |
|---|---|
| [`app/`](app/) | De Swift-app (SwiftPM-package, `build.sh`, icoon, bronnen). Zie [`app/README.md`](app/README.md). |
| [`website/`](website/) | De statische marketingsite (`index.html`, `styles.css`, `assets/`). |

## Snel starten

```bash
# App bouwen, installeren in /Applications en starten:
./app/build.sh

# Website lokaal bekijken:
open website/index.html
```
