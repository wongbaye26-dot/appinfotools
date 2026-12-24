// 安全结论的呈现层文案（档位 / 置信度 / 敏感信息类型）。
//
// 这些映射此前在发现卡片、发现列表、HTML 报告、Markdown 报告和敏感信息
// 面板里各写了一遍，且已经漂移：卡片与 HTML 是 `P1` / 本地化置信度，
// Markdown 是 `p1` / `suspected`。本文件钉住唯一实现：
// 1. 档位映射与卡片一致（P0…P3 / INFO / ?），JSON 字符串口径同结果；
// 2. 置信度与密钥类型走 i18n；
// 3. 认不出的值原样返回，不吞掉未知档位 / 未知置信度。

import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/utils/security_label_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// 语言包是 deferred（懒加载）的：必须 await `setLocaleRaw` 再取 `t`。
Future<Translations> _useLocale(String raw) async {
  await LocaleSettings.setLocaleRaw(raw);
  return t;
}

void main() {
  test('严重度徽标：P0…P3 / INFO / ?，与卡片和 HTML 同口径', () {
    expect(SecurityLabelText.severity(SecuritySeverity.p0), 'P0');
    expect(SecurityLabelText.severity(SecuritySeverity.p1), 'P1');
    expect(SecurityLabelText.severity(SecuritySeverity.p2), 'P2');
    expect(SecurityLabelText.severity(SecuritySeverity.p3), 'P3');
    expect(SecurityLabelText.severity(SecuritySeverity.info), 'INFO');
    expect(SecurityLabelText.severity(SecuritySeverity.unknown), '?');
  });

  test('严重度字符串口径与枚举口径一致；认不出的原样大写', () {
    for (final severity in SecuritySeverity.values) {
      expect(
        SecurityLabelText.severityByName(severity.name),
        SecurityLabelText.severity(severity),
        reason: '${severity.name} 在枚举与字符串两条路径上不一致',
      );
    }
    expect(SecurityLabelText.severityByName('critical'), 'CRITICAL');
  });

  test('置信度：中英文都走 i18n，字符串口径与枚举口径一致', () async {
    final zh = await _useLocale('zh-CN');
    for (final confidence in SecurityConfidence.values) {
      final label = SecurityLabelText.confidence(confidence, zh);
      expect(label.trim(), isNotEmpty);
      expect(label, isNot(confidence.name),
          reason: '${confidence.name} 回退成了枚举名');
      expect(SecurityLabelText.confidenceByName(confidence.name, zh), label);
    }
    expect(
      SecurityLabelText.confidence(SecurityConfidence.suspected, zh),
      zh.security.confidence_suspected,
    );

    final en = await _useLocale('en');
    expect(
      SecurityLabelText.confidence(
        SecurityConfidence.independentCapability,
        en,
      ),
      'Capability only',
    );
    expect(
      SecurityLabelText.confidenceByName('futureConfidence', en),
      'futureConfidence',
    );
    await _useLocale('en');
  });

  test('敏感信息类型：每个枚举值都有文案，不退回枚举名', () async {
    final zh = await _useLocale('zh-CN');
    for (final kind in SecretKind.values) {
      final label = SecurityLabelText.secretKind(kind, zh);
      expect(label.trim(), isNotEmpty);
      expect(label, isNot(kind.name), reason: '${kind.name} 回退成了枚举名');
    }
    expect(
      SecurityLabelText.secretKind(SecretKind.privateKey, zh),
      zh.secrets.kind_private_key,
    );
    expect(
      SecurityLabelText.secretKind(SecretKind.genericCredential, zh),
      '凭据赋值',
    );

    final en = await _useLocale('en');
    expect(
      SecurityLabelText.secretKind(SecretKind.privateKey, en),
      'Private key',
    );
    await _useLocale('en');
  });
}
