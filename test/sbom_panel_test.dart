import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/sbom_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Component _component(String name, {String? version}) {
  return Component.create(
    name: name,
    ecosystem: ComponentEcosystem.generic,
    platform: ComponentPlatform.android,
    version: version,
  );
}

void main() {
  final t = AppLocale.en.buildSync();

  Future<void> pump(WidgetTester tester, List<Component> components) async {
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1000,
              child: SingleChildScrollView(
                  child: SbomPanel(components: components)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('摘要与行数据', (tester) async {
    await pump(tester, [
      _component('Glide', version: '4.16.0'),
      _component('OkHttp', version: '4.12.0'),
    ]);

    expect(find.text(t.sbom_ui.summary(count: '2')), findsOneWidget);
    expect(find.text('Glide'), findsOneWidget);
    expect(find.text('4.16.0'), findsOneWidget);
    expect(find.textContaining('pkg:generic/Glide@4.16.0'), findsOneWidget);
    expect(find.text('OkHttp'), findsOneWidget);
  });

  testWidgets('过滤与空态', (tester) async {
    await pump(tester, [
      _component('Glide'),
      _component('OkHttp'),
    ]);

    await tester.enterText(find.byType(TextField), 'okh');
    await tester.pumpAndSettle();
    expect(find.text('OkHttp'), findsOneWidget);
    expect(find.text('Glide'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text(t.sbom_ui.no_match), findsOneWidget);
  });
}
