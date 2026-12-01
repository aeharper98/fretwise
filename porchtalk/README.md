# Porch Talk

A lock screen widget that shows a saying people say where you are, a new one every day, never repeating until every saying for where you are has been shown (and one from there when you travel somewhere it isn't said). Tap it and
the app explains what it means, where you'll hear it, where it comes from (when anyone knows), and how
to use it, with Hear it (read aloud in the region's accent where iOS has one), Save and Share.

- **Widget**: Lock Screen (rectangular and inline) and Home Screen (small and medium). Touch and hold,
  Edit Widget, to set it to a region instead of where you are.
- **App**: Here (where you are, today's saying, more from around here), Explore (every region),
  Saved.
- **Where you are**: the app and the widget each find your location (While Using the App or Widgets),
  reverse geocode it to a country, state and town, and match that against `data/places.json`. No
  location is stored anywhere but the phone.

## Sayings

`data/regions/<id>.json` holds one region: its name, country, voice (`lang`), a blurb and its sayings.
Each saying has `id`, `text`, `means`, and optionally `where`, `origin` (only when it's documented;
say so when a popular story is unproven), `example`, `say` (pronunciation), `literal` (word for word,
for other languages) and `also` (other regions that say it). `data/places.json` is an ordered list of
rules from country, state or province, town and coordinates to regions; the first match wins.

After editing, run `python3 porchtalk/tools/build.py`: it checks everything and writes
`Shared/sayings.json` and `Widget/PlaceChoice.swift` (the widget's place list). CI runs it with
`--check`.

## Building

The Xcode project is generated: `brew install xcodegen && xcodegen generate --spec porchtalk/project.yml`.
The **Build Porch Talk for TestFlight** workflow (`.github/workflows/porchtalk.yml`) uses the same
App Store Connect secrets as Fretwise. It registers the app IDs `com.aeharper98.porchtalk` and
`com.aeharper98.porchtalk.widget`, builds, signs, and uploads to TestFlight once the app exists in
App Store Connect (Apps, +, New App, iOS, bundle ID `com.aeharper98.porchtalk`). Apple's API can't
create that app record, so it's a one-time step on the website.
