# Arclo

**Every drive, drawn.**

Arclo records where you went and draws it on a map. Trips, routes, stops and
vehicles live in one SQLite database on the device; nothing is uploaded and
there is no account to sign in to.

- **Tracking** — start, pause, resume and stop a recording, with automatic stop
  detection, GPS filtering, background recording and interrupted-trip recovery.
- **Tracking settings** — GPS accuracy, automatic stops, route filtering,
  and advanced speed, drift, and heading thresholds.
- **Maps** — OpenStreetMap, MapTiler, any custom XYZ server, and offline raster
  or vector archives (MBTiles and PMTiles) that work in airplane mode.
- **History** — search, filters, sorting, favourites, collections and month
  grouping, with per-trip statistics and a full-screen route map.
- **Compass** — a standalone compass, on its own tab.

Navigation is implemented and deliberately switched off for V1.0. See
[Navigation](#navigation--implemented-and-frozen-out-of-v10) for what that
means and what has to happen before it is turned on.

## Brand

The mark is one arc and one node: the node's centre sits on the arc's own
58-unit circle, so it reads as something continuing along a route rather than a
dot parked beside it. Two primitives, no arrow, no compass rose, no car.

`lib/design/brand/trace_mark.dart` draws it from that geometry and takes its two
colours from the app's palette, so the splash mark is the same blue as the
controls on Home in either theme. The launcher icons are rasterised from the
same numbers — `AppIcon-1024-{light,dark,tinted}.png` for iOS, an adaptive icon
with a monochrome layer for Android.

Every user-visible occurrence of the product name reads from `Arclo` in
`lib/design/brand/arclo_brand.dart` rather than being spelled out, which is what
stops the app drifting back into having three names for itself.

## Getting started

```
flutter pub get
flutter run
```

MapTiler is optional. To compile a key in:

```
flutter run --dart-define=MAPTILER_API_KEY=your_key
```

Without one the app draws OpenStreetMap, which needs no account.

In **Settings → Tracking**, adjust GPS accuracy, automatic stops, and route
filtering. **Advanced Tracking** holds speed, stop drift, and heading
thresholds, with a Core Location activity hint on iOS.

## Testing

Run the unit and widget suite with `flutter test`. Start an Android emulator
or connect a device to run the integration suite.

```sh
flutter devices
flutter test -d <android-device-id> integration_test/android_app_test.dart
```

The Android suite replays GPS fixes and uses a temporary database. It checks
the app flows and samples Liquid Glass pixels in both light and dark mode.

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

### Navigation — implemented, and frozen out of V1.0

**Navigation is disabled in V1.0 release builds.** Automated coverage now
includes a real routing server. Road testing is still pending, so release
builds hide the Home mode selector, the destination
search, the route preview, the guidance card, the speed-limit badge and the
Settings › Navigation section are all hidden. Home offers Tracker and nothing
else.

Nothing was deleted to achieve that. One flag —
`NavigationAvailability.isEnabled` in
`lib/core/navigation/navigation_availability.dart` — gates the entry points;
the models, services, providers, guidance widgets, `TripType.navigation` and
the navigation columns on `Trips` all remain, and
`test/navigation_freeze_test.dart` asserts both halves: that the freeze holds,
and that nothing behind it was removed. Turning it back on is one line, after
the device validation listed at the end of this section.

The rest of this section describes what is behind the flag.

Home's Navigation mode plans and follows a route. Tracker is unchanged.

**The map and the router are two systems.** Any map — OpenStreetMap,
MapTiler, a custom XYZ server, an offline raster or vector archive — works
with any routing provider, and neither reads the other's settings. A
structural test in `test/navigation_isolation_test.dart` enforces this by
checking that neither layer references the other.

**Routing** is `RoutingProvider`, implemented once by `ValhallaRoutingProvider`.
Nothing above it knows Valhalla's JSON. Settings › Navigation chooses the
provider and its server; **there is no default server**, because pointing a
fresh install at somebody else's public deployment would make every user of
this app a load problem for another project. The OSM demo server is offered
in the UI with that warning attached.

| Capability | Valhalla |
|---|---|
| Driving | yes (`auto`) |
| Fastest, Shortest | yes |
| Economy | yes, as a *documented approximation* — see below |
| Balanced | **no** — Valhalla has nothing between fastest and shortest |
| Avoid tolls, highways, ferries | yes |
| Avoid unpaved | **no** — no costing option means this |
| Alternatives | yes, up to 3 |
| Speed limits | only where the server actually returns one |

Each provider declares its `RoutingCapabilities`, and Settings shows only what
the active one honours. A preference it cannot apply is dropped rather than
sent and ignored.

**Economy is not fuel-optimal routing.** No engine the app talks to has a
consumption model. It prefers shorter, steadier, toll-free roads, which
correlates with lower use and is a different claim — the option says so in
the UI.

**Search** is `GeocodingProvider`, implemented by MapTiler using the key
already stored for tiles. Coordinates are parsed locally *before* any request:
`28.6139, 77.2090` needs no key, no network and no account. Longitude-first
input is supported only when it says so (`106.8272 E, 6.1754 S`) — a bare
`100, 20` is rejected rather than silently reinterpreted.

**Guidance** runs off the existing location stream. `LocationService →
TripService → NavigationController`: fixes are pushed in, never subscribed to.
There is exactly one `Geolocator.getPositionStream` in the app and a test
asserts it.

`RouteProgressMatcher` places the vehicle on the route — nearest point,
walked forward from where it was last seen. It is not map matching, and is a
seam so a real matcher can replace it. Rerouting needs a **sustained**
deviation (50 m plus the fix's own error, across four consecutive fixes), so
one bad fix never throws away a good route; arrival needs proximity *and* a
stopped vehicle across three fixes, so driving past does not count.

**Rerouting keeps the trip.** A new route, the same drive, the same
statistics, one Trip row. If routing fails mid-drive the old route stays on
screen and recording continues.

**Planned and actual are never mixed.** The planned route is its own map
layer, drawn under the recorded track; Trip Details shows them in separate
sections. Navigation trips carry an explicit `TripType` — never inferred from
the trip's name — and show a NAV badge in Trips.

**An offline map is not an offline routing graph.** Routing always needs a
connection, and the app says so rather than implying otherwise.

The live Valhalla smoke test checks route geometry, distance, duration, and
the arrival maneuver against a configured server.

```sh
ARCLO_VALHALLA_TEST_ENDPOINT=https://your-valhalla-server.example \
  flutter test test/valhalla_routing_test.dart
```

For road validation, run a debug build with
`flutter run --dart-define=ARCLO_NAVIGATION_FIELD_TEST=true` and configure a
routing server under Settings → Navigation. Check that GPS drift keeps the
current route, a sustained deviation reroutes within the same recorded trip,
and passing a destination across a divided road never ends guidance early.
Confirm arrival while stopped at a destination set back from the road.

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

Vector archives fill that gap differently, because the two renderers fail
differently. A raster archive keeps its layer and lets the network answer the
individual tiles it does not hold. The vector renderer has no such seam —
below an archive's shallowest zoom it returns an empty tile — so in Automatic
the whole basemap swaps to the online provider at those levels. Above the
archive's deepest zoom it stays vector, because the renderer re-draws the
deepest tile's geometry at the larger scale and it stays sharp, unlike a
stretched raster tile. Offline-only does neither: a mode that promises never
to use data keeps that promise, blank levels and all.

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
