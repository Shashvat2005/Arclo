# car_tracker

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Maps

The app draws maps with **OpenStreetMap** by default. That needs no account and
no API key, so a fresh install has a working map immediately.

**MapTiler is optional.** It adds the extra styles listed in
`lib/core/map/map_provider.dart` (`MapStyle`), including satellite and
topographic. There are two ways to supply a key, and neither of them is
committing one to this repository:

* **In the app** — Settings › Maps › MapTiler API Key. Stored on the device.
  This is also what the one-time offer on first launch writes.
* **At build time** — for development, so a key does not have to be re-entered
  on every fresh install:

  ```sh
  flutter run --dart-define=MAPTILER_API_KEY=your_key_here
  ```

  A key entered in Settings takes precedence over the compiled-in one.

**Restrict the key.** A key shipped inside a mobile app is readable by anyone
who has the app, so restrict it to this app's bundle identifier in the MapTiler
dashboard (Cloud › Keys › Allowed origins/applications). Treat an unrestricted
client key as public.

The app never logs a key: `MapProviderConfig.toString()` and
`CustomProviderSettings.toString()` deliberately omit the tile URL, because for
MapTiler the key rides on it as a query parameter.

**Custom providers.** Settings › Maps also accepts any XYZ raster template
(`https://…/{z}/{x}/{y}.png`), with an optional key appended as `?key=` or
substituted into a `{key}` placeholder.

Offline maps are **not** implemented. The provider abstraction is the
groundwork — an offline source becomes a further `MapProviderKind` resolving to
local tiles, with no change to any map widget — but nothing in the app claims
offline support today.

### Offline maps

Settings › Maps › Offline Maps imports a map file from Files, iCloud Drive or
another app. The file is copied into the app's Application Support directory
and read in place — nothing is unpacked, and nothing leaves the device.

**Map Source** decides when each source is used:

| Mode | Behaviour |
|---|---|
| Automatic *(default)* | Online provider, falling back to an offline archive per tile when a fetch fails |
| Online only | Network only |
| Offline only | Device only. Never uses data |

**Formats.** The importer identifies files by their contents, not their
extension. MBTiles and PMTiles raster archives are drawn. GeoPackage, GeoTIFF,
Garmin IMG, KML, KMZ and GPX are identified and named, and refused with the
reason — see the phase report for why each one is not drawn yet.

**Tracking never depends on any of this.** A missing, damaged, uncovered or
unreadable map is a blank rectangle and an explanation; the trip keeps
recording. `test/offline_tracking_isolation_test.dart` breaks the map in every
way it can while a recording runs and checks the recording each time.

**Downloading regions is not implemented.** `MapProviderKind` exposes
`supportsOfflineDownload`, which is false for OpenStreetMap (their tile usage
policy prohibits bulk downloading) and for MapTiler raster (licensed per
request). Only a custom server the user controls could permit it.
