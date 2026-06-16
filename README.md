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

## Website-deploy

De site wordt automatisch naar **Cloudflare Pages** gepubliceerd (live op
**https://pendel.kierkels.app**) door de GitHub Action
[`.github/workflows/deploy-website.yml`](.github/workflows/deploy-website.yml),
bij elke push naar `main` die `website/**` raakt (of handmatig via *Run workflow*).

Eenmalige setup: zet de repo-secrets `CLOUDFLARE_API_TOKEN` en
`CLOUDFLARE_ACCOUNT_ID`, en koppel daarna `pendel.kierkels.app` als custom domain
aan het Pages-project `pendel`. Details staan boven in het workflow-bestand.
