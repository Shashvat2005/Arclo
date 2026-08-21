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

    // Two overlapping names is the floor. `water` alone appears in both
    // schemas and in plenty of one-layer archives, and guessing from it would
    // hand the archive a style that draws a single blue rectangle.
    return bestScore >= 2 ? best : VectorSchema.unknown;
  }

  static VectorSchema fromName(String? name) => VectorSchema.values.firstWhere(
    (schema) => schema.name == name,
    orElse: () => VectorSchema.unknown,
  );
}
