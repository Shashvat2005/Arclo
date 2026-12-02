enum SettingsSearchEntry {
  preset(
    'Tracking Preset',
    'Tracking',
    'walk|car|custom|walking mode|driving mode',
  ),
  stops('Automatic Stops', 'Tracking', 'parked|stop duration|stationary time'),
  accuracy(
    'Location Accuracy',
    'Tracking',
    'gps battery|precision|power saving|location accuracy mode',
  ),
  routeFilter(
    'Route Filter',
    'Tracking',
    'gps noise|outliers|filter fixes|raw points',
  ),
  maxAccuracy(
    'Ignore fixes less accurate than',
    'Tracking',
    'gps accuracy threshold|maximum accuracy|weak gps',
  ),
  minMovement(
    'Minimum movement between points',
    'Tracking',
    'minimum distance|small movements|movement filter',
  ),
  advanced('Advanced Tracking', 'Tracking', 'tuning|speed limits|gps heading'),
  maxSpeed(
    'Maximum Plausible Speed',
    'Advanced Tracking',
    'speed cap|speed spike|limit impossible speed',
  ),
  jumpTolerance(
    'GPS Jump Tolerance',
    'Advanced Tracking',
    'teleport|location jump|gps drift spike',
  ),
  stationarySpeed(
    'Stationary Speed',
    'Advanced Tracking',
    'start stop|still|parking speed',
  ),
  movingSpeed(
    'Moving Speed',
    'Advanced Tracking',
    'end stop|resume movement|driving speed',
  ),
  stopDrift(
    'Minimum Drift Tolerance',
    'Advanced Tracking',
    'stop drift|gps wandering|parked drift',
  ),
  courseSpeed(
    'Minimum Heading Speed',
    'Advanced Tracking',
    'bearing threshold|car arrow turning|gps direction|course',
  ),
  gpsActivity(
    'GPS Activity Hint',
    'Advanced Tracking',
    'core location|ios motion type',
  ),
  mapSource('Map Source', 'Maps', 'online only|offline only|automatic network'),
  provider(
    'Provider',
    'Maps',
    'map provider|tiles server|openstreetmap|maptiler',
  ),
  mapStyle(
    'Map Style',
    'Maps',
    'dark map|satellite|terrain|basemap appearance',
  ),
  markerColor(
    'Vehicle Marker Color',
    'Maps',
    'car arrow|position icon|marker colour|change car color',
  ),
  mapTilerKey('MapTiler API Key', 'Maps', 'maptiler token|credentials'),
  customProvider('Custom Provider', 'Maps', 'custom tile url|xyz server'),
  offlineMaps(
    'Offline Maps',
    'Maps',
    'import map|downloaded regions|mbtiles|pmtiles|airplane mode',
  ),
  savedPlaces(
    'Saved Places',
    'Maps',
    'favorites|favourites|saved pins|place collections|hide map icons|show saved places on map',
  ),
  theme(
    'Theme',
    'Appearance',
    'dark mode|light mode|system appearance|night mode',
  ),
  about('About', 'General', 'version|app information'),
  privacy(
    'Privacy',
    'General',
    'location data|tracking privacy|where data goes',
  ),
  vehicles('Vehicles', 'Vehicles', 'garage|fuel log|odometer|vehicle profiles'),
  addVehicle('Add Vehicle', 'Vehicles', 'new car|register vehicle'),
  storage(
    'App Storage',
    'Data',
    'storage manager|disk space|storage usage|tile cache|database size|trip storage',
  ),
  exportData(
    'Export Data',
    'Data',
    'backup trips|save copies|export gpx csv json',
  ),
  importData(
    'Import Data',
    'Data',
    'open gpx|import trip files|load csv or json',
  ),
  importFolder(
    'Import Export Folder',
    'Data',
    'restore trips|restore backup|bulk import|import all trips',
  ),
  shareBackup(
    'Share Library Backup',
    'Data',
    'move data to new phone|copy entire library|full backup|save all data',
  ),
  restoreBackup(
    'Restore Library Backup',
    'Data',
    'recover complete backup|restore all data|import full backup',
  ),
  clearTrips(
    'Clear Completed Trips',
    'Data',
    'delete history|remove all trips|erase recordings',
  );

  const SettingsSearchEntry(this.title, this.section, this.aliases);

  final String title;
  final String section;
  final String aliases;

  bool get isAdvanced => section == 'Advanced Tracking';

  static final _tokens = RegExp(r'[a-z0-9]+');
  static const _commonWords = {
    'a',
    'an',
    'the',
    'how',
    'do',
    'i',
    'my',
    'to',
    'of',
    'on',
    'for',
    'can',
    'where',
    'is',
    'change',
    'find',
    'set',
    'show',
    'make',
    'please',
    'use',
  };

  static Iterable<String> _words(String text) =>
      _tokens.allMatches(text.toLowerCase()).map((match) => match[0]!);

  static List<SettingsSearchEntry> search(
    String query,
    Iterable<SettingsSearchEntry> available,
  ) {
    final words = _words(
      query,
    ).where((word) => !_commonWords.contains(word)).toSet();
    if (words.isEmpty) return [];
    final phrase = words.join(' ');
    final results = <({SettingsSearchEntry entry, int score})>[];
    for (final entry in available) {
      final title = _words(entry.title).toList();
      final alternatives = _words(entry.aliases).toList();
      final section = _words(entry.section).toList();
      final scores = [
        for (final word in words)
          _scoreWord(word, title, alternatives, section),
      ];
      if (scores.contains(0)) continue;
      var score = scores.fold(0, (total, score) => total + score);
      if (phrase == title.join(' ')) {
        score += 30;
      } else if (entry.aliases.split('|').contains(phrase)) {
        score += 15;
      }
      results.add((entry: entry, score: score));
    }
    results.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.entry.index.compareTo(b.entry.index);
    });
    return [for (final result in results) result.entry];
  }

  static int _scoreWord(
    String word,
    List<String> title,
    List<String> aliases,
    List<String> section,
  ) {
    if (title.contains(word)) return 10;
    if (aliases.contains(word)) return 8;
    if (section.contains(word)) return 5;
    if (title.any((term) => term.startsWith(word))) return 6;
    if ([...aliases, ...section].any((term) => term.startsWith(word))) return 4;
    if (word.length >= 4 &&
        [...title, ...aliases].any((term) => _oneEditAway(word, term))) {
      return 2;
    }
    return 0;
  }

  /// Accepts one missing, extra, mistyped, or swapped letter.
  static bool _oneEditAway(String word, String term) {
    if ((word.length - term.length).abs() > 1) return false;
    final shorter = word.length <= term.length ? word : term;
    final longer = word.length <= term.length ? term : word;
    var index = 0;
    while (index < shorter.length && shorter[index] == longer[index]) {
      index++;
    }
    if (index == shorter.length) return true;
    if (shorter.length != longer.length) {
      return shorter.substring(index) == longer.substring(index + 1);
    }
    return shorter.substring(index + 1) == longer.substring(index + 1) ||
        (index + 1 < shorter.length &&
            shorter[index] == longer[index + 1] &&
            shorter[index + 1] == longer[index] &&
            shorter.substring(index + 2) == longer.substring(index + 2));
  }
}
