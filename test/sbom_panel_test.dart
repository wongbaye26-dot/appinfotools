import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/sbom_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Component _component(
  String name, {
  String? version,
  ComponentIdentificationMethod? identification,
  ComponentConfidence confidence = ComponentConfidence.unknown,
  List<String> sources = const [],
  List<String> licenses = const [],
}) {
  return Component.create(
    name: name,
    ecosystem: ComponentEcosystem.generic,
    platform: ComponentPlatform.android,
    version: version,
    identification: identification,
    confidence: confidence,
    sourceArtifacts: sources,
    licenses: licenses,
  );
}

void main() {
  final t = AppLocale.en.buildSync();

  Future<void> pump(
    WidgetTester tester,
    List<Component> components, {
    VoidCallback? onCycloneDx,
    VoidCallback? onSpdx,
  }) async {
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1000,
              child: SingleChildScrollView(
                child: SbomPanel(
                  components: components,
                  onExportCycloneDx: onCycloneDx,
                  onExportSpdx: onSpdx,
                ),
              ),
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
    // 没有注入导出回调时不画导出按钮（面板不能假装能导出）。
    expect(find.text(t.sbom_ui.export_cyclonedx), findsNothing);
    // 没有识别数据时显示占位符，不臆造「规则匹配」。
    expect(find.text('— · ${t.sbom_ui.confidence_unknown}'), findsNWidgets(2));
  });

  testWidgets('识别方式与置信度来自模型字段', (tester) async {
    await pump(tester, [
      _component(
        'Glide',
        version: '4.16.0',
        identification: ComponentIdentificationMethod.ruleMatch,
        confidence: ComponentConfidence.low,
        sources: ['classes.dex'],
      ),
      _component(
        'Firebase',
        identification: ComponentIdentificationMethod.frameworkBundle,
        confidence: ComponentConfidence.high,
      ),
    ]);

    expect(
      find.text('${t.sbom_ui.method_rule_match} · ${t.sbom_ui.confidence_low}'),
      findsOneWidget,
    );
    expect(
      find.text('${t.sbom_ui.method_framework_bundle} · '
          '${t.sbom_ui.confidence_high}'),
      findsOneWidget,
    );
    // 来源路径放在 tooltip 里。
    expect(find.byTooltip('classes.dex'), findsOneWidget);
  });

  testWidgets('导出按钮只在注入回调时出现且可点击', (tester) async {
    var cyclonedx = 0;
    var spdx = 0;
    await pump(
      tester,
      [_component('Glide')],
      onCycloneDx: () => cyclonedx++,
      onSpdx: () => spdx++,
    );

    expect(find.text(t.sbom_ui.export_cyclonedx), findsOneWidget);
    await tester.tap(find.text(t.sbom_ui.export_cyclonedx));
    await tester.tap(find.text(t.sbom_ui.export_spdx));
    expect(cyclonedx, 1);
    expect(spdx, 1);
  });

  testWidgets('点击组件打开详情弹窗', (tester) async {
    await pump(tester, [
      _component('Glide',
          version: '4.16.0',
          identification: ComponentIdentificationMethod.ruleMatch,
          confidence: ComponentConfidence.low,
          sources: ['classes.dex']),
    ]);

    await tester.tap(find.text('Glide'));
    await tester.pumpAndSettle();

    expect(find.text(t.sbom_ui.details_title), findsNothing); // 标题用组件名
    expect(find.text(t.sbom_ui.details_sources), findsOneWidget);
    expect(find.text('classes.dex'), findsOneWidget);
    expect(find.text(t.sbom_ui.details_supplier), findsOneWidget);
    // 弹窗里的标识行
    expect(find.textContaining('generic: '), findsOneWidget);

    await tester.tap(find.text(t.sbom_ui.details_close));
    await tester.pumpAndSettle();
    expect(find.text(t.sbom_ui.details_sources), findsNothing);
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

  testWidgets('许可证列与详情弹窗展示清单声明', (tester) async {
    await pump(tester, [
      _component('sdk', version: '1.2.3', licenses: ['Apache-2.0', 'MIT']),
      _component('no-license'),
    ]);

    expect(find.text(t.sbom_ui.column_license), findsOneWidget);
    expect(find.text(t.sbom_ui.license_note), findsOneWidget);
    expect(find.text('Apache-2.0, MIT'), findsOneWidget);
    expect(find.text('—'), findsWidgets);

    await tester.tap(find.text('sdk'));
    await tester.pumpAndSettle();
    expect(find.text('Apache-2.0\nMIT'), findsOneWidget);
    await tester.tap(find.text(t.sbom_ui.details_close));
    await tester.pumpAndSettle();
  });
}
