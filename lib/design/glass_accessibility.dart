import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Makes the iOS Reduce Transparency setting available to Flutter materials.
class GlassAccessibility extends StatefulWidget {
  const GlassAccessibility({super.key, required this.child});

  final Widget child;

  static bool reduceTransparencyOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<_Transparency>()
            ?.reduce ??
        false;
  }

  @override
  State<GlassAccessibility> createState() => _GlassAccessibilityState();
}

class _GlassAccessibilityState extends State<GlassAccessibility> {
  static const _channel = EventChannel('arclo/reduce_transparency');

  late final Stream<bool>? _changes =
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
      ? _channel.receiveBroadcastStream().cast<bool>()
      : null;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: _changes,
      builder: (context, snapshot) =>
          _Transparency(reduce: snapshot.data ?? false, child: widget.child),
    );
  }
}

class _Transparency extends InheritedWidget {
  const _Transparency({required this.reduce, required super.child});

  final bool reduce;

  @override
  bool updateShouldNotify(_Transparency oldWidget) =>
      reduce != oldWidget.reduce;
}
