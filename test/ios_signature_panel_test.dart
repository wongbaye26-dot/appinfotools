import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/theme/v4_theme.dart';
import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/utils/ios_codesign_analyzer.dart';
import 'package:apk_info_tool/widgets/ios_signature_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ipa_parser/ipa_parser.dart';

IosBundle _bundle() => const IosBundle(
    kind: IosBundleKind.mainApp, path: 'Payload/Demo.app', name: 'Demo.app');

IosProvisioningProfile _profile() => IosProvisioningProfile(
      name: const FieldValue<String>.extracted('Demo Profile',
          source: FieldSource.signatureMaterials),
      teamIdentifiers: const FieldValue<List<String>>.extracted(
        ['ABCDE12345'],
        source: FieldSource.signatureMaterials,
      ),
      applicationIdentifier: const FieldValue<String>.extracted(
        'ABCDE12345.com.example.demo',
        source: FieldSource.signatureMaterials,
      ),
      expirationDate: FieldValue<DateTime>.extracted(
        DateTime.utc(2020, 1, 1),
        source: FieldSource.signatureMaterials,
      ),
      provisionedDeviceCount: const FieldValue<int>.extracted(
        3,
        source: FieldSource.signatureMaterials,
      ),
      getTaskAllow: const FieldValue<bool>.extracted(
        true,
        source: FieldSource.signatureMaterials,
      ),
      entitlements: const [
        IosEntitlement(key: 'get-task-allow', value: PlistBoolean(true)),
        IosEntitlement(
            key: 'aps-environment', value: PlistString('development')),
      ],
    );

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    ProviderScope(
      child: TranslationProvider(
        child: MaterialApp(
          theme:
              buildV4Theme(seed: V4Colors.violet, brightness: Brightness.light),
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  final t = AppLocale.en.buildSync();

  testWidgets('描述文件字段、过期标记与授权项', (tester) async {
    final materials = IosSignatureMaterials(
      bundle: _bundle(),
      hasCodeSignatureDirectory: true,
      codeSignatureEntries: const ['CodeResources'],
      hasEmbeddedProvision: true,
      profile: FieldValue<IosProvisioningProfile>.extracted(
        _profile(),
        source: FieldSource.signatureMaterials,
      ),
      verificationStatus: SignatureStatus.toolUnavailable,
    );

    await _pump(
      tester,
      IosSignaturePanel(materials: materials, codeSign: null),
    );

    expect(find.text(t.ios_signature.profile_title), findsWidgets);
    expect(find.text('Demo Profile'), findsOneWidget);
    expect(find.text('ABCDE12345'), findsOneWidget);
    expect(find.text('ABCDE12345.com.example.demo'), findsOneWidget);
    expect(find.textContaining(t.ios_signature.expired), findsWidgets);
    expect(find.textContaining(t.ios_signature.distribution_development),
        findsWidgets);
    expect(find.text('get-task-allow'), findsWidgets);
    expect(find.text('aps-environment'), findsWidgets);
  });

  testWidgets('没有签名材料时给出明确说明', (tester) async {
    await _pump(
        tester, const IosSignaturePanel(materials: null, codeSign: null));
    expect(find.text(t.ios_signature.no_materials), findsOneWidget);
  });

  testWidgets('验证失败时展示含义提示与工具原始输出', (tester) async {
    final materials = IosSignatureMaterials(
      bundle: _bundle(),
      hasCodeSignatureDirectory: true,
      codeSignatureEntries: const ['CodeResources'],
    );
    const raw = 'Payload/Demo.app: invalid signature (code or signature have '
        'been modified)';
    const codeSign = IosCodeSignResult(
      status: SignatureStatus.verificationFailed,
      toolExecuted: true,
      exitCode: 1,
      stderr: raw,
      mainBinaryDecrypted: false,
    );

    await _pump(
      tester,
      IosSignaturePanel(materials: materials, codeSign: codeSign),
    );

    expect(find.text(t.signature.status_failed), findsWidgets);
    expect(find.text(t.signature.failed_code_modified_hint), findsOneWidget);
    expect(find.text(t.signature.diagnostics), findsOneWidget);
    expect(find.textContaining('invalid signature'), findsOneWidget);
  });

  testWidgets('主二进制已解密时失败提示指向砸壳', (tester) async {
    final materials = IosSignatureMaterials(
      bundle: _bundle(),
      hasCodeSignatureDirectory: true,
    );
    const codeSign = IosCodeSignResult(
      status: SignatureStatus.verificationFailed,
      toolExecuted: true,
      exitCode: 1,
      stderr: 'Payload/Demo.app: invalid signature',
      mainBinaryDecrypted: true,
    );

    await _pump(
      tester,
      IosSignaturePanel(materials: materials, codeSign: codeSign),
    );

    expect(find.text(t.signature.failed_decrypted_hint), findsOneWidget);
  });

  testWidgets('验证通过时不展示原始输出（含解包临时路径）', (tester) async {
    final materials = IosSignatureMaterials(
      bundle: _bundle(),
      hasCodeSignatureDirectory: true,
    );
    const codeSign = IosCodeSignResult(
      status: SignatureStatus.verified,
      toolExecuted: true,
      exitCode: 0,
      stderr: '/var/folders/xx/appinfo_ipa_123/Demo.app: valid on disk',
    );

    await _pump(
      tester,
      IosSignaturePanel(materials: materials, codeSign: codeSign),
    );

    expect(find.text(t.signature.status_verified), findsWidgets);
    expect(find.textContaining('valid on disk'), findsNothing);
    expect(find.text(t.signature.diagnostics), findsNothing);
  });
}
