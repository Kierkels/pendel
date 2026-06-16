# Pendel 🚇

Een macOS-menubalk-app die aftelt tot de eerstvolgende **metro E vanaf Rotterdam
Centraal richting Den Haag Centraal**. In de menubalk verschijnt een metro-icoon
met het aantal minuten tot vertrek; dat telt elke seconde/minuut af en springt
automatisch door naar de volgende metro zodra er één vertrekt.

## Functies

- Live aftelling (`🚇 7`) in de menubalk, telt af en schuift automatisch door.
- Klik = dropdown met de volgende ~5 vertrektijden (minuten + klokijd), een link
  naar de RET-storingen/omleidingen, en instellingen.
- **Instelbaar tijdvenster**: het icoon verschijnt alleen tussen een begin- en
  eindtijd (standaard 16:00–19:00) en verbergt zich daarbuiten. Gelijke begin-
  en eindtijd = de hele dag zichtbaar.
- Realtime-tijden wanneer beschikbaar (groen 📡-icoontje), anders de
  dienstregeling. Vervallen ritten worden doorgestreept getoond.

## Bouwen & draaien

```bash
# Ontwikkelen (draait direct, geen bundle):
swift run

# .app-bundle maken (menubalk-agent, geen Dock-icoon):
./build.sh
open Pendel.app
```

### Installeren + automatisch starten

```bash
cp -R Pendel.app /Applications/
open /Applications/Pendel.app
```

Voeg toe aan **Systeeminstellingen → Algemeen → Inlogonderdelen → +** om de app
bij het inloggen automatisch te starten.

> Tip: buiten het tijdvenster verbergt de app zich. Start je 'm handmatig op
> buiten het venster, dan blijft hij die sessie zichtbaar zodat je de
> instellingen altijd kunt openen.

## Databron

Vertrektijden komen van **[transitous](https://transitous.org)**
(MOTIS-API, gratis, geen API-key):

```
GET https://api.transitous.org/api/v1/stoptimes
      ?stopId=nl-OpenOV_NL:S:31008000   # Rotterdam Centraal (metro)
      &mode=SUBWAY&n=60
```

Gefilterd op `routeShortName == "E"` en `headsign` bevat `"Den Haag"`. Er wordt
elke 60 s ververst (alleen als het icoon zichtbaar is); tussendoor telt een
1-seconde-timer lokaal af.

> RET-metro zit **niet** in de klassieke OVapi/KV78turbo REST-feed (alleen
> tram/bus). transitous bundelt de landelijke GTFS(+RT) inclusief RET-metro en
> serveert dat als nette JSON over HTTPS — vandaar deze keuze.

Storingen: de RET-pagina rendert verstoringen client-side en is niet betrouwbaar
te scrapen, daarom is dit een directe link naar
`ret.nl/.../omleidingen-verstoringen.html`.

## Projectstructuur

| Bestand | Rol |
|---|---|
| `Sources/Pendel/PendelApp.swift` | `@main` app, `MenuBarExtra`, menubalk-label |
| `Sources/Pendel/DeparturesStore.swift` | Netwerk, timers, zichtbaarheid, instellingen |
| `Sources/Pendel/Models.swift` | Codable-model + domeinmodel `Departure` |
| `Sources/Pendel/MenuContentView.swift` | Dropdown-UI |
| `Sources/Pendel/SettingsView.swift` | Tijdvenster-instelling |
| `build.sh` | Assembleert `Pendel.app` |
