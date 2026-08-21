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

### Offline maps

Settings › Maps › Offline Maps imports a map file from Files, iCloud Drive or
another app. The file is copied into the app's Application Support directory
and read in place — nothing is unpacked, and nothing leaves the device.

**Map Source** decides when each source is used:

| Mode | Behaviour |
|---|---|
| Automatic *(default)* | An offline archive wherever one covers you, with the online provider filling the gaps and the deeper zooms |
| Online only | Network only |
| Offline only | Device only. Never uses data |

**Zoom.** The layer is bounded by `minNativeZoom`/`maxNativeZoom`, not
`maxZoom`: past an archive's deepest level flutter_map scales its own tiles up
rather than hiding the layer, and in Automatic those levels go to the network
instead.

**Formats.** The importer identifies files by their contents, not their
extension.

| Format | Drawn | Notes |
|---|---|---|
| MBTiles, raster | yes | PNG, JPEG, WebP. AVIF refused — Flutter has no decoder |
| PMTiles, raster | yes | same encodings |
| MBTiles, vector | yes | MVT, through a style |
| PMTiles, vector | yes | MVT, through a style |
| Mapsforge `.map` | no | detected and named; see below |
| OSM PBF | no | raw data, not a map; detected so it can be explained |
| GeoPackage, GeoTIFF, Garmin IMG, KML, KMZ, GPX | no | detected and named |

**Vector maps need a style.** A vector archive holds geometry with no
appearance of its own, so the app reads the `vector_layers` it declares,
identifies the schema (Protomaps or OpenMapTiles), and applies a bundled
light or dark style written for that schema. An archive whose layers match
neither is imported and marked *Needs a style* rather than drawn blank; a
Mapbox/MapLibre `style.json` can be supplied for it, and is checked against
that archive's own layer names before being accepted. A style for the wrong
schema is refused, because it would draw an empty map with no error anywhere.

**Vector rendering is `vector_map_tiles`' `VectorTileLayer`**, an ordinary
`FlutterMap` child. flutter_map keeps the camera, gestures, rotation, markers,
polylines and stop pins in every case, and `AppTileLayer` chooses the renderer
— nothing above it knows vector maps exist. Tiles are read from the local
archive by `LocalVectorTileProvider`; no vector tile is ever fetched.

**Mapsforge is detected but not drawn.** Its renderer draws labels in a
separate pass from the tiles, precisely so they stay upright while the map
rotates. Baking them into tiles for a flutter_map `TileProvider` would rotate
every label with the map, and this app rotates the map vehicle-up. The
abstraction leaves room for it: a Mapsforge renderer becomes another
`OfflineTileSource` with no change to any map widget.

**Raw `.osm.pbf` is not a map.** It is the OpenStreetMap data a map is built
from — an India extract is several gigabytes of untiled, unstyled geometry.
Converting one needs tilemaker, planetiler or osmosis on a computer. The
importer detects it and says so, rather than accepting the file and showing a
blank screen.

**Tracking never depends on any of this.** A missing, damaged, uncovered or
unreadable map is a blank rectangle and an explanation; the trip keeps
recording. `test/offline_tracking_isolation_test.dart` breaks the map in every
way it can while a recording runs and checks the recording each time.

**Dependency note.** `vector_tile_renderer` pins `vector_tile: ^2`, which
pins `protobuf: ^3`, while `pmtiles` 2.x needs `protobuf: ^6`. Nothing
resolves those together, so `pubspec.yaml` carries a `dependency_overrides`
moving `vector_tile` forward to 4.0.0 — the same package regenerated against
protobuf 6. Verified rather than assumed: the renderer imports only
`package:vector_tile/vector_tile.dart`, whose public API is identical between
the two versions. Remove the override once the renderer widens its own
constraint. `vector_map_tiles` is on a `9.0.0-beta` because the stable line is
still pinned to flutter_map 7.

**Downloading regions is not implemented.** `MapProviderKind` exposes
`supportsOfflineDownload`, which is false for OpenStreetMap (their tile usage
policy prohibits bulk downloading) and for MapTiler raster (licensed per
request). Only a custom server the user controls could permit it.
