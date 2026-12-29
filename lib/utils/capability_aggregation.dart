import 'package:analysis_model/analysis_model.dart';
import 'package:apk_info_tool/gen/strings.g.dart';

/// 跨主题的「能力」标签：把不同检测主题（`SecurityCategory`）、不同规则
/// 指向的同一类能力归并到一起。
///
/// 与按主题聚合的「能力视图」（`AnalysisReport.capabilityGroups`）的分工：
/// 主题视图回答「在哪些方向上被点名最多」；这里回答「这个应用涉及哪些
/// 能力」。同一条 `IOS-RULE-G` 可能同时提到通讯录、位置与上传，
/// `IOS-CAMERA` 与 `IOS-RULE-B` 也都指向相机 / 图片 —— 按能力归并之后，
/// 读者不用自己把并列的几条发现串起来。
///
/// **只做归并，不做判定**：具备某项能力不等于它被滥用（正规相机应用也
/// 有相机能力），严重程度仍然看具体发现项的等级。
enum AppCapability {
  /// 无障碍服务、设备管理器、通知监听。
  accessibility,
  clipboard,
  screenCapture,
  photoLibrary,
  camera,
  microphone,
  contacts,
  location,
  sms,
  deviceIdentity,
  ocr,
  networkUpload,
  cryptoAsset,
  tracking,
  backgroundTask,
  bluetooth,
  motion,
}

/// 一项能力在本次分析里的聚合结果。
class CapabilityHit {
  final AppCapability capability;

  /// 涉及该能力的发现项里的最高等级（按严重度排序，`unknown` 垫底）。
  final SecuritySeverity highestSeverity;

  /// 涉及该能力的发现条数（已排除 `isMeta`）。
  final int count;

  /// 涉及该能力的规则 id（排序去重）。
  final List<String> rules;

  const CapabilityHit({
    required this.capability,
    required this.highestSeverity,
    required this.count,
    required this.rules,
  });
}

/// 把发现项按「涉及的能力」归并。
///
/// - 排除 `isMeta`（元信息与否定结论不是发现，不能让「未发现上传」撑出
///   一个「网络上传」能力，与按主题聚合同一口径）。
/// - 能力的来源有两处：规则本身的静态映射（原子规则、权限规则），以及
///   组合规则在 `messageArgs['sources']` 里给出的实际来源 id（例如
///   `ANDROID-RULE-G` 可能只提到「通讯录 + 上传」，不该把短信也算上）。
/// - 少于两项能力时返回空：只有一项能力时归并没有信息量，整节不渲染。
/// - 排序：最高等级 → 条数 → 枚举顺序。
List<CapabilityHit> aggregateCapabilities(List<SecurityFinding> findings) {
  final grouped = <AppCapability, List<SecurityFinding>>{};
  for (final finding in findings) {
    if (finding.isMeta) continue;
    for (final capability in _capabilitiesOf(finding)) {
      (grouped[capability] ??= []).add(finding);
    }
  }
  if (grouped.length < 2) return const [];

  final ordered = grouped.entries.toList()
    ..sort((a, b) {
      final ra = a.value
          .map((f) => _severityRank(f.severity))
          .reduce((x, y) => x < y ? x : y);
      final rb = b.value
          .map((f) => _severityRank(f.severity))
          .reduce((x, y) => x < y ? x : y);
      if (ra != rb) return ra.compareTo(rb);
      if (a.value.length != b.value.length) {
        return b.value.length.compareTo(a.value.length);
      }
      return a.key.index.compareTo(b.key.index);
    });

  return [
    for (final entry in ordered)
      CapabilityHit(
        capability: entry.key,
        highestSeverity: entry.value
            .map((f) => f.severity)
            .reduce((x, y) => _severityRank(x) <= _severityRank(y) ? x : y),
        count: entry.value.length,
        rules: entry.value.map((f) => f.ruleId).toSet().toList()..sort(),
      ),
  ];
}

