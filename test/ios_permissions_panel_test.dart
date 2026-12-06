import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/ios_permissions_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t = AppLocale.en.buildSync();

  Future<void> pump(
    WidgetTester tester,
    Map<String, String> descriptions,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: TranslationProvider(
          child: MaterialApp(
            theme: ThemeData.light(),
            home: Scaffold(
              body: SizedBox(
                width: 1000,
                child: IosPermissionsPanel(descriptions: descriptions),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('三列显示用途键、说明与风险', (tester) async {
    await pump(tester, {
      'NSCameraUsageDescription': 'Take photos for the profile avatar.',
      'NSUserTrackingUsageDescription': 'Show relevant ads.',
      'NSSiriUsageDescription': 'Start dictation.',
    });

    expect(find.text(t.ios_perm.column_permission), findsOneWidget);
    expect(find.text(t.ios_perm.column_description), findsOneWidget);
    expect(find.text(t.ios_perm.column_risk), findsOneWidget);
    expect(find.text('NSCameraUsageDescription'), findsOneWidget);
    expect(find.text('Take photos for the profile avatar.'), findsOneWidget);
    // 相机 = 敏感；广告追踪 = 高风险；Siri = 普通。
    expect(find.text(t.ios_perm.risk_sensitive), findsWidgets);
    expect(find.text(t.ios_perm.risk_high), findsWidgets);
    expect(find.text(t.ios_perm.risk_normal), findsWidgets);
    expect(find.text(t.ios_perm.cat_camera), findsOneWidget);
    expect(find.text(t.ios_perm.cat_tracking), findsOneWidget);
  });

  testWidgets('筛选高风险只剩追踪键', (tester) async {
    await pump(tester, {
      'NSCameraUsageDescription': 'Take photos.',
      'NSUserTrackingUsageDescription': 'Show relevant ads.',
    });

    await tester.tap(find.text('${t.ios_perm.risk_high} 1'));
    await tester.pumpAndSettle();

    expect(find.text('NSUserTrackingUsageDescription'), findsOneWidget);
    expect(find.text('NSCameraUsageDescription'), findsNothing);
  });

  testWidgets('缺少说明时给出明确文案', (tester) async {
    await pump(tester, {'NSMotionUsageDescription': ''});
    expect(find.text(t.ios_perm.no_description), findsOneWidget);
  });

  testWidgets('空映射显示空态而不是空卡', (tester) async {
    await pump(tester, const {});
    expect(find.text(t.ios_perm.empty), findsOneWidget);
  });
}
