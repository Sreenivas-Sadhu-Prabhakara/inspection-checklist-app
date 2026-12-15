import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/photo_capture.dart';
import 'data/register_repository.dart';
import 'data/register_store.dart';
import 'ui/app_scope.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // If the device will not give the app its own storage, the app still opens
  // and still counts - it just cannot keep anything, and the home screen says
  // so rather than refusing to start.
  RegisterRepository repository;
  try {
    repository = RegisterRepository(await SharedPreferences.getInstance());
  } on Exception {
    repository = RegisterRepository.unavailable();
  }

  runApp(InspectionChecklistApp(store: RegisterStore(repository)));
}

class InspectionChecklistApp extends StatefulWidget {
  const InspectionChecklistApp({required this.store, this.capture, super.key});

  final RegisterStore store;

  /// The camera. Tests pass a fake one.
  final PhotoCapture? capture;

  @override
  State<InspectionChecklistApp> createState() => _InspectionChecklistAppState();
}

class _InspectionChecklistAppState extends State<InspectionChecklistApp> {
  late final PhotoCapture _capture = widget.capture ?? PhotoCapture();

  @override
  void dispose() {
    widget.store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RegisterScope(
      notifier: widget.store,
      child: CaptureScope(
        capture: _capture,
        child: MaterialApp(
          title: 'Inspection checklist',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          home: const HomeScreen(),
        ),
      ),
    );
  }
}
