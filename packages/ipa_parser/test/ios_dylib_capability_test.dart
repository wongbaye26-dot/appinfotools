import 'dart:convert';
import 'dart:typed_data';

import 'package:analysis_model/analysis_model.dart';
import 'package:ipa_parser/ipa_parser.dart';
import 'package:test/test.dart';

Uint8List _bytes(List<String> strings) =>
    Uint8List.fromList(utf8.encode('\x00${strings.join('\x00')}\x00'));

void main() {
  group('IosDylibScanner 能力画像', () {
    test('钱包 + 剪贴板 + 网络：出盗 U 能力发现，证据定位到该 dylib', () {
      final profile = IosDylibScanner.scan(
        path: 'Payload/Runner.app/injected.dylib',
        bytes: _bytes([
          'WalletConnect',
          'UIPasteboard',
          'generalPasteboard',
          'NSURLSession',
          'https://api.example.com/v2/report',
        ]),
      );
      expect(profile.capabilities, contains(IosDylibCapability.walletSdk));
      expect(profile.capabilities, contains(IosDylibCapability.pasteboard));
      expect(profile.capabilities, contains(IosDylibCapability.network));
      expect(profile.domains, contains('api.example.com'));

      final findings = IosDylibScanner.findings([profile]);
      expect(findings, hasLength(1));
      expect(findings.single.ruleId, 'IOS-DYLIB-CRYPTO-CAPABILITY');
      expect(findings.single.evidence, isNotEmpty);
      expect(
        findings.single.evidence.every(
          (e) => e.location == 'Payload/Runner.app/injected.dylib',
        ),
        isTrue,
      );
    });

    test('只有设备指纹与网络：不产出盗 U 发现（能力不等于行为）', () {
      final profile = IosDylibScanner.scan(
        path: 'Payload/Runner.app/tracker.dylib',
        bytes: _bytes([
          'identifierForVendor',
          'NSURLSession',
          'CCCrypt',
          '@_kSecClass',
        ]),
      );
      expect(profile.capabilities, contains(IosDylibCapability.keychain));
      expect(profile.capabilities, contains(IosDylibCapability.network));
      expect(
          profile.capabilities, contains(IosDylibCapability.cryptoPrimitives));
      expect(
          profile.capabilities, contains(IosDylibCapability.deviceFingerprint));
      expect(profile.hasWalletPrimitive, isFalse);
      expect(IosDylibScanner.findings([profile]), isEmpty);
    });

    test('写死的链上地址被检出并进入证据', () {
      final profile = IosDylibScanner.scan(
        path: 'Payload/Runner.app/a.dylib',
        bytes: _bytes([
          'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t',
          'NSURLSession',
        ]),
      );
      expect(profile.capabilities, contains(IosDylibCapability.onChainAddress));
      expect(profile.addresses, isNotEmpty);
      final findings = IosDylibScanner.findings([profile]);
      expect(findings.single.severity, SecuritySeverity.p2);
      expect(
        findings.single.evidence.any((e) => e.detail.contains('TRON')),
        isTrue,
      );
    });
  });
}
