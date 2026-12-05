import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:glasses_recorder/models/app_settings.dart';
import 'package:glasses_recorder/screens/home_screen.dart';
import 'package:glasses_recorder/services/recording_store.dart';
import 'package:glasses_recorder/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  AppLinks();
  runApp(const GlassesRecorderApp());
}

class GlassesRecorderApp extends StatefulWidget {
  const GlassesRecorderApp({super.key, this.store});

  final RecordingStore? store;

  @override
  State<GlassesRecorderApp> createState() => _GlassesRecorderAppState();
}

class _GlassesRecorderAppState extends State<GlassesRecorderApp> {
  late final RecordingStore _store;
  AppThemeMode _themeMode = AppThemeMode.system;

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? RecordingStore();
    unawaited(_loadThemeMode());
  }

  Future<void> _loadThemeMode() async {
    final settings = await _store.loadSettings();
    if (!mounted) return;
    if (settings.themeMode != _themeMode) {
      setState(() => _themeMode = settings.themeMode);
    }
  }

  void _handleThemeModeChanged(AppThemeMode mode) {
    if (_themeMode == mode) return;
    setState(() => _themeMode = mode);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RayNote',
      debugShowCheckedModeBanner: false,
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      themeMode: _themeMode.themeMode,
      home: HomeScreen(
        store: _store,
        onThemeModeChanged: _handleThemeModeChanged,
      ),
    );
  }
}
