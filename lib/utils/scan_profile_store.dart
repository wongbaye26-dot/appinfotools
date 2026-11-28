import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:analysis_model/analysis_model.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'tool_paths.dart';

/// 一份扫描配置：名称、说明、自定义规则与**扫描器开关**。
///
/// 关掉的扫描器在分析时整段跳过（不是只隐藏 UI）：开关写进配置后由
/// `lib/pages/info_page.dart` 在解析后按阶段判断，避免出现「UI 隐藏但仍在跑」
/// 的假省时。
class ScanProfileBundle {
  final String id;
  final String name;
  final String description;
  final List<CustomRule> rules;

  /// 本配置里**关闭**的扫描阶段。默认空集 = 全部开启。
  final Set<ScanStage> disabledStages;

  const ScanProfileBundle({
    required this.id,
    required this.name,
    this.description = '',
    this.rules = const [],
    this.disabledStages = const {},
  });

  bool isStageEnabled(ScanStage stage) => !disabledStages.contains(stage);

  bool get isBuiltIn => id == ScanProfileStore.builtInProfileId;

  int get enabledRuleCount => rules.where((rule) => rule.enabled).length;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'rules': [for (final rule in rules) rule.toJson()],
        if (disabledStages.isNotEmpty)
          'disabledStages': [for (final stage in disabledStages) stage.name],
      };

  static ScanProfileBundle fromJson(Map<String, dynamic> json) {
    final rawRules = json['rules'];
    final rules = <CustomRule>[];
    if (rawRules is List) {
      for (final item in rawRules) {
        if (item is Map) {
          rules.add(CustomRule.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    final disabled = <ScanStage>{};
    final rawDisabled = json['disabledStages'];
    if (rawDisabled is List) {
      for (final item in rawDisabled) {
        if (item is! String) continue;
        final stage = ScanStage.values
            .where((candidate) => candidate.name == item)
            .firstOrNull;
        if (stage != null) disabled.add(stage);
      }
    }
    return ScanProfileBundle(
      id: (json['id'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? '',
      description: (json['description'] as String?) ?? '',
      rules: rules,
      disabledStages: disabled,
    );
  }

  ScanProfileBundle copyWith({
    String? name,
    String? description,
    List<CustomRule>? rules,
    Set<ScanStage>? disabledStages,
  }) =>
      ScanProfileBundle(
        id: id,
        name: name ?? this.name,
        description: description ?? this.description,
        rules: rules ?? this.rules,
        disabledStages: disabledStages ?? this.disabledStages,
      );
}

/// 扫描配置的持久化存储。
///
/// 文件：`<appSupportDir>/scan_profiles.json`。坏文件只记日志并回落到
/// 默认配置，不让设置页打不开 —— 与 LibChecker 导入的容错策略一致。
class ScanProfileStore extends ChangeNotifier {
  ScanProfileStore._();

  static const String builtInProfileId = 'default';

  static final ScanProfileStore instance = ScanProfileStore._();

  static final _log = Logger('ScanProfileStore');

  static const int schemaVersion = 1;

  Directory? _debugDir;

  String? _activeId;
  List<ScanProfileBundle> _profiles = const [];
  bool _loaded = false;

  /// 测试注入目录；生产用 [ToolPaths.appSupportDir]。
  void debugUseDirectory(Directory? directory) {
    _debugDir = directory;
    _loaded = false;
    _profiles = const [];
    _activeId = null;
  }

  Directory get _directory => _debugDir ?? Directory(ToolPaths.appSupportDir);

  File get _file => File(p.join(_directory.path, 'scan_profiles.json'));

  ScanProfileBundle get builtInProfile =>
      const ScanProfileBundle(id: builtInProfileId, name: '默认');

  List<ScanProfileBundle> get profiles => [builtInProfile, ..._profiles];

  String get activeId {
    if (_activeId == null) return builtInProfileId;
    if (!profiles.any((profile) => profile.id == _activeId)) {
      return builtInProfileId;
    }
    return _activeId!;
  }

  ScanProfileBundle get activeProfile {
    for (final profile in profiles) {
      if (profile.id == activeId) return profile;
    }
    return builtInProfile;
  }

  List<CustomRule> get activeRules =>
      activeProfile.rules.where((rule) => rule.enabled).toList(growable: false);

  /// 当前配置是否启用某个扫描阶段（未加载时按「启用」处理，避免默认静默关掉）。
  bool isStageEnabled(ScanStage stage) => activeProfile.isStageEnabled(stage);

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      if (!_file.existsSync()) return;
      final decoded = jsonDecode(_file.readAsStringSync());
      if (decoded is! Map) return;
      final map = Map<String, dynamic>.from(decoded);
      final rawProfiles = map['profiles'];
      final loaded = <ScanProfileBundle>[];
      if (rawProfiles is List) {
        for (final item in rawProfiles) {
          if (item is! Map) continue;
          final bundle = ScanProfileBundle.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (bundle.id.isEmpty || bundle.id == builtInProfileId) continue;
          if (bundle.name.isEmpty) continue;
          loaded.add(bundle);
        }
      }
      _profiles = loaded;
      _activeId = map['activeId'] as String?;
      notifyListeners();
    } catch (e) {
      _log.warning('扫描配置读取失败，回落到默认配置：$e');
    }
  }

  Future<void> setActive(String id) async {
    await ensureLoaded();
    _activeId = id;
    await _persist();
    notifyListeners();
  }

  /// 新增或覆盖一份配置（按 id）。
  Future<void> save(ScanProfileBundle bundle) async {
    await ensureLoaded();
    if (bundle.id.isEmpty || bundle.id == builtInProfileId) {
      throw const CustomRuleException('配置 id 不能为空，且不能用内置 id');
    }
    for (final rule in bundle.rules) {
      rule.validate();
    }
    final next = [..._profiles];
    final index = next.indexWhere((item) => item.id == bundle.id);
    if (index >= 0) {
      next[index] = bundle;
    } else {
      next.add(bundle);
    }
    _profiles = next;
    await _persist();
    notifyListeners();
  }

  Future<void> remove(String id) async {
    await ensureLoaded();
    _profiles = _profiles.where((profile) => profile.id != id).toList();
    if (_activeId == id) _activeId = builtInProfileId;
    await _persist();
    notifyListeners();
  }

  /// 导出当前全部配置（含内置默认），供用户备份或分享。
  String exportJson() => const JsonEncoder.withIndent('  ').convert({
        'schemaVersion': schemaVersion,
        'activeId': activeId,
        'profiles': [for (final profile in profiles) profile.toJson()],
      });

  /// 导入配置：按 id 合并，返回导入的条数。
  ///
  /// 解析失败抛 [CustomRuleException]，调用方负责提示；单条坏规则会让
  /// 整次导入失败 —— 部分成功比全失败更难解释。
  Future<int> importJson(String text) async {
    await ensureLoaded();
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (e) {
      throw CustomRuleException('不是合法 JSON：${e.message}');
    }
    if (decoded is! Map) {
      throw const CustomRuleException('顶层必须是对象');
    }
    final map = Map<String, dynamic>.from(decoded);
    final rawProfiles = map['profiles'];
    if (rawProfiles is! List) {
      throw const CustomRuleException('缺少 profiles 数组');
    }
    final imported = <ScanProfileBundle>[];
    for (final item in rawProfiles) {
      if (item is! Map) continue;
      final bundle =
          ScanProfileBundle.fromJson(Map<String, dynamic>.from(item));
      if (bundle.id == builtInProfileId) continue;
      if (bundle.id.isEmpty || bundle.name.isEmpty) {
        throw const CustomRuleException('配置缺少 id 或 name');
      }
      for (final rule in bundle.rules) {
        rule.validate();
      }
      imported.add(bundle);
    }
    if (imported.isEmpty) {
      throw const CustomRuleException('没有可导入的配置（内置默认不导入）');
    }
    final next = [..._profiles];
    for (final bundle in imported) {
      final index = next.indexWhere((item) => item.id == bundle.id);
      if (index >= 0) {
        next[index] = bundle;
      } else {
        next.add(bundle);
      }
    }
    _profiles = next;
    final active = map['activeId'];
    if (active is String && profiles.any((profile) => profile.id == active)) {
      _activeId = active;
    }
    await _persist();
    return imported.length;
  }

  /// 清空自定义配置（回落到内置默认）。
  Future<void> clear() async {
    await ensureLoaded();
    _profiles = const [];
    _activeId = builtInProfileId;
    await _persist();
  }

  Future<void> _persist() async {
    try {
      if (!_directory.existsSync()) {
        _directory.createSync(recursive: true);
      }
      final tmp = File('${_file.path}.tmp');
      tmp.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'schemaVersion': schemaVersion,
          'activeId': _activeId,
          'profiles': [for (final profile in _profiles) profile.toJson()],
        }),
      );
      tmp.renameSync(_file.path);
    } catch (e) {
      _log.warning('扫描配置写入失败：$e');
    }
  }
}
