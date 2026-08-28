/// Which vector-tile schema an archive uses.
///
/// A vector archive carries geometry, not appearance: the same road is a
/// feature in a layer called `roads` in one schema and `transportation` in
/// another. A style written for one schema draws **nothing at all** against
/// the other — not a degraded map, an empty one — so the schema has to be
/// known before a style can be chosen.
///
/// Identified from the layer names the archive itself declares, never from
/// the file name.
enum VectorSchema {
  /// Protomaps' basemap schema, which is what `pmtiles` builds produce.
  protomaps(
    label: 'Protomaps',
    // Distinctive rather than exhaustive: `earth` and `physical_line` have no
    // counterpart in OpenMapTiles, which is what makes the match decisive.
    signature: {
      'earth',
      'roads',
      'buildings',
      'places',
      'boundaries',
      'water',
      'landuse',
      'physical_line',
      'physical_point',
      'natural',
      'transit',
      'pois',
    },
  ),

  /// The OpenMapTiles schema, produced by tilemaker, planetiler and the
  /// OpenMapTiles toolchain — the most common schema in the wild.
  openMapTiles(
    label: 'OpenMapTiles',
    signature: {
      'transportation',
      'building',
      'place',
      'boundary',
      'water',
      'waterway',
      'landcover',
      'landuse',
      'park',
      'transportation_name',
      'water_name',
      'poi',
      'aeroway',
      'mountain_peak',
    },
  ),

  /// Shortbread, the Geofabrik/tilemaker schema.
  ///
  /// The third schema in wide circulation and the one BBBike, Geofabrik and
  /// plain `tilemaker` produce. Worth naming precisely: its layer names
  /// overlap Protomaps on three incidental words — `buildings`, `boundaries`,
  /// `pois` — which was enough to have a real Shortbread archive identified as
  /// Protomaps and handed a style whose every `source-layer` was absent. The
  /// map drew its background and nothing else, with no error anywhere.
  shortbread(
    label: 'Shortbread',
    signature: {
      'ocean',
      'land',
      'water_polygons',
      'water_lines',
      'water_polygons_labels',
      'water_lines_labels',
      'streets',
      'street_labels',
      'street_labels_points',
      'street_polygons',
      'streets_polygons_labels',
      'place_labels',
      'boundary_labels',
      'boundaries',
      'buildings',
      'sites',
      'addresses',
      'pois',
      'public_transport',
      'aerialways',
      'ferries',
      'bridges',
      'dam_lines',
      'dam_polygons',
      'pier_lines',
      'pier_polygons',
    },
  ),

  /// Recognised as a vector archive, with a layer set matching nothing known.
  ///
  /// Not a failure: it is very likely a perfectly good custom build. It just
  /// cannot be handed a bundled style, because no bundled style knows what
  /// its layers are called.
  unknown(label: 'Custom schema', signature: {});

  const VectorSchema({required this.label, required this.signature});

  final String label;

  /// Layer names that characterise this schema.
  final Set<String> signature;

  bool get isKnown => this != VectorSchema.unknown;

  /// The schema whose signature best matches [layers].
  ///
  /// Scored rather than matched exactly, because real archives are partial:
  /// a city extract may carry no `mountain_peak`, and a minimal build may
  /// carry only roads and water. The schema with the most overlap wins, and a
  /// single shared layer name — `water` belongs to both — is never enough.
  static VectorSchema identify(Iterable<String> layers) {
    final present = layers.map((name) => name.toLowerCase().trim()).toSet();
    if (present.isEmpty) return VectorSchema.unknown;

    VectorSchema best = VectorSchema.unknown;
    var bestScore = 0;

    for (final schema in VectorSchema.values) {
      if (!schema.isKnown) continue;

      final score = schema.signature.intersection(present).length;
      if (score > bestScore) {
        best = schema;
        bestScore = score;
      }
    }

    // Two overlapping names is the floor. `water` alone appears in more than
    // one schema and in plenty of one-layer archives, and guessing from it
    // would hand the archive a style that draws a single blue rectangle.
    if (bestScore < 2) return VectorSchema.unknown;

    // And the winner has to be a clear one. A tie means the evidence points
    // two ways at once, and picking the first is a coin flip that ends in a
    // blank map — which is the failure this whole enum exists to prevent.
    final tied = VectorSchema.values.where(
      (schema) =>
          schema.isKnown &&
          schema != best &&
          schema.signature.intersection(present).length == bestScore,
    );

    return tied.isEmpty ? best : VectorSchema.unknown;
  }

  static VectorSchema fromName(String? name) => VectorSchema.values.firstWhere(
    (schema) => schema.name == name,
    orElse: () => VectorSchema.unknown,
  );
}
