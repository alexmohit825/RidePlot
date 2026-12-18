# RidePlot — Bike Route Planner & GPS Cockpit

**RidePlot** (`RidePlot: Bike Route & GPS`) unifies surface-intelligent cycling route planning (Komoot), precision cue-sheet editing & corridor POI search (Ride with GPS), automatic climb profiling (ClimbPro), time-warped wind/weather forecasting (Open-Meteo), low-traffic stress scoring, and a CoreBluetooth handlebar bike computer cockpit with Garmin Varia BLE Radar support.

## Repository Structure
- `cloudflare-worker/` — Live Cloudflare Worker Edge API Gateway (`Valhalla` routing + OSM surface/waytype/LTS enrichment + `Open-Meteo` time-warped weather + `Overpass` POI corridor + KV `Live Safety Beacon`).
- `ios/` — Native Swift 6 / SwiftUI iOS application (`project.yml` via XcodeGen + `ExportOptions.plist`).
- `assets/` — Verified `1024×1024` Apple App Store and `7680×7680` (8K) RidePlot icon masters.
- `.github/workflows/testflight.yml` — Automated `macos-15` Xcode build & TestFlight upload pipeline.
