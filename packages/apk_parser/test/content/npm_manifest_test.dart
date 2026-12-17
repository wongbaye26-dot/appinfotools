import 'dart:convert';

import 'package:apk_parser/apk_parser.dart';
import 'package:archive/archive.dart';
import 'package:test/test.dart';

Archive _zip(Map<String, String> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    final bytes = utf8.encode(entry.value);
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }
  return archive;
}

void main() {
  test('读出 name/version 并生成两种 purl 写法', () {
    final components = NpmPackageReader.read(
      _zip({
        'assets/package.json': '{"name":"@scope/pkg","version":"1.2.3"}',
      }),
    );
    final component = components.single;
    expect(component.display, '@scope/pkg@1.2.3');
    expect(component.puris, contains('pkg:npm/%40scope/pkg'));
    expect(component.puris, contains('pkg:npm/@scope/pkg'));
  });

  test('缺版本、坏 JSON、非法包名都跳过', () {
    final components = NpmPackageReader.read(
      _zip({
        'a/package.json': '{"name":"no-version"}',
        'b/package.json': '{ not json',
        'c/package.json': '{"name":"has space","version":"1.0.0"}',
        'd/package.json': '{"name":"ok","version":"2.0.0"}',
      }),
    );
    expect(components.single.name, 'ok');
    expect(components.single.version, '2.0.0');
  });

  test('同名同版本去重，保留第一条路径', () {
    final components = NpmPackageReader.read(
      _zip({
        'a/package.json': '{"name":"dup","version":"1.0.0"}',
        'b/package.json': '{"name":"dup","version":"1.0.0"}',
        'c/package.json': '{"name":"dup","version":"1.0.1"}',
      }),
    );
    expect(components, hasLength(2));
    expect(components.first.path, 'a/package.json');
  });

  test('非 package.json 文件不读', () {
    expect(
      NpmPackageReader.read(_zip({'a/packages.json': '{"name":"x"}'})),
      isEmpty,
    );
  });

  test('license 字符串与 licenses 数组都读成声明，清洗去重', () {
    final components = NpmPackageReader.read(
      _zip({
        'a/package.json': '{"name":"a","version":"1.0.0","license":"  MIT  "}',
        'b/package.json':
            '{"name":"b","version":"1.0.0","license":{"type":"Apache-2.0"}}',
        'c/package.json':
            '{"name":"c","version":"1.0.0","licenses":[{"type":"MIT"},'
                '"ISC","mit"]}',
      }),
    );
    final byName = {for (final c in components) c.name: c};
    expect(byName['a']!.licenses, ['MIT']);
    expect(byName['b']!.licenses, ['Apache-2.0']);
    // 大小写不敏感去重，保留首次出现。
    expect(byName['c']!.licenses, ['MIT', 'ISC']);
  });

  test('没有许可证声明时为空列表，占位值与超长正文被丢弃', () {
    final components = NpmPackageReader.read(
      _zip({
        'a/package.json': '{"name":"a","version":"1.0.0"}',
        'b/package.json': '{"name":"b","version":"1.0.0","license":"UNKNOWN"}',
        'c/package.json':
            '{"name":"c","version":"1.0.0","license":"${List.filled(200, "x").join()}"}',
        'd/package.json': '{"name":"d","version":"1.0.0","license":"MIT",'
            '"licenses":"Apache-2.0"}',
      }),
    );
    final byName = {for (final c in components) c.name: c};
    expect(byName['a']!.licenses, isEmpty);
    expect(byName['b']!.licenses, isEmpty);
    expect(byName['c']!.licenses, isEmpty);
    expect(byName['d']!.licenses, ['MIT']);
  });
}
