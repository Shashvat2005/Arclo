/// The product's name and voice, in one place.
///
/// Every user-visible occurrence of the product name reads from here rather
/// than spelling it out, so the app cannot drift back into having three names
/// the way it did before — the launcher said "Car Tracker", the splash said
/// "Log It - The Route Logger", and the exported GPX said something else again.
abstract final class Arclo {
  /// The product name. Pronounced ARK-loh.
  static const String name = 'Arclo';

  /// The line that sits under the wordmark on the splash.
  static const String tagline = 'Every drive, drawn.';

  /// What the app calls itself in a file it hands to another program — a GPX
  /// `creator`, an export filename. Deliberately the bare name: these strings
  /// are read by other software and by people looking at a file listing.
  static const String fileCreator = name;
}
