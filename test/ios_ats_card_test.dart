import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/theme/v4_theme.dart';
import 'package:apk_info_tool/widgets/ios_ats_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:analysis_model/analysis_model.dart';
import 'package:ipa_parser/ipa_parser.dart';

IpaInfoPlist _plist({
  bool? arbitrary,
  List<IosAtsException> exceptions = const [],
}) =>
    IpaInfoPlist(
      bundle: const IosBundle(
        kind: IosBundleKind.mainApp,
        path: 'Payload/Demo.app',
        name: 'Demo.app',
      ),
      allowsArbitraryLoads: arbitrary == null
          ? const FieldValue<bool>.absent()
          : FieldValue<bool>.extracted(
              arbitrary,
              source: FieldSource.infoPlist,
            ),
      atsExceptions: exceptions.isEmpty
          ? const FieldValue<List<IosAtsException>>.absent()
          : FieldValue<List<IosAtsException>>.extracted(
              exceptions,
              source: FieldSource.infoPlist,
            ),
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

  testWidgets('放开明文传输时给出危险标记与例外明细', (tester) async {
    await _pump(
      tester,
      IosAtsCard(
        infoPlist: _plist(
          arbitrary: true,
          exceptions: const [
            IosAtsException(
              domain: 'insecure.example.com',
              allowsInsecureHttpLoads: true,
              minimumTlsVersion: 'TLSv1.0',
              requiresForwardSecrecy: false,
              includesSubdomains: true,
            ),
            IosAtsException(domain: 'strict.example.com'),
          ],
        ),
      ),
    );

    expect(find.text(t.ios_ats.arbitrary_on), findsOneWidget);
    expect(find.text('insecure.example.com'), findsOneWidget);
    expect(find.text('strict.example.com'), findsOneWidget);
    expect(find.text('· ${t.ios_ats.insecure_http}'), findsOneWidget);
    expect(find.textContaining('TLSv1.0'), findsOneWidget);
    expect(find.text('· ${t.ios_ats.no_forward_secrecy}'), findsOneWidget);
    expect(find.text(t.ios_ats.subdomains), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
  });

  testWidgets('未声明时不臆测，标注「未声明」', (tester) async {
    await _pump(tester, IosAtsCard(infoPlist: _plist()));
    expect(find.text(t.ios_ats.arbitrary_unknown), findsOneWidget);
    expect(find.text(t.ios_ats.no_exceptions), findsOneWidget);
  });
}
