import 'dart:async';

import 'package:flutter_compass/flutter_compass.dart';

class CompassService {
  CompassService._();

  static final CompassService instance = CompassService._();

  Stream<double> get headingStream {
    return FlutterCompass.events
            ?.where((event) => event.heading != null)
            .map((event) => event.heading!)
            .distinct() ??
        const Stream.empty();
  }
}