/// 能力名本地化。未知能力不会走到这里（枚举封闭），没有英文回退分支。
String capabilityLabel(AppCapability capability, Translations t) =>
    switch (capability) {
      AppCapability.accessibility => t.security.capabilities.accessibility,
      AppCapability.clipboard => t.security.capabilities.clipboard,
      AppCapability.screenCapture => t.security.capabilities.screenCapture,
      AppCapability.photoLibrary => t.security.capabilities.photoLibrary,
      AppCapability.camera => t.security.capabilities.camera,
      AppCapability.microphone => t.security.capabilities.microphone,
      AppCapability.contacts => t.security.capabilities.contacts,
      AppCapability.location => t.security.capabilities.location,
      AppCapability.sms => t.security.capabilities.sms,
      AppCapability.deviceIdentity => t.security.capabilities.deviceIdentity,
      AppCapability.ocr => t.security.capabilities.ocr,
      AppCapability.networkUpload => t.security.capabilities.networkUpload,
      AppCapability.cryptoAsset => t.security.capabilities.cryptoAsset,
      AppCapability.tracking => t.security.capabilities.tracking,
      AppCapability.backgroundTask => t.security.capabilities.backgroundTask,
      AppCapability.bluetooth => t.security.capabilities.bluetooth,
      AppCapability.motion => t.security.capabilities.motion,
    };

int _severityRank(SecuritySeverity s) => switch (s) {
      SecuritySeverity.p0 => 0,
      SecuritySeverity.p1 => 1,
      SecuritySeverity.p2 => 2,
      SecuritySeverity.p3 => 3,
      SecuritySeverity.info => 4,
      // 「无法判定」排最后：它不是「不严重」，而是「不知道」。
      SecuritySeverity.unknown => 5,
    };

Set<AppCapability> _capabilitiesOf(SecurityFinding finding) {
  final capabilities = <AppCapability>{};

  // 1) 规则静态映射（原子规则 + 组合规则的固定成分）。
  final byRule = _ruleCapabilities[finding.ruleId];
  if (byRule != null) capabilities.addAll(byRule);

  // 2) Android 权限规则：`ANDROID-PERMISSION-<权限短名>`，按权限归到能力。
  if (finding.ruleId.startsWith('ANDROID-PERMISSION-')) {
    final name = finding.ruleId.substring('ANDROID-PERMISSION-'.length);
    final byPermission = _permissionCapabilities[name];
    if (byPermission != null) capabilities.add(byPermission);
  }

  // 3) 组合规则在 `sources` 里给出的实际来源 id：比静态映射更精确，
  //    例如 `ANDROID-RULE-G` 只命中「通讯录 + 上传」时不会算上短信。
  final sources = finding.messageArgs['sources'];
  if (sources is List) {
    for (final source in sources) {
      if (source is String) {
        capabilities.addAll(_sourceCapabilities[source] ?? const []);
      }
    }
  }

  return capabilities;
}

/// 组合规则 `messageArgs['sources']` 的稳定 id → 能力。
///
/// 来源：`android_security_rules.dart`（RULE-G / SPECIAL-ACCESS）与
/// `ios_privacy_audit.dart`（RULE-B / C / E / G）。
const _sourceCapabilities = <String, List<AppCapability>>{
  'photo_library': [AppCapability.photoLibrary],
  'photo_picker': [AppCapability.photoLibrary],
  'camera': [AppCapability.camera],
  'clipboard': [AppCapability.clipboard],
  'contacts': [AppCapability.contacts],
  'microphone': [AppCapability.microphone],
  'recording': [AppCapability.microphone],
  'location': [AppCapability.location],
  'sms': [AppCapability.sms],
  'device_id': [AppCapability.deviceIdentity],
  'bluetooth': [AppCapability.bluetooth],
  'motion': [AppCapability.motion],
  'tracking': [AppCapability.tracking],
  'ocr': [AppCapability.ocr],
  'accessibility': [AppCapability.accessibility],
  'device_admin': [AppCapability.accessibility],
  'notification_listener': [AppCapability.accessibility],
};

