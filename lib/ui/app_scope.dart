import 'package:flutter/widgets.dart';

import '../data/photo_capture.dart';
import '../data/register_store.dart';

/// Hands the register down the widget tree and rebuilds the screens above it
/// when it changes.
///
/// One small [InheritedNotifier] instead of a state-management package: the app
/// has exactly one piece of shared state.
class RegisterScope extends InheritedNotifier<RegisterStore> {
  const RegisterScope({
    required RegisterStore super.notifier,
    required super.child,
    super.key,
  });

  static RegisterStore of(BuildContext context) {
    final store = context
        .dependOnInheritedWidgetOfExactType<RegisterScope>()
        ?.notifier;
    assert(store != null, 'No RegisterScope above this widget');
    return store!;
  }

  /// For callbacks that only need to act, not rebuild.
  static RegisterStore read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<RegisterScope>();
    assert(scope?.notifier != null, 'No RegisterScope above this widget');
    return scope!.notifier!;
  }
}

/// The camera, so a test can hand the screens a fake one without the widget
/// tree knowing.
class CaptureScope extends InheritedWidget {
  const CaptureScope({required this.capture, required super.child, super.key});

  final PhotoCapture capture;

  static PhotoCapture of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<CaptureScope>();
    assert(scope != null, 'No CaptureScope above this widget');
    return scope!.capture;
  }

  @override
  bool updateShouldNotify(CaptureScope oldWidget) =>
      oldWidget.capture != capture;
}
