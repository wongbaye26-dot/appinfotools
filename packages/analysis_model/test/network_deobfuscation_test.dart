// URL / 域名去混淆候选测试。
//
// 重点：**能解出真 URL**，也**不把普通文本/二进制当候选**；
// 每条候选必须带解码方式与来源片段（推导 ≠ 事实）。

import 'dart:convert';
import 'dart:typed_data';

import 'package:analysis_model/analysis_model.dart';
import 'package:test/test.dart';

String _b64(String text) => base64.encode(utf8.encode(text));

String _hex(String text) {
  final buffer = StringBuffer();
  for (final byte in utf8.encode(text)) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

void main() {
  group('NetworkDeobfuscator — 能解出的编码', () {
    test('base64 编码的 URL 产出候选，带编码方式与来源', () {
      final source = _b64('https://api.example.com/v1');
      final deobfuscator = NetworkDeobfuscator();
      deobfuscator.collect(source, sourcePath: 'classes.dex');

      expect(deobfuscator.clues, hasLength(1));
      final clue = deobfuscator.clues.single;
      expect(clue.type, NetworkClueType.url);
      expect(clue.value, 'https://api.example.com/v1');
      expect(clue.encoding, NetworkDecodeEncoding.base64);
      expect(clue.sourcePath, 'classes.dex');
      expect(clue.sourceSnippet, source);
      expect(clue.id, startsWith('dc_'));
      expect(deobfuscator.truncated, isFalse);
    });

    test('base64url（含 -/_、可省 padding）也能解', () {
      // `???` 的 base64 尾部含 `/`，urlsafe 后变成 `_`。
      final source = base64Url
          .encode(utf8.encode('https://api.example.com/???'))
          .replaceAll('=', '');
      expect(source.contains('_') || source.contains('-'), isTrue,
          reason: '样例必须走 base64url 分支：$source');
      final deobfuscator = NetworkDeobfuscator();
      deobfuscator.collect(source, sourcePath: 'classes.dex');

      expect(
          deobfuscator.clues.single.encoding, NetworkDecodeEncoding.base64Url);
      expect(deobfuscator.clues.single.value, 'https://api.example.com/???');
    });

    test('hex 编码的 URL 也能解', () {
      final deobfuscator = NetworkDeobfuscator();
      deobfuscator.collect(_hex('https://hex.example.org/x'),
          sourcePath: 'classes2.dex');

      final clue = deobfuscator.clues.single;
      expect(clue.encoding, NetworkDecodeEncoding.hex);
      expect(clue.type, NetworkClueType.url);
      expect(clue.value, 'https://hex.example.org/x');
    });

    test('整串反转的 URL 与裸域名也能解', () {
      final deobfuscator = NetworkDeobfuscator();
      deobfuscator.collect('a/moc.elpmaxe.ver//:sptth',
          sourcePath: 'classes.dex');
      deobfuscator.collect('moc.elpmaxe.ipa', sourcePath: 'classes.dex');

      expect(deobfuscator.clues, hasLength(2));
      expect(deobfuscator.clues[0].encoding, NetworkDecodeEncoding.reversed);
      expect(deobfuscator.clues[0].value, 'https://rev.example.com/a');
      expect(deobfuscator.clues[1].encoding, NetworkDecodeEncoding.reversed);
      expect(deobfuscator.clues[1].value, 'api.example.com');
      expect(deobfuscator.clues[1].type, NetworkClueType.domain);
    });

    test('解码出完整 URL 时不再重复收它拆出的域名', () {
      final deobfuscator = NetworkDeobfuscator();
      deobfuscator.collect(_b64('https://api.example.com/v1/upload'),
          sourcePath: 'classes.dex');
      expect(
          deobfuscator.clues.map((c) => c.type).toSet(), {NetworkClueType.url});
    });
  });

  group('NetworkDeobfuscator — 不把噪声当候选', () {
    test('明文 URL 不走解码（已由 NetworkEndpoints 收录）', () {
      final deobfuscator = NetworkDeobfuscator();
      deobfuscator.collect('https://plain.example.com/x',
          sourcePath: 'classes.dex');
      expect(deobfuscator.clues, isEmpty);
    });

    test('base64 解出来不是 URL / 主机名就不收', () {
      final deobfuscator = NetworkDeobfuscator();
      deobfuscator.collect(_b64('this is just some text'),
          sourcePath: 'classes.dex');
      deobfuscator.collect(_b64('{"config":true,"items":[1,2,3]}'),
          sourcePath: 'classes.dex');
      expect(deobfuscator.clues, isEmpty);
    });

    test('base64 解出非法 UTF-8 或控制字符就不收', () {
      final binary = base64.encode(Uint8List.fromList(
          [0xff, 0xfe, 0xfd, 0xfc, 0xfb, 0xfa, 0xf9, 0xf8, 0xf7]));
      final deobfuscator = NetworkDeobfuscator();
      deobfuscator.collect(binary, sourcePath: 'classes.dex');
      expect(deobfuscator.clues, isEmpty);
    });

    test('太短的串不尝试解码', () {
      final deobfuscator = NetworkDeobfuscator();
      deobfuscator.collect(_b64('a.io'), sourcePath: 'classes.dex');
      expect(deobfuscator.clues, isEmpty);
      expect(deobfuscator.attempts, 0);
    });

    test('普通类名 / 英文句子不触发解码', () {
      final deobfuscator = NetworkDeobfuscator();
      deobfuscator.collect('Lcom/example/SomeClass;',
          sourcePath: 'classes.dex');
      deobfuscator.collect('this is a normal sentence',
          sourcePath: 'classes.dex');
      // 全字母方法名也在 base64 字符集内，但第一块解出来不是可打印 ASCII。
      deobfuscator.collect('getApplicationContext', sourcePath: 'classes.dex');
      expect(deobfuscator.attempts, 0);
    });
  });

  group('NetworkDeobfuscator — 预算与去重', () {
    test('同一来源重复出现只收一条；来源不同各自一条', () {
      final source = _b64('https://api.example.com/v1');
      final deobfuscator = NetworkDeobfuscator();
      deobfuscator.collect(source, sourcePath: 'classes.dex');
      deobfuscator.collect(source, sourcePath: 'classes.dex');
      deobfuscator.collect(source, sourcePath: 'classes2.dex');

      expect(deobfuscator.clues, hasLength(2));
      expect(deobfuscator.clues.map((c) => c.sourcePath).toSet(),
          {'classes.dex', 'classes2.dex'});
    });

    test('候选总数达到上限后置 truncated，不无限增长', () {
      final deobfuscator = NetworkDeobfuscator(maxClues: 2);
      for (var i = 0; i < 5; i++) {
        deobfuscator.collect(_b64('https://host$i.example.com/p'),
            sourcePath: 'classes.dex');
      }
      expect(deobfuscator.clues, hasLength(2));
      expect(deobfuscator.truncated, isTrue);
    });

    test('解码尝试达到上限后置 truncated', () {
      final deobfuscator = NetworkDeobfuscator(maxAttempts: 1);
      deobfuscator.collect(_b64('https://one.example.com/a'),
          sourcePath: 'classes.dex');
      deobfuscator.collect(_b64('https://two.example.com/b'),
          sourcePath: 'classes.dex');
      expect(deobfuscator.clues, hasLength(1));
      expect(deobfuscator.attempts, 1);
      expect(deobfuscator.truncated, isTrue);
    });
  });

  group('NetworkFacts — 候选单列', () {
    test('只有候选时也不算空', () {
      final deobfuscator = NetworkDeobfuscator();
      deobfuscator.collect(_b64('https://api.example.com/v1'),
          sourcePath: 'classes.dex');
      final facts = NetworkFacts(derivedClues: deobfuscator.clues);
      expect(facts.isEmpty, isFalse);
      expect(facts.domains, isEmpty);
      expect(facts.derivedClues, hasLength(1));
      expect(facts.toString(), contains('1 derived clues'));
    });

    test('toJson 带编码方式与来源片段', () {
      final deobfuscator = NetworkDeobfuscator();
      deobfuscator.collect(_b64('https://api.example.com/v1'),
          sourcePath: 'classes.dex');
      final json = deobfuscator.clues.single.toJson();
      expect(json['encoding'], 'base64');
      expect(json['value'], 'https://api.example.com/v1');
      expect(json['sourcePath'], 'classes.dex');
      expect(json['sourceSnippet'], isNotEmpty);
    });
  });
}
