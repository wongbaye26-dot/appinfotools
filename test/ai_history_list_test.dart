import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/ai_run_store.dart';
import 'package:apk_info_tool/widgets/ai_history_dialog.dart';

AiRunSummary _summary({String mode = 'single'}) => AiRunSummary(
      id: 'ai_1',
      createdAt: DateTime.utc(2026, 12, 6, 10, 30),
      mode: mode,
      title: 'Demo App',
      status: 'suspected',
      provider: 'deepseek',
      model: 'deepseek-chat',
      severityCounts: const {'high': 1},
      evidenceCount: 3,
    );

void main() {
  testWidgets('列表显示标题、来源与证据数，按钮回调可触发', (tester) async {
    AiRunSummary? viewed;
    AiRunSummary? deleted;
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          locale: const Locale('zh', 'CN'),
          home: Scaffold(
            body: AiHistoryList(
              items: [_summary()],
              onView: (item) => viewed = item,
              onDelete: (item) => deleted = item,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Demo App'), findsOneWidget);
    expect(find.textContaining('deepseek/deepseek-chat'), findsOneWidget);
    expect(find.textContaining(t.ai_history.evidence_count(count: 3)),
        findsOneWidget);

    await tester.tap(find.byTooltip(t.ai_history.view));
    await tester.pump();
    expect(viewed?.id, 'ai_1');

    await tester.tap(find.byTooltip(t.ai_history.delete));
    await tester.pump();
    expect(deleted?.id, 'ai_1');
  });
}
