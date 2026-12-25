// Responsive-layout harness: renders every routed screen at several device
// sizes and reports layout overflows (RenderFlex / RenderBox) with the widget
// location that caused them. Diagnostic tool for the responsiveness pass.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zakerny/src/core/notifications/notification_service.dart';
import 'package:zakerny/src/core/routing/app_router.dart';
import 'package:zakerny/src/core/storage/app_local_store.dart';
import 'package:zakerny/src/core/theme/app_theme.dart';

const _routes = <String>[
  '/',
  '/prayers',
  '/qibla',
  '/adhkar',
  '/calendar',
  '/occasions',
  '/prayer-clock',
  '/khatmah',
  '/card-designer',
  '/ibadah-tracker',
  '/dua-tawashih',
  '/qadaa-tracker',
  '/lectures',
  '/lock-screen',
  '/quran',
  '/quran/bookmarks',
  '/quran/surah/1',
  '/hadith',
  '/recitations',
  '/settings',
  '/company',
];

class _Size {
  const _Size(this.name, this.logical, this.dpr);
  final String name;
  final Size logical;
  final double dpr;
}

const _sizes = <_Size>[
  // Redmi 9 (M2004J19C): 720x1600 physical, dpr 2 -> 360x800 logical.
  _Size('redmi-360x800', Size(360, 800), 2.0),
  // Stress: narrow small phone.
  _Size('small-320x568', Size(320, 568), 2.0),
  // Large phone.
  _Size('large-412x915', Size(412, 915), 2.0),
];

Future<void> _loadFont(String family, List<String> assets) async {
  final loader = FontLoader(family);
  for (final asset in assets) {
    loader.addFont(rootBundle.load(asset));
  }
  await loader.load();
}

final _collected = <String>[];
FlutterExceptionHandler? _previousOnError;

void _installErrorCollector() {
  _previousOnError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    final summary = details.exceptionAsString().split('\n').first;
    final lines = <String>[];
    if (details.informationCollector != null) {
      for (final node in details.informationCollector!()) {
        lines.add(node.toString());
      }
    }
    final blob = '${details.toString()}\n${lines.join('\n')}';
    final locations = RegExp(r'file:///\S+?/(lib/\S+?\.dart:\d+:\d+)')
        .allMatches(blob)
        .map((m) => m.group(1)!)
        .toSet();
    _collected.add('$summary :: ${locations.join(', ')}');
  };
}

void _uninstallErrorCollector() {
  FlutterError.onError = _previousOnError;
}

Future<GoRouter> _boot(WidgetTester tester, _Size size,
    {double textScale = 1.0}) async {
  SharedPreferences.setMockInitialValues({});
  final store = SharedPrefsAppLocalStore();
  await store.init();
  final notifications = NotificationService();
  final router = buildRouter(
    store: store,
    notifications: notifications,
    onThemeModeChanged: (_) {},
  );
  tester.view.physicalSize = size.logical * size.dpr;
  tester.view.devicePixelRatio = size.dpr;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;

  await tester.pumpWidget(
    MaterialApp.router(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.light(),
      routerConfig: router,
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  return router;
}

Future<Set<String>> _auditRoute(
  WidgetTester tester,
  GoRouter router,
  String route, {
  bool clearFirst = true,
}) async {
  if (clearFirst) _collected.clear();
  router.go(route);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  // Let the one-second tickers fire at least once: a countdown that only
  // overflows once its digits are painted would otherwise be missed.
  await tester.pump(const Duration(milliseconds: 1100));

  for (var i = 0; i < 14; i++) {
    final scrollables = find.byType(Scrollable);
    if (scrollables.evaluate().isEmpty) break;
    final scrollable = scrollables.first;
    final state = tester.state<ScrollableState>(scrollable);
    final pos = state.position;
    if (!pos.hasContentDimensions || pos.maxScrollExtent <= 0) break;
    final before = pos.pixels;
    await tester.drag(scrollable, const Offset(0, -400), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 120));
    if (pos.pixels == before) break;
  }
  return _collected.toSet();
}

Future<void> _runMatrix(WidgetTester tester, _Size size,
    {double textScale = 1.0}) async {
  _installErrorCollector();
  try {
    await _runMatrixInner(tester, size, textScale: textScale);
  } finally {
    _uninstallErrorCollector();
  }
}

Future<void> _runMatrixInner(WidgetTester tester, _Size size,
    {double textScale = 1.0}) async {
  final router = await _boot(tester, size, textScale: textScale);
  final report = <String, Set<String>>{};
  for (final route in _routes) {
    // The first route is already on screen from _boot: do not clear, so an
    // overflow thrown by the very first frame is attributed instead of lost.
    final problems = await _auditRoute(
      tester,
      router,
      route,
      clearFirst: route != _routes.first,
    );
    if (problems.isNotEmpty) report[route] = problems;
  }
  // ignore: avoid_print
  print('##### ${size.name} textScale=$textScale #####');
  if (report.isEmpty) {
    // ignore: avoid_print
    print('  clean');
  }
  report.forEach((route, problems) {
    // ignore: avoid_print
    print('  $route');
    for (final problem in problems) {
      // ignore: avoid_print
      print('    - $problem');
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('ar', null);
    // Load the real fonts: without them flutter_test measures every glyph as a
    // full em square, which invents overflows that do not exist on a device.
    await _loadFont('Cairo', const ['assets/fonts/Cairo.ttf']);
    await _loadFont('Amiri', const ['assets/fonts/Amiri-Regular.ttf']);
    await _loadFont('AmiriQuran', const ['assets/fonts/AmiriQuran-Regular.ttf']);
    // The app asks for 'monospace'/'Courier', which are not registered families
    // (they fall back to the platform font on a device and to the 1em test font
    // here). Register a real font under those names so widths are realistic.
    await _loadFont('monospace', const ['assets/fonts/Cairo.ttf']);
    await _loadFont('Courier', const ['assets/fonts/Cairo.ttf']);
  });

  for (final size in _sizes) {
    testWidgets('layout at ${size.name}', (tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      await _runMatrix(tester, size);
    });
  }

  testWidgets('layout at redmi-360x800 with 1.3x text', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await _runMatrix(tester, _sizes.first, textScale: 1.3);
  });
}
