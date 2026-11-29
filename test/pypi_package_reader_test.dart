import 'dart:convert';

import 'package:apk_info_tool/utils/pypi_package_reader.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
