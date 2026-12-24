import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/widgets/network_clues_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child) =>
    TranslationProvider(child: MaterialApp(home: Scaffold(body: child)));

void main() {
  testWidgets('展示线索计数与静态提取边界', (tester) async {
    await tester.pumpWidget(_wrap(const NetworkCluesCard(
      network: NetworkFacts(
        domains: ['api.example.com'],
        ips: ['10.0.0.7'],
        clues: [
          NetworkClue(
            id: 'nc_1',
            type: NetworkClueType.url,
            value: 'https://api.example.com/v1',
            sourcePath: 'classes.dex',
          ),
          NetworkClue(
            id: 'nc_2',
            type: NetworkClueType.ipv4,
            value: '10.0.0.7',
            sourcePath: 'classes.dex',
          ),
          NetworkClue(
            id: 'nc_3',
            type: NetworkClueType.websocket,
            value: 'wss://socket.example.org/ws',
            sourcePath: 'libfoo.so',
          ),
        ],
      ),
    )));
    expect(find.text(t.security.network_clues_title(count: 3)), findsOneWidget);
    expect(find.text('URL 1'), findsOneWidget);
    expect(find.text('IPv4 1'), findsOneWidget);
    expect(find.text('WebSocket 1'), findsOneWidget);
    expect(find.text(t.security.network_clues_limitation), findsOneWidget);
  });

  testWidgets('全部线索弹层显示完整值与来源', (tester) async {
    await tester.pumpWidget(_wrap(const NetworkCluesCard(
      network: NetworkFacts(
        clues: [
          NetworkClue(
            id: 'nc_1',
            type: NetworkClueType.domain,
            value: 'api.example.com',
            sourcePath: 'classes.dex',
          ),
        ],
      ),
    )));
    await tester.tap(find.text(t.security.network_clues_view_all));
    await tester.pumpAndSettle();
    expect(find.text('api.example.com'), findsOneWidget);
    expect(find.text('classes.dex'), findsOneWidget);
    expect(find.text('Domain'), findsOneWidget);
  });

  testWidgets('没有线索时不渲染空卡', (tester) async {
    await tester
        .pumpWidget(_wrap(const NetworkCluesCard(network: NetworkFacts())));
    expect(find.byType(Card), findsNothing);
  });

  testWidgets('去混淆候选单独展示，标注解码方式与来源', (tester) async {
    await tester.pumpWidget(_wrap(const NetworkCluesCard(
      network: NetworkFacts(
        derivedClues: [
          DerivedNetworkClue(
            id: 'dc_1',
            type: NetworkClueType.url,
            value: 'https://hidden.example.com/api',
            encoding: NetworkDecodeEncoding.base64,
            sourceSnippet: 'aHR0cHM6Ly9oaWRkZW4',
            sourcePath: 'classes.dex',
          ),
        ],
      ),
    )));
    // 只有候选时卡片标题直接显示候选数量，不显示「Network clues (0)」。
    expect(
      find.text(t.security.network_derived_title(count: 1)),
      findsOneWidget,
    );
    expect(find.text(t.security.network_clues_limitation), findsOneWidget);

    await tester.tap(find.text(t.security.network_clues_view_all));
    await tester.pumpAndSettle();
    expect(find.text('https://hidden.example.com/api'), findsOneWidget);
    expect(find.text('Base64'), findsOneWidget);
    expect(find.text('classes.dex'), findsOneWidget);
    expect(find.text('aHR0cHM6Ly9oaWRkZW4'), findsOneWidget);
    expect(find.text(t.security.network_derived_note), findsOneWidget);
  });

  testWidgets('中文界面下类型与解码方式也走本地化文案', (tester) async {
    // 语言包是 deferred：widget 测试的 fake async 里直接 await 会死锁，
    // 必须放进 runAsync 用真实事件循环加载。
    await tester.runAsync(() => LocaleSettings.setLocaleRaw('zh-CN'));
    await tester.pumpWidget(_wrap(const NetworkCluesCard(
      network: NetworkFacts(
        clues: [
          NetworkClue(
            id: 'nc_1',
            type: NetworkClueType.domain,
            value: 'api.example.com',
            sourcePath: 'classes.dex',
          ),
          NetworkClue(
            id: 'nc_2',
            type: NetworkClueType.websocket,
            value: 'wss://socket.example.org/ws',
            sourcePath: 'libfoo.so',
          ),
        ],
        derivedClues: [
          DerivedNetworkClue(
            id: 'dc_1',
            type: NetworkClueType.url,
            value: 'https://hidden.example.com/api',
            encoding: NetworkDecodeEncoding.base64Url,
            sourceSnippet: 'aHR0cHM6Ly9oaWRkZW4',
          ),
        ],
      ),
    )));
    expect(find.text('域名 1'), findsOneWidget);
    expect(find.text('WebSocket 1'), findsOneWidget);

    await tester.tap(find.text(t.security.network_clues_view_all));
    await tester.pumpAndSettle();
    expect(find.text('域名'), findsOneWidget);
    expect(find.text('WebSocket'), findsOneWidget);
    expect(find.text('URL'), findsOneWidget);
    expect(find.text('Base64URL'), findsOneWidget);
    await tester.runAsync(() => LocaleSettings.setLocaleRaw('en'));
  });
}
