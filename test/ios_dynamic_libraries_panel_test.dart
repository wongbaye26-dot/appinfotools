import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/ios_dynamic_libraries_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t = AppLocale.en.buildSync();

  Future<void> pump(WidgetTester tester, List<String> paths) async {
    await tester.pumpWidget(
      ProviderScope(
        child: TranslationProvider(
          child: MaterialApp(
            theme: ThemeData.light(),
            home: Scaffold(
              body: SizedBox(
                width: 1000,
                child: SingleChildScrollView(
                  child: IosDynamicLibrariesPanel(paths: paths),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('识别已知 SDK 并汇总三方/系统数量', (tester) async {
    await pump(tester, [
      '@rpath/FirebaseCore.framework/FirebaseCore',
      '@rpath/Alamofire.framework/Alamofire',
      '/usr/lib/libSystem.B.dylib',
      '/System/Library/Frameworks/UIKit.framework/UIKit',
    ]);

    expect(find.text('Firebase'), findsOneWidget);
    expect(find.text('Alamofire'), findsWidgets);
    // 三方 2 个、已识别 2 个、系统 2 个。
    expect(find.textContaining('2 third-party'), findsOneWidget);
    expect(find.textContaining('2 system'), findsOneWidget);
    expect(find.text('Google'), findsOneWidget);
  });

  testWidgets('未知三方库列路径并说明未收录', (tester) async {
    await pump(tester, ['@rpath/MysteryKit.framework/MysteryKit']);

    expect(find.text('MysteryKit'), findsOneWidget);
    expect(find.textContaining('MysteryKit.framework'), findsOneWidget);
    expect(find.text(t.ios_libs.unknown), findsOneWidget);
  });

  testWidgets('系统库默认折叠，展开后列出', (tester) async {
    await pump(tester, ['/usr/lib/libz.1.dylib']);

    expect(find.textContaining('libz.1.dylib'), findsNothing);
    await tester
        .tap(find.textContaining(t.ios_libs.system_section(count: '1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('libz.1.dylib'), findsOneWidget);
  });
}
