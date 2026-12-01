import 'package:ai_evidence/ai_evidence.dart';
import 'package:ipa_parser/ipa_parser.dart';

import '../ipaparser/ipa_analysis.dart';

/// 把 iOS 注入式动态库的能力画像变成 AI 证据。
///
/// 为什么要在应用层做：`IpaAnalysis` 是唯一同时持有「嵌套二进制字节」与
/// 「它挂在哪里」的地方。把扫描结果留在这里、以证据条目交给 AI，模型看到
/// 的是「qbkstregiv.dylib 有 keychain/网络/设备指纹，没有剪贴板与钱包原语」，
/// 而不是笼统的一句「包里有动态库」。
///
/// 只发**能力、域名与符号**；dylib 原始字节不上传。
/// 安装名与文件名不一致时，给模型一句明确提示，而不是让它自己比对。
String _installNameNote(IosDylibProfile profile) {
  final installName = profile.installName;
  if (installName == null || installName.isEmpty) return '';
  final installedLeaf = installName.split('/').last;
  final diskLeaf = profile.path.split('/').last;
  if (installedLeaf == diskLeaf) return '';
  return '; installName=$installName (renamed: disk file is $diskLeaf)';
}

List<EvidenceItem> buildDylibEvidence(IpaAnalysis? analysis) {
  if (analysis == null) return const [];
  final items = <EvidenceItem>[];
  for (final nested in analysis.nestedBinaries) {
    if (!nested.path.toLowerCase().endsWith('.dylib')) continue;
    final bytes = nested.bytes;
    // 没保留字节：不编造能力，覆盖率会显示它未扫描。
    if (bytes == null || bytes.isEmpty) continue;
    final profile = IosDylibScanner.scan(path: nested.path, bytes: bytes);
    final caps = profile.capabilities.map((c) => c.label).toList()..sort();
    final leaf = profile.path.split('/').last;
    items.add(EvidenceItem(
      // 稳定 id：同一路径重复分析得到同一条，便于对比两次分析。
      id: 'dylib:${profile.path}',
      kind: EvidenceKind.nativeSymbol,
      summary: 'dylib $leaf: capabilities=[${caps.join(', ')}]; '
          'domains=${profile.domains.length}; imports=${profile.importedSymbols}'
          '${_installNameNote(profile)}',
      payload: {
        'path': profile.path,
        'sizeBytes': profile.sizeBytes,
        'capabilities': caps.isEmpty ? const ['none'] : caps,
        'domains': profile.domains,
        'linkedLibraries': profile.linkedLibraries,
        'importedSymbols': profile.importedSymbols,
        'isMachO': profile.isMachO,
        'installName': profile.installName,
        'addresses': [
          for (final hit in profile.addresses.take(8))
            '${hit.format.label}: ${hit.address}',
        ],
        'samples': {
          for (final entry in profile.samples.entries)
            entry.key.label: entry.value.take(2).toList(),
        },
      },
      level: RedactionLevel.internal,
    ));
  }
  return items;
}
