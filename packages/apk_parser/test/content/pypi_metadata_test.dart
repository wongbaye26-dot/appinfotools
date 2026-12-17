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
  test('dist-info METADATA 读 Name/Version 并规范化名字', () {
    final components = PypiPackageReader.read(
      _zip({
        'assets/python/site-packages/Requests-2.31.0.dist-info/METADATA':
            'Metadata-Version: 2.1\nName: Requests\nVersion: 2.31.0\n\n'
                'Description:\nName: not-a-header\n',
      }),
    );
    final component = components.single;
    expect(component.name, 'requests');
    expect(component.version, '2.31.0');
    expect(component.purl, 'pkg:pypi/requests');
    expect(component.display, 'requests@2.31.0');

    components.clear();
    // PEP 503 折叠：下划线/点/连续横线都折成单个 -
    expect(PypiPackageReader.canonicalName('Zope.Interface'), 'zope-interface');
    expect(PypiPackageReader.canonicalName('a__b..c'), 'a-b-c');
  });

  test('缺版本、坏头部、空文件跳过', () {
    final components = PypiPackageReader.read(
      _zip({
        'a/x.dist-info/METADATA': 'Name: no-version\n\n',
        'b/y.egg-info/PKG-INFO': 'Version: 1.0.0\n\n',
        'c/z.dist-info/METADATA': '',
        'd/ok.dist-info/METADATA':
            'Name: flask\nVersion: 3.0.0\nRequires-Python: >=3.8\n\n',
      }),
    );
    expect(components.single.name, 'flask');
  });

  test('同名同版本去重，非元数据文件不读', () {
    final components = PypiPackageReader.read(
      _zip({
        'a/dup.dist-info/METADATA': 'Name: dup\nVersion: 1.0.0\n\n',
        'b/dup.dist-info/METADATA': 'Name: dup\nVersion: 1.0.0\n\n',
        'c/readme.txt': 'Name: dup\nVersion: 1.0.0\n\n',
      }),
    );
    expect(components, hasLength(1));
    expect(components.single.path, 'a/dup.dist-info/METADATA');
  });

  test('License-Expression、License 与 Classifier 都读成声明并去重', () {
    final components = PypiPackageReader.read(
      _zip({
        'a/x.dist-info/METADATA': 'Name: x\nVersion: 1.0.0\n'
            'License-Expression: MIT OR Apache-2.0\n'
            'License: MIT OR Apache-2.0\n'
            'Classifier: License :: OSI Approved :: MIT License\n\n',
        'b/y.dist-info/METADATA': 'Name: y\nVersion: 1.0.0\n'
            'License: UNKNOWN\n'
            'Classifier: License :: OSI Approved :: Apache Software License\n'
            'Classifier: Programming Language :: Python :: 3\n\n',
      }),
    );
    final byName = {for (final c in components) c.name: c};
    expect(byName['x']!.licenses, ['MIT OR Apache-2.0', 'MIT License']);
    expect(byName['y']!.licenses, ['Apache Software License']);
  });

  test('没有许可证声明时为空列表，超长 License 正文被丢弃', () {
    final components = PypiPackageReader.read(
      _zip({
        'a/x.dist-info/METADATA': 'Name: x\nVersion: 1.0.0\n\n',
        'b/y.dist-info/METADATA': 'Name: y\nVersion: 1.0.0\n'
            'License: ${List.filled(20, "Copyright notice ").join()}\n\n',
      }),
    );
    final byName = {for (final c in components) c.name: c};
    expect(byName['x']!.licenses, isEmpty);
    expect(byName['y']!.licenses, isEmpty);
  });
}