/// 规则 id → 能力。只映射语义明确指向某项能力的规则；配置类、完整性类
/// 规则（debuggable / 签名 / 明文流量 / 基线等）不对应「能力」，不列。
const _ruleCapabilities = <String, List<AppCapability>>{
  // ---- Android ----
  'ANDROID-ACCESSIBILITY-ABUSE': [AppCapability.accessibility],
  'ANDROID-SPECIAL-ACCESS': [AppCapability.accessibility],
  'ANDROID-CLIPBOARD-ADDRESS-SWAP': [AppCapability.clipboard],
  'ANDROID-SCREEN-CAPTURE': [AppCapability.screenCapture],
  'ANDROID-OCR-CAPABILITY': [AppCapability.ocr],
  'ANDROID-RULE-A': [AppCapability.photoLibrary],
  'ANDROID-RULE-B': [AppCapability.photoLibrary, AppCapability.ocr],
  'ANDROID-RULE-C': [
    AppCapability.photoLibrary,
    AppCapability.ocr,
    AppCapability.networkUpload,
  ],
  'ANDROID-RULE-E': [
    AppCapability.backgroundTask,
    AppCapability.networkUpload,
  ],
  'ANDROID-RULE-G': [AppCapability.networkUpload],
  'ANDROID-UPLOAD-API': [AppCapability.networkUpload],
  'ANDROID-CRYPTO-THEFT-RISK': [AppCapability.cryptoAsset],
  'ANDROID-MNEMONIC-EXFIL': [AppCapability.cryptoAsset],
  // ---- iOS ----
  'IOS-CAMERA': [AppCapability.camera],
  'IOS-CAMERA-NO-USAGE': [AppCapability.camera],
  'IOS-PHOTO-LIBRARY': [AppCapability.photoLibrary],
  'IOS-PHOTO-LIBRARY-NO-USAGE': [AppCapability.photoLibrary],
  'IOS-PHOTO-PICKER': [AppCapability.photoLibrary],
  'IOS-RULE-A': [AppCapability.photoLibrary],
  'IOS-CLIPBOARD-ADDRESS-SWAP': [AppCapability.clipboard],
  'IOS-OCR-CAPABILITY': [AppCapability.ocr],
  'IOS-RULE-B': [AppCapability.photoLibrary, AppCapability.ocr],
  'IOS-RULE-C': [
    AppCapability.photoLibrary,
    AppCapability.ocr,
    AppCapability.networkUpload,
  ],
  'IOS-UPLOAD-API': [AppCapability.networkUpload],
  'IOS-RULE-E': [
    AppCapability.backgroundTask,
    AppCapability.networkUpload,
  ],
  'IOS-RULE-G': [AppCapability.networkUpload],
  'IOS-RULE-G-COMMON': [AppCapability.networkUpload],
  'IOS-CRYPTO-THEFT-RISK': [AppCapability.cryptoAsset],
  'IOS-MNEMONIC-EXFIL': [AppCapability.cryptoAsset],
  'IOS-DYLIB-CRYPTO-CAPABILITY': [AppCapability.cryptoAsset],
  'IOS-PRIVACY-TRACKING': [AppCapability.tracking],
};

/// Android 权限短名 → 能力。只列有明确能力含义的权限；未列出的权限
/// 不参与能力聚合（例如网络、唤醒锁这类基础权限）。
const _permissionCapabilities = <String, AppCapability>{
  'CAMERA': AppCapability.camera,
  'RECORD_AUDIO': AppCapability.microphone,
  'READ_CONTACTS': AppCapability.contacts,
  'WRITE_CONTACTS': AppCapability.contacts,
  'GET_ACCOUNTS': AppCapability.contacts,
  'ACCESS_FINE_LOCATION': AppCapability.location,
  'ACCESS_COARSE_LOCATION': AppCapability.location,
  'ACCESS_BACKGROUND_LOCATION': AppCapability.location,
  'READ_SMS': AppCapability.sms,
  'RECEIVE_SMS': AppCapability.sms,
  'SEND_SMS': AppCapability.sms,
  'RECEIVE_MMS': AppCapability.sms,
  'READ_MEDIA_IMAGES': AppCapability.photoLibrary,
  'READ_MEDIA_VIDEO': AppCapability.photoLibrary,
  'READ_MEDIA_VISUAL_USER_SELECTED': AppCapability.photoLibrary,
  'READ_EXTERNAL_STORAGE': AppCapability.photoLibrary,
  'WRITE_EXTERNAL_STORAGE': AppCapability.photoLibrary,
  'MANAGE_EXTERNAL_STORAGE': AppCapability.photoLibrary,
};
