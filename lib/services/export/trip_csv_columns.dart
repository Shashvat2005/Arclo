/// Columns in the CSV written by Settings' bulk trip export.
enum TripCsvColumn {
  id('Trip ID'),
  name('Trip Name'),
  start('Start Time'),
  end('End Time'),
  distance('Distance (km)'),
  duration('Duration (min)'),
  moving('Moving Duration (min)'),
  stopped('Stop Duration (min)'),
  averageSpeed('Avg Speed (km/h)'),
  maxSpeed('Max Speed (km/h)'),
  maxElevation('Max Elevation (m)'),
  minElevation('Min Elevation (m)'),
  pointCount('Points Count');

  const TripCsvColumn(this.header);

  final String header;
}
