import 'dart:typed_data';

import 'package:analysis_model/analysis_model.dart';

import 'ios_call_sites.dart';
import 'ios_crypto_audit.dart';
import 'ios_crypto_theft_chain.dart';
import 'ios_dylib_capability.dart';
import 'ios_unicode_phrases.dart';
import 'ios_strings_unicode.dart';
import 'ios_jailbreak_audit.dart';
import 'ios_repackaging_audit.dart';

import '../ipa_container.dart';
import '../ipa_icon.dart';
import '../ipa_info_plist.dart';
import '../ipa_layout.dart';
import '../ios_reference_tables.dart';
import '../macho.dart';
import '../ios_signature.dart';
import '../plist/plist_value.dart';
import 'ios_native_symbol_audit.dart';

/// Mach-O 可执行文件的字符串线索扫描预算。
///
/// 与 Android 侧 `DexClueScanner` 的预算口径一致：先定上限再读，
/// 超限的部分如实记为未覆盖。
class _Budget {
  /// 单个可执行文件的字符串扫描上限（64 MiB）。
  ///
  /// 原先是 16 MiB —— 实测 `sun_signed.ipa` 的主可执行文件 34.3 MiB，
  /// 后 19.2 MiB（47%）**完全没扫**，而 `AVCapture` 恰好就在那一段里
  /// （B-6 的误报就是这么来的）。真实 App 的主二进制 30–80 MB 很常见，
  /// 16 MiB 太小。
  static const int maxBytes = 64 * 1024 * 1024;

  /// `__TEXT,__ustring` 的四种端序/对齐组合扫描上限。
  ///
  /// 这一节通常只有几十 KB，但不可信文件可以把节声明得很大；四遍扫描
  /// 会让代价翻四倍，所以单独给个上限，超出部分如实记为截断。
  static const int maxUstringBytes = 8 * 1024 * 1024;

  static const int minStringLength = 6;
  static const int maxSamplesPerMarker = 5;
}

/// 从 Mach-O 可执行文件里观察到的一类符号/字符串线索。
class _MachOClue {
  final String markerId;
  final String description;

  /// 命中的**字面量**（如 `CNContactStore`）。
  ///
  /// 与 [description] 分开：说明是给人读的（「Contacts framework」），
  /// 字面量是给机器用的（可拿去 grep 代码、可写进诊断）。
  final String literal;
  final List<String> samples;

  /// 命中出现在**哪些可执行文件**里（归档内路径）。
  ///
  /// 阶段 5b 起扫描范围包含嵌套 bundle，因此同一个标记可能来自多个文件 ——
  /// 报告里要能指出是哪一个，否则「扩展里有 OCR」这种结论无从核对。
  final List<String> sources;

  /// 这个字面量是否出现在 **`__objc_classrefs` 的引用表**里。
  ///
  /// 引用表命中说明代码里真的引用了这个类（`objc_msgSend` 拿它当参数），
  /// 比「整文件里搜到这个词」强一档 —— 后者可能只是注释、日志或资源名。
  final bool classReference;

  /// 这个字面量在**代码里的调用点**（`ADRP+ADD/LDR` 引用 + 函数归属）。
  ///
  /// 只有字面量本身就是选择子（`viewDidLoad`、`requestAccessForMediaType:`）
  /// 时才可能非空 —— `multipart/form-data` 这类不是选择子，永远是 `null`。
  IosSelectorCallSite? callSites;

  _MachOClue(
    this.markerId,
    this.description,
    this.literal,
    this.samples, {
    this.sources = const [],
    this.classReference = false,
  });

  _MachOClue withClassReference(bool value) => _MachOClue(
        markerId,
        description,
        literal,
        samples,
        sources: sources,
        classReference: value,
      );
}

/// 一个参与安全扫描的嵌套可执行文件。
///
/// 与 [IosNestedBinary]（解析层）分开：那一层关心「能不能解析」，
/// 这一层关心「有没有字节可以扫」。
class IosNestedExecutableInput {
  /// 可执行文件在归档中的路径（证据位置）。
  final String path;

  /// 所属 bundle 的路径。
  final String bundlePath;

  final IosBundleKind kind;

  /// 字节；`null` 表示没保留下来或读不到（原因见 [failure]）。
  final Uint8List? bytes;

  final String? failure;

  /// 该嵌套 bundle 自己 `Info.plist` 里的用途说明；`null` 表示没读到。
  ///
  /// 主应用的用途说明走 `infoPlist`，这里只放**嵌套 bundle 的** ——
  /// 扩展常常正是处理照片与 OCR 的地方，而主应用的 Info.plist 里可能
  /// 一条相册用途都没有。
  final Map<String, String>? usageDescriptions;

  const IosNestedExecutableInput({
    required this.path,
    required this.bundlePath,
    required this.kind,
    this.bytes,
    this.failure,
    this.usageDescriptions,
  });
}

/// iOS 侧隐私审计。
///
/// 与 Android 侧同样的分工：只读**已经解析好的** [IpaInfoPlist] 与主 Mach-O
/// 可执行文件的字节，不自己开归档，不做反汇编。
///
/// 与 Android 侧**不同**的地方（平台差异，不是实现偏好）：
/// - iOS 没有「权限清单」，只有 `Info.plist` 的用途说明键。因此
///   「应用是否可能访问某类数据」靠 Mach-O 里的 API 符号线索推断，
///   而用途说明与 API 线索是否吻合本身就是一条检测规则
///   （有 API 没说明 → P2）；
/// - `PHPickerViewController`（系统照片选择器）与 PhotoKit（完整照片库）
///   是两条不同的路径，Apple 明确前者不需要完整相册授权 —— 必须分开判断，
///   不能因为见到「照片」字样就把两者混为一谈；
/// - `PrivacyInfo.xcprivacy` 只是**声明性材料**，不等于系统已证实的
///   实际数据访问行为。
class IosPrivacyAudit {
  IosPrivacyAudit._();

  static const String engineVersion = 'ios-security-1.1.0';

  /// 官方基线不一致：事实级 P1。
  static SecurityFinding _baselineMismatchFinding(BaselineMatch baseline) {
    final expected = baseline.expectedFingerprintPrefixes.join(', ');
    final actual = baseline.actualFingerprintPrefixes.join(', ');
    final packageId = baseline.packageId ?? 'unknown';
    return SecurityFinding(
      ruleId: 'IOS-BASELINE-MISMATCH',
      platform: SecurityPlatform.ios,
      category: SecurityCategory.other,
      severity: SecuritySeverity.p1,
      confidence: SecurityConfidence.confirmed,
      finding: 'Official baseline mismatch: $packageId '
          '(expected $expected, actual $actual).',
      evidence: [
        SecurityEvidence(
          source: SecurityEvidenceSource.officialBaseline,
          location: packageId,
          detail: 'entry ${baseline.entryId ?? '—'}; '
              'expected $expected, actual $actual',
        ),
      ],
      recommendation:
          'Verify this package against the official channel package '
          'or published fingerprint before trusting it.',
      messageCode: 'baseline.mismatch',
      messageArgs: {
        'packageId': packageId,
        'expected': expected,
        'actual': actual,
      },
      recommendationCode: 'baseline.mismatch.review',
      limitation: 'A baseline mismatch means the package identity/fingerprint '
          'differs from the recorded official entry; it does not by itself '
          'prove malice.',
      limitationCode: 'baseline.mismatch.limitation',
    );
  }

  /// 密封摘要不一致：事实级 P1，独立于盗 U 五段链。
  static SecurityFinding _sealMismatchFinding(SealCheck seal) {
    final check = seal.checks
        .where((c) => c.state == SealState.mismatch)
        .cast<SealEntryCheck?>()
        .firstWhere((c) => c != null, orElse: () => null);
    final path = check?.path ?? 'seal';
    final expected = check?.expectedDigestPrefix ?? '—';
    final actual = check?.actualDigestPrefix ?? '—';
    return SecurityFinding(
      ruleId: 'IOS-SEAL-MISMATCH',
      platform: SecurityPlatform.ios,
      category: SecurityCategory.other,
      severity: SecuritySeverity.p1,
      confidence: SecurityConfidence.confirmed,
      finding: 'Seal mismatch: $path (expected $expected, actual $actual).',
      evidence: [
        SecurityEvidence(
          source: SecurityEvidenceSource.sealDigest,
          location: path,
          detail: 'expected $expected, actual $actual',
        ),
      ],
      recommendation: 'Treat this as tampering until the package is re-signed '
          'or verified against an official baseline.',
      messageCode: 'seal.mismatch',
      messageArgs: {'path': path, 'expected': expected, 'actual': actual},
      recommendationCode: 'seal.mismatch.review',
      limitation: 'A digest mismatch proves the content differs from the seal '
          'record; it does not identify what changed.',
      limitationCode: 'seal.mismatch.limitation',
    );
  }

  static const String rulesVersion = 'ios-privacy-2026.10.1';

  static final List<(String, String, String)> _markers = [
    // (id, 说明, 字面量) —— 与 Android 侧同样只用字面量，不用宽正则。
    ('photo-full-library', 'PhotoKit full photo library API', 'PHPhotoLibrary'),
    ('photo-asset', 'PHAsset media object API', 'PHAsset'),
    (
      'photo-picker',
      'PHPickerViewController (system photo picker)',
      'PHPickerViewController'
    ),
    // **刻意不收 `PhotosUI`**（V2.8.7）：它作为字面量出现在每个链接了
    // PhotosUI 的二进制的 `LC_LOAD_DYLIB` 里（
    // `/System/Library/Frameworks/PhotosUI.framework/PhotosUI`），
    // 于是「链接了 PhotosUI」被当成「用了照片选择器」——任何带相册功能的
    // 应用都会命中。精确的标记是 `PHPickerViewController`（上面那条）。
    // 这与项目里「判谁提供了某能力用声明式证据，不要子串匹配类名」同一条原则。
    ('camera', 'AVCapture camera API', 'AVCapture'),
    // ---- 通讯录 / 定位 / 麦克风（审计 §10 的广度缺口）----
    //
    // 只收「读取/录制专用」的类名。麦克风刻意**不收** `AVAudioSession` ——
    // 播放音频也要用它，收了等于每个音视频应用都会被报（上一轮
    // `AccessibilityService` 匹配到 `AccessibilityServiceInfo` 就是这类误伤）。
    ('contacts', 'Contacts framework (CNContactStore)', 'CNContactStore'),
    (
      'contacts-legacy',
      'AddressBook framework (ABAddressBook)',
      'ABAddressBook'
    ),
    ('location', 'CoreLocation manager', 'CLLocationManager'),
    ('microphone', 'audio recorder', 'AVAudioRecorder'),
    ('microphone-engine', 'audio engine (input processing)', 'AVAudioEngine'),
    ('ocr', 'Vision text recognition API', 'VNRecognizeText'),
    (
      'ocr-image-request',
      'Vision image request handler',
      'VNImageRequestHandler'
    ),
    ('clipboard', 'UIPasteboard clipboard API', 'UIPasteboard'),
    ('network-session', 'NSURLSession networking', 'NSURLSession'),
    ('network-upload', 'multipart form upload', 'multipart/form-data'),
    ('network-alamofire', 'Alamofire HTTP library', 'Alamofire'),
    ('network-afnetworking', 'AFNetworking HTTP library', 'AFNetworking'),
    // ---- 2026-10-19 审计补的 4 个（iOS 侧标记数只有 Android 的一半）----
    //
    // 选的都是「类名本身就是能力」的条目：ATT 授权与 IDFA 是 iOS 隐私审计的
    // 标准项，蓝牙与运动传感器是体检类 / 手环类应用的主要数据来源。
    (
      'tracking-auth',
      'App Tracking Transparency (ATTrackingManager)',
      'ATTrackingManager'
    ),
    (
      'tracking-id',
      'advertising identifier (ASIdentifierManager)',
      'ASIdentifierManager'
    ),
    ('bluetooth', 'CoreBluetooth central manager', 'CBCentralManager'),
    ('motion', 'Core Motion (accelerometer / activity)', 'CMMotionManager'),
  ];

  /// 「主动请求权限」的选择子。
  ///
  /// ## 为什么单独一张表
  ///
  /// `_markers` 是在整文件里搜字符串 —— 命中只能说明「这个词出现过」，
  /// 可能是日志、注释、资源名。而**选择子表**（`__TEXT,__objc_methname`）
  /// 是这个二进制真正引用过的方法名：`requestTrackingAuthorization...`
  /// 出现在那里，说明代码里有 `objc_msgSend` 拿它去调用。
  ///
  /// 这把证据从「声明了什么」推到「会去申请什么」，比 Info.plist 的用途说明
  /// 强一档 —— 用途说明是上架材料，请求权限是运行时行为。
  ///
  /// 选择子带冒号（`requestAuthorizationForAccessLevel:handler:`），因此
  /// 匹配用**前缀**而不是相等。
  /// 表里第二列是**框架/类名**而不是「相册」「定位」这类词：它们是专有名词，
  /// 不需要翻译，也就不会在英文界面里出现中文、在中文界面里出现英文。
  static const List<(String, String)> _permissionRequestSelectors = [
    ('PHPhotoLibrary', 'requestAuthorizationForAccessLevel'),
    ('ATTrackingManager', 'requestTrackingAuthorization'),
    ('AVCaptureDevice', 'requestAccessForMediaType'),
    ('CNContactStore', 'requestAccessForEntityType'),
    ('CLLocationManager', 'requestWhenInUseAuthorization'),
    ('CLLocationManager', 'requestAlwaysAuthorization'),
    ('AVAudioSession', 'requestRecordPermission'),
    ('UNUserNotificationCenter', 'requestAuthorizationWithOptions'),
    ('HKHealthStore', 'requestAuthorizationToShareTypes'),
  ];

  /// 选择子表最多读多少字节。
  ///
  /// 实测 `sun_signed.ipa` 主可执行文件的 `__objc_methname` 是 120 KB；
  /// 2 MiB 足够覆盖超大二进制，又不至于让一个畸形节把内存吃光。
  static const int maxMethnameBytes = 2 * 1024 * 1024;

  /// [executableBytes] 为主 Mach-O 的内容；`null` 表示读不到
  /// （此时会在 limitations 里明确说明覆盖不足）。
  static SecurityAnalysisResult audit({
    required IpaInfoPlist infoPlist,
    Uint8List? executableBytes,
    String? executablePath,

    /// 嵌套 bundle 的可执行文件（扩展 / Watch / 框架）。
    ///
    /// 阶段 5b 起扫描范围不再只有主应用：App Extension 里的代码同样是这个
    /// 应用的一部分，而且扩展常常**正是**处理照片与 OCR 的地方。
    List<IosNestedExecutableInput> nestedExecutables = const [],

    /// 容器里**含代码**的嵌套 bundle 总数（不含主应用）。
    ///
    /// 与 `nestedExecutables.length` 不同：后者是**传进来参与扫描**的个数，
    /// 调用方可能因为数量上限只传了一部分。用后者当覆盖率分母会把
    /// 「27 个嵌套 bundle 只解析了 24 个」显示成「25/25 已覆盖」。
    ///
    /// 不传时退回旧口径（`nestedExecutables.length`），不编造总数 ——
    /// 但生产调用方必须传。
    int? nestedBundleTotal,

    /// 描述文件里的授权项（`Entitlements`）。
    ///
    /// **为什么需要它**：`get-task-allow` 是 iOS 的 `debuggable` —— 为 true
    /// 时任何拿到设备的人都能用调试器附加进程、读内存。App Store 分发的包
    /// 不含描述文件（授权信息在签名里），此时只能标「不适用」，不能标「没有」。
    List<IosEntitlement> entitlements = const [],

    /// 是否真的读到了描述文件。
    ///
    /// 与 [entitlements] 为空是两件事：`false` 表示**没读到**
    /// （App Store 分发 / 文件缺失 / CMS 解不出来），此时覆盖率要标
    /// `notApplicable` 或 `partial`，而不是「已覆盖、没有问题」。
    bool provisioningProfilePresent = false,

    /// **测试用**：覆盖单文件扫描预算。
    ///
    /// 生产不传（走 [_Budget.maxBytes] = 64 MiB）。测试要验证「被预算截断时
    /// 不判缺失」，如果只能靠真造 64 MiB 字节来触发，那个用例会很慢。
    ///
    /// 不加 `@visibleForTesting`：`meta` 不是本包的依赖，为一个注解引入一个
    /// 依赖不划算。命名与文档已经说清用途。
    int? scanBudgetBytes,

    /// 主应用 bundle 的目录布局事实（重打包判据的输入）。
    ///
    /// 布局只能在持有 `Archive` 的地方算（`IpaAnalysisReader.analyze`），
    /// 审计层拿不到归档 —— 因此由调用方算好传进来。
    ///
    /// 不传时**不产出** `IOS-REPACKAGED`：手工构造的 `IpaAnalysis` 与
    /// 几十个既有测试都不传，编不出「布局正常」这种它们没验证过的结论。
    IpaLayoutFacts? layout,

    /// Phase B 制品清单；`null` = 未接入。
    ArtifactInventory? artifacts,

    /// Phase B 加载链；`null` = 未接入。
    LoadGraph? loadGraph,

    /// Phase B 载荷探测；`null` = 未接入。
    PayloadProbeResult? payloadProbe,

    /// Phase D 密封校验；`null` = 未做/未注入摘要函数。
    SealCheck? seal,

    /// Phase E 官方基线匹配；`null` = 未做/无基线库。
    BaselineMatch? baseline,

    /// 图标解析结果（含 `Assets.car` 的声明与解析状态）。
    ///
    /// 只用于 `ios.assets` 覆盖维度：审计本身不重新打开归档，而
    /// 「资源目录有没有读出来」是覆盖率必须回答的问题。`null` 表示调用方
    /// 没传（手工构造 / 旧路径），该维度标 `notScanned`，不编造结论。
    IosIconResolution? iconResolution,

    /// 归档里的 `.strings` / 本地化文本文件；空表示未提供。
    List<IosStringsFile> stringsFiles = const [],

    /// 仅性能探查用：在每个审计阶段回调一个稳定名字。
    ///
    /// 生产传 `null`；`tool/perf_probe_ios_audit_stages_test.dart` 用它把
    /// RSS 和阶段对应起来。不是诊断文案，不参与本地化。
    void Function(String stage)? onStage,
  }) {
    final budgetBytes = scanBudgetBytes ?? _Budget.maxBytes;
    onStage?.call('start');
    final findings = <SecurityFinding>[];
    final limitations = <AnalysisNote>[];

    // ---- 授权项（Entitlements）----
    findings.addAll(_auditEntitlements(entitlements));
    onStage?.call('entitlements:done');

    // ---- 用途说明键：逐条事实记录 ----
    final usage = infoPlist.privacyUsageDescriptions;
    if (usage.hasValue) {
      for (final entry in usage.value!.entries) {
        findings.add(SecurityFinding(
          ruleId: 'IOS-USAGE-DESCRIPTION',
          platform: SecurityPlatform.ios,
          category: _categoryForKey(entry.key),
          severity: SecuritySeverity.info,
          confidence: SecurityConfidence.confirmed,
          // 已迁移到「稳定 code + 英文回退 + 参数」（B11）。没迁移的发现项
          // 仍按原文渲染，因此不会出现「英文界面下一半中文一半英文」。
          finding: 'Info.plist declares ${entry.key} '
              '(a usage description is provided).',
          messageCode: 'ios.usage_description',
          messageArgs: {'key': entry.key},
          evidence: [
            SecurityEvidence(
              source: SecurityEvidenceSource.infoPlist,
              // **必须写 ${entry.key}**：'$entry.key' 在 Dart 里只插值 `entry`，
              // `.key` 是字面量，会印成 `MapEntry(...).key`。
              location: '${infoPlist.bundle.path}/Info.plist / ${entry.key}',
              detail: entry.value.isEmpty ? '(value is empty)' : entry.value,
            ),
          ],
          recommendation: 'Cross-check against the APIs actually used: see '
              'the corresponding API clue entries in this report.',
          recommendationCode: 'ios.usage_description.cross_check',
        ));
      }
    }

    // ---- 注册的 URL scheme：外部可以唤起本应用的入口 ----
    final urlSchemes = infoPlist.urlSchemes;
    if (urlSchemes.hasValue && urlSchemes.value!.isNotEmpty) {
      findings.add(SecurityFinding(
        ruleId: 'IOS-URL-SCHEMES',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.other,
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.confirmed,
        finding: 'Info.plist registers ${urlSchemes.value!.length} custom '
            'URL scheme(s): ${urlSchemes.value!.join(', ')}. These are entry '
            'points that external callers can use to launch this app — a '
            'factual description of the attack surface; registering a scheme '
            'does not mean the handling logic is flawed.',
        messageCode: 'ios.url_schemes',
        messageArgs: {
          'count': urlSchemes.value!.length,
          'schemes': urlSchemes.value!.join(', '),
        },
        evidence: [
          SecurityEvidence(
            source: SecurityEvidenceSource.infoPlist,
            location: '${infoPlist.bundle.path}/Info.plist / CFBundleURLTypes',
            detail: urlSchemes.value!.join(', '),
          ),
        ],
        limitation: 'The scheme handling code was not inspected (no '
            'disassembly); "the entry point exists" and "the entry point is '
            'safe" are two different things.',
        limitationCode: 'ios.url_schemes.limitation',
        recommendation: 'To assess the attack surface, manually check whether '
            'the scheme handling logic validates the caller and whether it '
            'concatenates parameters straight into paths or SQL.',
        recommendationCode: 'ios.url_schemes.manual_review',
      ));
    } else if (urlSchemes.status == FieldStatus.wrongType ||
        urlSchemes.status == FieldStatus.failed) {
      // 读不出来就说出来 —— 不能让「读不到」长得像「没注册」。
      limitations.add(AnalysisNote(
        'ios.url_schemes.unreadable',
        'CFBundleURLTypes could not be read '
            '(${urlSchemes.diagnostic ?? urlSchemes.status.name}): the '
            'registered URL schemes are not covered.',
        {'reason': urlSchemes.diagnostic ?? urlSchemes.status.name},
      ));
    }

    // ---- 嵌套 bundle 的用途说明 ----
    //
    // 主应用的用途说明在上面已逐条记过。这里补上**每个嵌套 bundle 自己**的
    // 用途说明 —— App Extension 常常正是处理照片与 OCR 的地方，而主应用的
    // Info.plist 里可能一条相册用途都没有。只看主应用，「扩展声明了相册访问」
    // 这件事就完全看不见。
    //
    // 每条 finding 的 `location` 都指向**那个 bundle 的** Info.plist，
    // 主应用的结论不会被嵌套 bundle 污染（ruleId 也刻意与主应用不同）。
    var nestedDescriptionCount = 0;
    final nestedWithoutDescriptions = <String>[];
    for (final nested in nestedExecutables) {
      final descriptions = nested.usageDescriptions;
      if (descriptions == null) {
        // 没读到 ≠ 没有：如实记下来，不让覆盖率虚高。
        nestedWithoutDescriptions.add(nested.bundlePath);
        continue;
      }
      nestedDescriptionCount += descriptions.length;
      for (final entry in descriptions.entries) {
        findings.add(SecurityFinding(
          ruleId: 'IOS-NESTED-USAGE-DESCRIPTION',
          platform: SecurityPlatform.ios,
          category: _categoryForKey(entry.key),
          severity: SecuritySeverity.info,
          confidence: SecurityConfidence.confirmed,
          finding: 'Nested bundle ${nested.bundlePath} declares ${entry.key} '
              '(a usage description is provided).',
          messageCode: 'ios.nested_usage_description',
          messageArgs: {
            'bundle': nested.bundlePath,
            'key': entry.key,
          },
          evidence: [
            SecurityEvidence(
              source: SecurityEvidenceSource.infoPlist,
              location: '${nested.bundlePath}/Info.plist / ${entry.key}',
              detail: entry.value.isEmpty ? '(value is empty)' : entry.value,
            ),
          ],
          recommendation: 'Cross-check against the APIs actually used: see '
              'the corresponding API clue entries in this report.',
          recommendationCode: 'ios.usage_description.cross_check',
        ));
      }
    }
    if (nestedWithoutDescriptions.isNotEmpty) {
      limitations.add(AnalysisNote(
        'ios.nested_plist.missing',
        'The Info.plist of ${nestedWithoutDescriptions.length} nested '
            'bundle(s) could not be read, so their usage descriptions are '
            'not covered.',
        {'count': nestedWithoutDescriptions.length},
      ));
    }

    // ---- Mach-O 符号线索（主可执行文件 + 嵌套 bundle）----
    //
    // 阶段 5b：不再只扫主应用。App Extension 里的代码同样是这个应用的一部分，
    // 而且扩展常常**正是**处理照片与 OCR 的地方。
    final mainPath = executablePath ?? 'main executable';
    final targets =
        <({String path, String bundlePath, Uint8List? bytes, String? failure})>[
      (
        path: mainPath,
        bundlePath: infoPlist.bundle.path,
        bytes: executableBytes,
        failure: (executableBytes == null || executableBytes.isEmpty)
            ? 'entry missing or empty'
            : null,
      ),
      for (final nested in nestedExecutables)
        (
          path: nested.path.isEmpty ? nested.bundlePath : nested.path,
          bundlePath: nested.bundlePath,
          bytes: nested.bytes,
          failure: nested.failure,
        ),
    ];

    // 覆盖率**分母**：主可执行文件 + 容器里含代码的嵌套 bundle 总数。
    //
    // 不能直接用 `targets.length`：那只是「传进来准备扫的」，调用方受数量
    // 上限截断时会比真实总数少。实测 `sun_signed.ipa` 有 27 个含代码的嵌套
    // bundle，只解析了 24 个，旧口径却显示 `25/25 已覆盖` —— 与上一轮修掉的
    // Android 原生库「266 个只扫 24 个却写 24/24」是同一个 bug。
    //
    // 取 `max` 而不是直接用参数：手工构造或旧调用方传 0 / 不传时，
    // 分母至少不能小于实际传进来的个数。
    final nestedDenominator = (nestedBundleTotal == null ||
            nestedBundleTotal < nestedExecutables.length)
        ? nestedExecutables.length
        : nestedBundleTotal;
    final executablesLimit = 1 + nestedDenominator;
    // 有 bundle 被数量上限挡在门外：它们**连打开都没打开**。
    final unparsedNested = nestedDenominator - nestedExecutables.length;

    final clues = <String, _MachOClue>{};
    final byMarker = <String, List<String>>{};
    final sourcesByMarker = <String, Set<String>>{};
    final scannedPaths = <String>[];
    final unscanned = <String>[];
    // 静态提取的网络端点。与 Android 侧共用 `NetworkEndpoints` —— 两边各写
    // 一份 TLD 规则必然漂移。此前 iOS 从不构造 `NetworkFacts`，报告的
    // 「网络」一节在 iOS 上**永远是空的**，而「数据发到哪」正是用户最想知道的。
    final domainSet = <String>{};
    final ipSet = <String>{};
    final networkClues = <NetworkClue>[];
    final deobfuscator = NetworkDeobfuscator();
    // 主动请求权限的证据：API 名 → 命中的选择子（含冒号的原样）。
    final requestedByApi = <String, Set<String>>{};
    final requestSources = <String, Set<String>>{};
    // 有没有任何一个可执行文件真的读到了 `__objc_methname`。
    var methnameReadable = false;
    // 结构化引用表（`__objc_selrefs` / `__objc_classrefs`）。
    final referencedClasses = <String>{};
    final referencedSelectors = <String>{};
    var tablePointers = 0;
    var tableSkipped = 0;
    String? tableFailure;
    var scanned = 0;
    // 参与扫描的可执行文件**总字节数**（未被预算截断的那个数）。
    // 用它当 `ios.macho.strings` 的 limit，读者才看得出「扫了 64 MiB 里的
    // 多少」；此前这一格只有 covered、没有 limit，比例无从计算。
    var attempted = 0;
    var truncated = false;
    // 超出单文件预算的可执行文件**个数**。`truncated` 只回答「有没有」，
    // 而规则 F 的否定结论要写出「几个超预算 / 几个没读到」。
    var overBudgetCount = 0;
    // FairPlay 加密证据：主可执行文件的 cryptid，以及所有**实际解析到**
    // 且仍被加密的可执行文件。与 Android 的「DEX 加密 / 截断」同一条纪律：
    // 密文里的字符串扫描看不到明文，否定结论必须降级。
    int? mainCryptId;
    final encryptedPaths = <String>[];

    // 「盗 U」信号：在下面那次字符串遍历里顺带收集，不额外解码一遍。
    final cryptoSignals = IosCryptoSignals();
    // 中文 / Unicode 话术线索：同样挂在这几次遍历上，不另开一次读文件。
    final phraseSignals = IosUnicodePhraseSignals();

    onStage?.call('pre-strings:done');
    for (final target in targets) {
      onStage?.call('strings:${target.path}:begin');
      final bytes = target.bytes;
      if (bytes == null || bytes.isEmpty) {
        // **只放路径，不带原因。** 原因（`bytes not retained (nested budget
        // of 32 MiB reached)` 这类）是英文，而这句话会原样进中文界面 ——
        // 实测用户看到的就是「Payload/…/App（bytes not retained (nested
        // budget of 32 MiB reached)）」，一半中文一半英文。
        //
        // 原因没有丢：`IosNestedBinary.failure` / `bytesFailure` 在详情页的
        // 嵌套清单与解析诊断里都能看到。
        unscanned.add(target.path);
        continue;
      }
      scannedPaths.add(target.path);

      if (bytes.length > budgetBytes) {
        truncated = true;
        overBudgetCount++;
        limitations.add(AnalysisNote(
          'ios.executable.over_budget',
          '${target.path} is ${bytes.length} bytes, over the '
              '$budgetBytes-byte scan budget: only the first '
              '$budgetBytes bytes were scanned, and the uncovered '
              'part may contain clues that were not found.',
          {
            'path': target.path,
            'bytes': bytes.length,
            'limit': budgetBytes,
          },
        ));
      }
      final limit = bytes.length < budgetBytes ? bytes.length : budgetBytes;
      scanned += limit;
      attempted += bytes.length;

      // Mach-O 只解析一次：引用表与选择子表都要用。
      final macho = MachOParser.parse(bytes);
      onStage?.call('strings:${target.path}:macho-parsed');

      // FairPlay：同一个 Mach-O 解析结果里顺手记录 cryptid，不重复解析。
      // 主可执行文件单独记 `mainCryptId`，用来区分「主应用加密」与
      // 「只有某个嵌套扩展/框架加密」—— 两者对静态否定结论的影响不同。
      if (target.path == mainPath) {
        mainCryptId = macho.primary?.encryption?.cryptId;
      }
      if (macho.images.any((image) => image.isEncrypted)) {
        encryptedPaths.add(target.path);
      }

      // 引用表：`__objc_classrefs` / `__objc_selrefs` 的槽位解出来的类名
      // 与选择子名。这是 iOS 侧的「结构化引用」一级，比裸字符串强。
      final tables = macho.images.isEmpty
          ? const IosReferenceTables(failure: 'no Mach-O image')
          : IosReferenceTables.resolve(
              bytes,
              macho.images.first,
              onStage: (stage) =>
                  onStage?.call('strings:${target.path}:$stage'),
            );
      if (tables.failure != null) {
        tableFailure ??= tables.failure;
      } else {
        referencedClasses.addAll(tables.classes);
        referencedSelectors.addAll(tables.selectors);
        tablePointers += tables.decodedPointers;
        tableSkipped += tables.skippedPointers;
      }

      onStage?.call('strings:${target.path}:tables-added');
      // 选择子表：按节取，而不是在整文件里搜。
      final methname = macho.sectionBytes(
        bytes,
        segment: '__TEXT',
        section: '__objc_methname',
      );
      if (methname != null && methname.isNotEmpty) {
        methnameReadable = true;
        final selectorLimit = methname.length < maxMethnameBytes
            ? methname.length
            : maxMethnameBytes;
        final selectors = AsciiStrings.extract(
          methname,
          limit: selectorLimit,
          minLength: 3,
        );
        for (final selector in selectors) {
          for (final (api, prefix) in _permissionRequestSelectors) {
            if (!selector.startsWith(prefix)) continue;
            (requestedByApi[api] ??= <String>{}).add(selector);
            (requestSources[api] ??= <String>{}).add(target.path);
          }
        }
      }

      onStage?.call('strings:${target.path}:methname-done');
      void consume(String str, {bool unicode = false}) {
        NetworkEndpoints.collect(
          str,
          domainSet,
          ipSet,
          clues: networkClues,
          sourcePath: target.path,
        );
        deobfuscator.collect(str, sourcePath: target.path);
        // 「盗 U」信号复用这一次遍历：钱包框架 / 助记词 / 剪贴板 / 链上地址。
        cryptoSignals.collect(str, target.path);
        // 中文话术必须赶在 `_markerPattern` 早退之前收 —— 那张 21 条标记表
        // 全是 ASCII 类名，含中文的串一条也过不了那个 if。
        phraseSignals.collect(str, target.path, unicode: unicode);
        // 直接逐条 contains：合并正则在真实主二进制上会让 16 万条串的
        // 扫描出现一个很大的瞬时峰值；21 次 contains 更稳定。
        for (final (id, _, literal) in _markers) {
          if (!str.contains(literal)) continue;
          // 只要少量样例做证据；此前把每个命中串都存进 list，主二进制
          // 上会 retain 几万条字符串，是 ASCII 扫描峰值的主要来源。
          final bucket = byMarker[id] ??= <String>[];
          if (bucket.length < _Budget.maxSamplesPerMarker) bucket.add(str);
          (sourcesByMarker[id] ??= <String>{}).add(target.path);
        }
      }

      for (final str in AsciiStrings.extract(
        bytes,
        limit: limit,
        minLength: _Budget.minStringLength,
      )) {
        consume(str);
      }
      onStage?.call('strings:${target.path}:ascii-done');
      // Unicode 扫描只走字符串节：真实 Mach-O 的 __cstring / __ustring
      // 通常只有几 MB，而整文件扫 34 MB 会多花数秒。
      // 没有 Mach-O 的合成输入（测试/降级）退回整文件，保持原有行为。
      final cstring = macho.sectionBytes(
        bytes,
        segment: '__TEXT',
        section: '__cstring',
      );
      final ustring = macho.sectionBytes(
        bytes,
        segment: '__TEXT',
        section: '__ustring',
      );
      if (macho.images.isNotEmpty) {
        if (cstring != null && cstring.isNotEmpty) {
          for (final str in Utf8Strings.extract(
            cstring,
            limit: cstring.length,
            minLength: 2,
            minCjkChars: 2,
          )) {
            phraseSignals.collect(str, target.path, unicode: true);
          }
        }
        onStage?.call('strings:${target.path}:cstring-done');
        if (ustring != null && ustring.isNotEmpty) {
          final ustringLimit = ustring.length > _Budget.maxUstringBytes
              ? _Budget.maxUstringBytes
              : ustring.length;
          if (ustringLimit < ustring.length) phraseSignals.noteTruncation();
          for (final str in Utf16Strings.extractAll(
            ustring,
            limit: ustringLimit,
            minLength: 2,
          )) {
            cryptoSignals.collect(str, target.path);
            phraseSignals.collect(str, target.path, unicode: true);
          }
        }
        onStage?.call('strings:${target.path}:ustring-done');
      } else {
        // 非 Mach-O 输入（测试 / 降级）：保留整文件扫描。
        for (final str in Utf16Strings.extract(
          bytes,
          limit: limit,
          minLength: 4,
          requireWide: true,
        )) {
          phraseSignals.collect(str, target.path, unicode: true);
        }
        for (final str in Utf8Strings.extract(
          bytes,
          limit: limit,
          minLength: 2,
          minCjkChars: 2,
        )) {
          phraseSignals.collect(str, target.path, unicode: true);
        }
      }
    }

    onStage?.call('strings:done');
    // 预算截断同样适用于上面三遍 Unicode 扫描；「没找到」不能读成「没有」。
    if (truncated) phraseSignals.noteTruncation();

    findings.addAll(buildIosCryptoFindings(cryptoSignals));
    // 动态库的**逐文件**能力画像。上面的 cryptoSignals 是包级聚合，只知道
    // 「哪个文件出现过某个字面量」；而用户真正要问的是「这个注入的 dylib
    // 自己能不能读剪贴板、能不能联网、有没有写死地址」。按文件归因后才能
    // 把证据钉到 `qbkstregiv.dylib` 这一层，而不是笼统地说「包里出现了」。
    final dylibProfiles = <IosDylibProfile>[];
    for (final nested in nestedExecutables) {
      final isDylib = nested.kind == IosBundleKind.dylib ||
          nested.path.toLowerCase().endsWith('.dylib');
      if (!isDylib) continue;
      final bytes = nested.bytes;
      // 没保留字节的情况由「未扫描」的覆盖率与诊断说明，不在这里猜能力。
      if (bytes == null || bytes.isEmpty) continue;
      dylibProfiles.add(
        IosDylibScanner.scan(path: nested.path, bytes: bytes),
      );
    }
    findings.addAll(IosDylibScanner.findings(dylibProfiles));
    findings.addAll(buildIosUnicodePhraseFindings(phraseSignals));
    if (stringsFiles.isNotEmpty) {
      findings.addAll(buildIosStringsUnicodePhraseFindings(
        scanIosStringsFiles(stringsFiles),
      ));
    }

    onStage?.call('native:symbols:done');
    // 越狱 / 内核漏洞利用组件：只按组件名识别，与内容分析无关。
    findings.addAll(IosJailbreakAudit.audit(
      executablePaths: [
        if (executablePath != null) executablePath,
        for (final nested in nestedExecutables) nested.path,
      ],
      executableBytes: executableBytes,
    ));

    // 重打包 / 注入：只看布局，不看内容。
    final layoutFacts = layout;
    if (layoutFacts != null) {
      findings.addAll(IosRepackagingAudit.audit(layout: layoutFacts));
    }

    for (final (id, description, literal) in _markers) {
      final samples = byMarker[id];
      if (samples == null || samples.isEmpty) continue;
      clues[id] = _MachOClue(
        id,
        description,
        literal,
        samples.toSet().take(_Budget.maxSamplesPerMarker).toList(),
        sources: (sourcesByMarker[id] ?? const <String>{}).toList()..sort(),
      ).withClassReference(referencedClasses.contains(literal));
    }

    // ---- 调用点归属 ----
    //
    // 这一层是 iOS 侧**最接近「调用点」**的证据：`__objc_selrefs` 里的选择子
    // 被 `ADRP+ADD/LDR` 引用了几次、落在哪个函数里。比「字符串出现在二进制里」
    // 强一档，但仍然不等于「被调用」—— 取地址 ≠ 调用。
    onStage?.call('call-sites:begin');
    var callSiteAttributed = 0;
    var callSiteTotal = 0;
    var callSiteTruncated = false;
    String? callSiteFailure;
    final selectorCallSites = <String, IosSelectorCallSite>{};
    for (final target in targets) {
      onStage?.call('strings:${target.path}:begin');
      final bytes = target.bytes;
      if (bytes == null || bytes.isEmpty) continue;
      final parsed = MachOParser.parse(bytes);
      if (parsed.images.isEmpty) continue;
      // 两张表都扫：选择子表回答「这个 API 在哪个函数里被引用」，
      // 类引用表回答「这个类在哪个函数里被用到」—— 后者才是安全规则
      // 的线索（`AVCaptureDevice`、`CNContactStore`）需要的那一层。
      final reports = [
        IosCallSiteScanner.scan(bytes, parsed.images.first),
        IosCallSiteScanner.scan(
          bytes,
          parsed.images.first,
          refsSection: IosCallSiteScanner.classRefsSection,
          namesSection: IosCallSiteScanner.classNamesSection,
        ),
      ];
      var anyOk = false;
      for (final report in reports) {
        if (!report.ok) {
          callSiteFailure ??= report.failure;
          continue;
        }
        anyOk = true;
        callSiteAttributed += report.attributedCallSites;
        callSiteTotal += report.totalReferences;
        callSiteTruncated = callSiteTruncated || report.truncated;
        for (final entry in report.bySelector.entries) {
          final existing = selectorCallSites[entry.key];
          selectorCallSites[entry.key] = existing == null
              ? entry.value
              : IosSelectorCallSite(
                  selector: entry.key,
                  callSites: existing.callSites + entry.value.callSites,
                  functions: {...existing.functions, ...entry.value.functions},
                  samples: [
                    ...existing.samples,
                    ...entry.value.samples,
                  ].take(IosCallSiteScanner.maxSamplesPerSelector).toList(),
                );
        }
      }
      if (!anyOk) continue;
    }

    // 把调用点挂到对应的线索上（按选择子名精确匹配）。
    for (final clue in clues.values) {
      final hit = selectorCallSites[clue.literal];
      if (hit != null) clue.callSites = hit;
    }

    // ---- 覆盖范围：按可执行文件统计 ----
    //
    // 审计报告明确要求覆盖率本身进报告：「本次覆盖了 N 个可执行文件中的 M 个」。
    // 只报覆盖到的、不报没覆盖的，等于让读者以为结论是完整的。
    if (scannedPaths.isEmpty) {
      limitations.add(AnalysisNote(
        'ios.executable.none_readable',
        'No Mach-O executable content could be read: API usage clues cannot '
            'be checked. The usage-description and privacy-manifest '
            'conclusions are unaffected, but this is not a complete '
            'analysis.',
      ));
    } else {
      // 分母是**包里一共有的**可执行文件数，不是「传进来准备扫的」。
      // 截断掉的那些 bundle 连打开都没打开，不能因为没进这个列表就消失。
      final uncoveredTotal = unscanned.length + unparsedNested;
      // 被 FairPlay 加密的也算「打开了但没看到明文」：不能因为文件可读就
      // 说“每个可执行文件都覆盖了”。与 `ios.encryption` 覆盖维度互相印证。
      final encryptedTotal = encryptedPaths.length;
      findings.add(SecurityFinding(
        ruleId: 'IOS-SCAN-COVERAGE',
        platform: SecurityPlatform.ios,
        isMeta: true,
        category: SecurityCategory.other,
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.confirmed,
        finding: encryptedTotal > 0
            ? 'API usage clue scanning opened ${scannedPaths.length} of '
                '$executablesLimit executables, $scanned bytes in total, but '
                '$encryptedTotal executable(s) are FairPlay-encrypted: their '
                'strings and selectors are ciphertext, so those contents are '
                'not meaningfully covered.'
            : uncoveredTotal == 0
                ? 'API usage clue scanning covered ${scannedPaths.length} of '
                    '$executablesLimit executables, $scanned bytes in total. '
                    'Every executable was covered.'
                : 'API usage clue scanning covered ${scannedPaths.length} of '
                    '$executablesLimit executables, $scanned bytes in total. '
                    'Executables not covered: $uncoveredTotal.',
        messageCode: encryptedTotal > 0
            ? 'ios.scan_coverage_encrypted'
            : (uncoveredTotal == 0
                ? 'ios.scan_coverage'
                : 'ios.scan_coverage_gap'),
        messageArgs: {
          'total': executablesLimit,
          'scanned': scannedPaths.length,
          'bytes': scanned,
          if (uncoveredTotal > 0) 'uncovered': uncoveredTotal,
          if (encryptedTotal > 0) 'encrypted': encryptedTotal,
        },
        evidence: [
          for (final path in scannedPaths)
            SecurityEvidence(
              source: SecurityEvidenceSource.machoSymbol,
              location: path,
              detail: encryptedPaths.contains(path)
                  ? 'scanned (FairPlay ciphertext; plaintext not visible)'
                  : 'scanned',
            ),
          for (final entry in unscanned)
            SecurityEvidence(
              source: SecurityEvidenceSource.machoSymbol,
              location: entry,
              detail: 'NOT scanned',
            ),
        ],
        limitation: 'The scan extracts printable ASCII, UTF-8 Unicode and '
            'UTF-16 (LE/BE) strings: system framework symbols in the dyld '
            'shared cache, Swift small-string constants, .strings / '
            'localization resources and encrypted/hardened sections are all '
            'missed.',
        limitationCode: 'ios.scan_coverage.limitation',
        recommendation: 'For a more complete conclusion, manually inspect '
            'the executables that were not covered.',
        recommendationCode: 'ios.scan_coverage.manual_review',
      ));
      if (unscanned.isNotEmpty) {
        limitations.add(AnalysisNote(
          'ios.executable.unscanned',
          '${unscanned.length} executable(s) were not scanned '
              '(${[
            ...unscanned.take(4),
            if (unscanned.length > 4) '…',
          ].join(', ')}): "no clues found" on these files means "not looked '
              'at", not "none".',
          {
            'count': unscanned.length,
            'names': [
              ...unscanned.take(4),
              if (unscanned.length > 4) '…',
            ],
          },
        ));
      }
      limitations.add(AnalysisNote(
        'ios.macho.scan_summary',
        'The Mach-O scan covered $scanned bytes in total and extracted '
            'printable ASCII, UTF-8 Unicode and UTF-16 (LE/BE) strings: '
            'symbols in the dyld shared cache, Swift small-string constants '
            'and .strings / localization resources are outside the coverage.',
        {'bytes': scanned},
      ));
    }

    // 被数量上限挡在门外的嵌套 bundle：**它们连解析都没做**。
    //
    // 这一条必须独立成文：`ios.executable.unscanned` 说的是「传进来了但没字节」，
    // 而这里是「根本没传进来」。上一轮修掉 Android 原生库的同类问题时用过同一
    // 句判词 —— 「没进列表」不等于「不存在」。
    if (unparsedNested > 0) {
      limitations.add(AnalysisNote(
        'ios.executables.truncated',
        '$unparsedNested nested bundle(s) were not parsed at all (of '
            '$nestedDenominator bundles that contain code), so their '
            'executables were neither scanned for API clues nor counted in the '
            'coverage figures above.',
        {'count': unparsedNested, 'total': nestedDenominator},
      ));
    }

    // ---- 主动请求权限（选择子表）----
    //
    // 与「声明了用途说明」是两件事：用途说明是上架材料，选择子说明代码里
    // 真的会去申请。这是本审计里**唯一**一处不靠字符串扫描得出的结论。
    if (requestedByApi.isNotEmpty) {
      final apis = requestedByApi.keys.toList()..sort();
      findings.add(SecurityFinding(
        ruleId: 'IOS-PERMISSION-REQUEST',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.other,
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.independentCapability,
        finding: 'The binary actively requests ${apis.length} system '
            'permission(s): ${apis.join(', ')}. The evidence is the '
            '**selector table** (`__TEXT,__objc_methname`), so this is code '
            'that will ask the user — stronger than a usage description in '
            'Info.plist, which only says the app is allowed to ask.',
        messageCode: 'ios.permission_request',
        messageArgs: {'count': apis.length, 'apis': apis},
        evidence: [
          for (final entry in requestedByApi.entries)
            SecurityEvidence(
              source: SecurityEvidenceSource.machoSymbol,
              location: '__TEXT,__objc_methname',
              detail: '${entry.key}: ${entry.value.join(', ')}'
                  '${_callSiteSuffix(selectorCallSites, entry.value)}',
            ),
        ],
        relationship: 'A selector in `__objc_methname` is referenced by the '
            'binary (typically through `objc_msgSend`). It proves the call '
            'site exists in code, not that it ran during this analysis.',
        limitation: 'Only the selector table is checked. Permission requests '
            'issued from Swift concurrency wrappers, from code loaded at '
            'runtime, or from the dyld shared cache do not appear here.',
        recommendation: 'Check when each request is triggered and whether the '
            'user is told why. A permission the app never uses should not be '
            'requested at all.',
        recommendationCode: 'ios.permission_request.review',
      ));
    } else if (scannedPaths.isNotEmpty && !methnameReadable) {
      // 一个选择子表都没读到：可能被 strip 掉了。**必须说出来** ——
      // 否则「没有权限请求」会被读成结论，而实际是「没看」。
      limitations.add(AnalysisNote(
        'ios.permission_request.no_methname',
        'No executable had a readable `__objc_methname` section, so active '
            'permission requests could not be determined. This is not a '
            'statement that the app requests no permissions.',
      ));
    }

    // ---- 结构化引用表 ----
    //
    // 这是 iOS 侧第一次不靠「整文件搜字符串」下结论：`__objc_classrefs` /
    // `__objc_selrefs` 的槽位解出来的是**代码真的引用过的**类与选择子。
    if (referencedClasses.isNotEmpty || referencedSelectors.isNotEmpty) {
      findings.add(SecurityFinding(
        ruleId: 'IOS-REFERENCE-TABLES',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.other,
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.confirmed,
        finding: 'Decoded ${referencedClasses.length} class reference(s) and '
            '${referencedSelectors.length} selector reference(s) from '
            '`__objc_classrefs` / `__objc_selrefs`. These are pointers the '
            'code actually uses, not words that happen to appear in the '
            'binary.',
        messageCode: 'ios.reference_tables',
        messageArgs: {
          'classes': referencedClasses.length,
          'selectors': referencedSelectors.length,
          'skipped': tableSkipped,
        },
        evidence: [
          SecurityEvidence(
            source: SecurityEvidenceSource.machoSymbol,
            location: '__DATA,__objc_classrefs / __objc_selrefs',
            detail: '$tablePointers pointer(s) decoded, '
                '$tableSkipped skipped (bind slots or non-string targets)',
          ),
        ],
        limitation: 'Only the main slice of each executable is decoded. '
            'Pointers in ARM64E binaries (PAC-authenticated formats) are not '
            'resolved — a wrong decode would look plausible but be garbage, '
            'so it is reported as unsupported instead.',
        limitationCode: 'ios.reference_tables.limitation',
        recommendation: 'No action needed: this entry exists so that other '
            'findings can say "the code references this class" instead of '
            '"the string appears somewhere".',
        recommendationCode: 'ios.reference_tables.no_action',
      ));
    } else if (tableFailure != null && scannedPaths.isNotEmpty) {
      // 解不出来要**说出来**：否则「没有类引用」会被读成结论。
      limitations.add(AnalysisNote(
        'ios.reference_tables.unsupported',
        'Class / selector reference tables could not be decoded '
            '($tableFailure), so "the code references this class" cannot be '
            'distinguished from "the string appears somewhere".',
        {'reason': tableFailure},
      ));
    }

    final hasPhotoLibrary = clues.containsKey('photo-full-library') ||
        clues.containsKey('photo-asset');
    // 只认 `PHPickerViewController`；不再把 PhotosUI 框架引用算进来（理由见标记表）。
    final hasPhotoPicker = clues.containsKey('photo-picker');
    final hasCamera = clues.containsKey('camera');
    final hasOcr =
        clues.containsKey('ocr') || clues.containsKey('ocr-image-request');
    final hasUpload = clues.containsKey('network-upload') ||
        clues.containsKey('network-session') ||
        clues.containsKey('network-alamofire') ||
        clues.containsKey('network-afnetworking');
    final hasClipboard = clues.containsKey('clipboard');

    String? usageKeyFor(String prefix) {
      if (!usage.hasValue) return null;
      for (final key in usage.value!.keys) {
        if (key.startsWith(prefix)) return key;
      }
      return null;
    }

    final photoUsageKey = usageKeyFor('NSPhotoLibrary');
    final cameraUsageKey = usageKeyFor('NSCamera');

    // ---- 照片：完整库 vs 用户主动选择，两条路必须分开 ----
    if (hasPhotoPicker) {
      findings.add(SecurityFinding(
        ruleId: 'IOS-PHOTO-PICKER',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.photoAccess,
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.suspected,
        finding: 'Found system photo picker clues (PHPickerViewController / '
            'PhotosUI): the path where the user picks photos does not require '
            'full photo library authorization, which is a different access '
            'method from using PhotoKit directly.',
        messageCode: 'ios.photo_picker',
        evidence: _clueEvidence(clues, const ['photo-picker']),
        recommendation: 'Confirm the actual input path: whether the user '
            'picks photos one by one, or whether full library access also '
            'exists.',
        recommendationCode: 'ios.photo_picker.confirm_input_path',
      ));
    }

    if (hasPhotoLibrary) {
      final missingUsage = photoUsageKey == null;
      findings.add(SecurityFinding(
        ruleId:
            missingUsage ? 'IOS-PHOTO-LIBRARY-NO-USAGE' : 'IOS-PHOTO-LIBRARY',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.photoAccess,
        severity: missingUsage ? SecuritySeverity.p2 : SecuritySeverity.p3,
        confidence: SecurityConfidence.suspected,
        finding: missingUsage
            ? 'Found full photo library access API clues (PhotoKit), but no '
                'NSPhotoLibraryUsageDescription in Info.plist: the usage '
                'description is missing, so the system will refuse access at '
                'runtime — and the source of the access is worth confirming '
                'manually.'
            : 'Found full photo library access API clues (PhotoKit), and '
                'Info.plist provides an NSPhotoLibraryUsageDescription.',
        messageCode:
            missingUsage ? 'ios.photo_library_no_usage' : 'ios.photo_library',
        evidence: [
          ..._clueEvidence(clues, const [
            'photo-full-library',
            'photo-asset',
          ]),
          if (missingUsage)
            SecurityEvidence(
              source: SecurityEvidenceSource.infoPlist,
              location: '${infoPlist.bundle.path}/Info.plist',
              detail: 'NSPhotoLibraryUsageDescription not found',
            ),
        ],
        limitation: 'The presence of an API symbol does not mean it is '
            'called at runtime; the symbol may also come from an unused '
            'framework reference.',
        limitationCode: 'ios.photo_library.limitation',
        recommendation: missingUsage
            ? 'Manually check the call sites and the build configuration; add '
                'a usage description as Apple requires, or remove the '
                'capability.'
            : 'Confirm the actual purpose of the photos and how the user '
                'authorises them in the recognition/upload pipeline.',
        recommendationCode: missingUsage
            ? 'ios.photo_library_no_usage.add_usage'
            : 'ios.photo_library.review',
      ));
    }

    if (hasCamera) {
      final missingUsage = cameraUsageKey == null;
      findings.add(SecurityFinding(
        ruleId: missingUsage ? 'IOS-CAMERA-NO-USAGE' : 'IOS-CAMERA',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.photoAccess,
        severity: missingUsage ? SecuritySeverity.p2 : SecuritySeverity.p3,
        confidence: SecurityConfidence.suspected,
        finding: missingUsage
            ? 'Found camera API clues, but no NSCameraUsageDescription in '
                'Info.plist.'
            : 'Found camera API clues, and Info.plist provides a camera usage '
                'description.',
        messageCode: missingUsage ? 'ios.camera_no_usage' : 'ios.camera',
        evidence: _clueEvidence(clues, const ['camera']),
        recommendation: missingUsage
            ? 'Manually check the call sites; add a usage description as '
                'Apple requires.'
            : 'Judge whether this is reasonable in the light of the capture, '
                'recognition and upload behaviour.',
        recommendationCode: missingUsage
            ? 'ios.camera_no_usage.add_usage'
            : 'ios.camera.check_purpose',
      ));
    }

    // ---- 通讯录 / 定位 / 麦克风：有 API、没声明 ----
    //
    // 与相册 / 相机同一个方向（运行时崩溃、上架被拒），但共用**一个** ruleId：
    // 这三类是结构完全相同的缺陷，各自一个 id 只会让规则表变长。相册 / 相机
    // 保留历史 id 不动，避免已有报告与测试失效。
    void missingUsageFor({
      required String expectedKey,
      required String usagePrefix,
      required List<String> markerIds,
    }) {
      final present = markerIds.where(clues.containsKey).toList();
      if (present.isEmpty) return;
      // 任何一个「算作有声明」的键存在就放行（定位有三个键）。
      if (usageKeyFor(usagePrefix) != null) return;

      final clue = clues[present.first]!;
      // `{api}` 给**字面量**（能拿去搜代码），英文回退里用说明。
      final api = clue.literal;
      findings.add(SecurityFinding(
        ruleId: 'IOS-USAGE-MISSING-FOR-API',
        platform: SecurityPlatform.ios,
        category: _categoryForKey(expectedKey),
        // P2：与 `IOS-PHOTO-LIBRARY-NO-USAGE` 同一档 —— 缺用途说明时系统会
        // 直接拒绝访问，应用功能坏掉、上架也会被拒。
        severity: SecuritySeverity.p2,
        confidence: SecurityConfidence.suspected,
        finding: 'Found ${clue.description} clues, but Info.plist has no '
            '$expectedKey: '
            'the system will refuse the request at runtime, and the App Store '
            'review will reject the build.',
        messageCode: 'ios.capability_no_usage',
        messageArgs: {'key': expectedKey, 'api': api},
        evidence: [
          ..._clueEvidence(clues, present),
          SecurityEvidence(
            source: SecurityEvidenceSource.infoPlist,
            location: '${infoPlist.bundle.path}/Info.plist',
            detail: '$expectedKey not found',
          ),
        ],
        limitation: 'The presence of an API symbol does not mean it is called '
            'at runtime; the symbol may also come from an unused framework '
            'reference.',
        limitationCode: 'ios.capability_no_usage.limitation',
        recommendation: 'Confirm the call sites and add the usage description '
            'as Apple requires, or remove the capability.',
        recommendationCode: 'ios.capability_no_usage.add_usage',
      ));
    }

    missingUsageFor(
      expectedKey: 'NSContactsUsageDescription',
      usagePrefix: 'NSContacts',
      markerIds: const ['contacts', 'contacts-legacy'],
    );
    missingUsageFor(
      expectedKey: 'NSLocationWhenInUseUsageDescription',
      usagePrefix: 'NSLocation',
      markerIds: const ['location'],
    );
    missingUsageFor(
      expectedKey: 'NSMicrophoneUsageDescription',
      usagePrefix: 'NSMicrophone',
      markerIds: const ['microphone', 'microphone-engine'],
    );

    // ---- 反方向：声明了用途说明，却没有对应的 API 线索 ----
    //
    // 上面两条是「有实现、没声明」（会崩、会被拒）。这里是它的镜像：
    // **声明了、但扫描范围内找不到实现**。常见原因是这段声明是从模板/示例
    // 复制来的，实际并不使用 —— 过度声明本身就是隐私问题（用户会以为
    // 这个应用在读相册）。
    //
    // **只在确实扫到可执行文件时才判。** 没读到二进制时「没有符号」只说明
    // 我们没看到，不说明应用没用 —— 那是覆盖不足，不是矛盾。
    // 这条规则的判据是**缺失**（没找到线索），所以对「我们没看到」特别敏感。
    // 两个必须排除的情况：
    //
    // 1. **一个字节都没读到** —— 那是覆盖不足，不是矛盾。
    // 2. **扫描被预算截断**（`budgetBytes`）—— 线索可能在截断之后。
    //    实测：`sun_signed.ipa` 的主可执行文件 45 MB，只扫前 16 MB，而
    //    `AVCapture` 出现在 16 MB 之后 —— 不排除截断就会误报「声明了相机
    //    但没有实现」。
    //
    // 注意只数**真的拿到字节**的嵌套条目：生产路径会把读失败的也传进来
    // （`bytes == null`），把它们算成「扫过」同样会误报。
    final scannedNested =
        nestedExecutables.where((e) => e.bytes != null).length;
    final scannedAnyExecutable = executableBytes != null || scannedNested > 0;
    if (scannedAnyExecutable && !truncated) {
      final scope = _scannedScopeLabel(
        hasMain: executableBytes != null,
        nestedCount: scannedNested,
      );
      void usageWithoutApi(String usagePrefix, List<String> markerIds) {
        final key = usageKeyFor(usagePrefix);
        if (key == null) return;
        // 有任何一个对应线索就**不判** —— 宁可漏报，不可把「用了别的方式」
        // 说成「声明是假的」。
        if (markerIds.any(clues.containsKey)) return;

        findings.add(SecurityFinding(
          ruleId: 'IOS-USAGE-WITHOUT-API',
          platform: SecurityPlatform.ios,
          category: _categoryForKey(key),
          // info + unknown：这是「值得看一眼」，不是「有问题」。
          severity: SecuritySeverity.info,
          confidence: SecurityConfidence.unknown,
          finding: 'Info.plist declares $key, but no matching API clue was '
              'found in the scanned executables ($scope). The '
              'declaration may come from a template, or the feature may be '
              'implemented in a way that leaves no scannable symbol.',
          messageCode: 'ios.usage_without_api',
          messageArgs: {'key': key, 'scope': scope},
          evidence: [
            SecurityEvidence(
              source: SecurityEvidenceSource.infoPlist,
              location: '${infoPlist.bundle.path}/Info.plist / $key',
              detail: usage.value?[key] ?? '(usage description present)',
            ),
            SecurityEvidence(
              source: SecurityEvidenceSource.machoSymbol,
              location: executablePath ?? '${infoPlist.bundle.path}/<main>',
              detail: 'no clue matched: ${markerIds.join(', ')}',
            ),
          ],
          relationship: 'The declaration and the absence of a symbol are '
              'both facts; the conclusion "this permission is unused" is '
              '**not** established.',
          relationshipCode: 'ios.usage_without_api.relationship',
          limitation: 'Out-of-process pickers (PHPickerViewController), '
              'SwiftUI wrappers (PhotosPicker) and dynamically loaded code '
              'do not necessarily leave a scannable symbol, so a missing '
              'clue does not prove the feature is absent.',
          limitationCode: 'ios.usage_without_api.limitation',
          recommendation: 'Confirm whether this declaration is actually used. '
              'If it is not, remove it: over-declaring a permission is itself '
              'a privacy problem and it makes the App Store privacy label '
              'inaccurate.',
          recommendationCode: 'ios.usage_without_api.review',
        ));
      }

      usageWithoutApi(
        'NSPhotoLibrary',
        const [
          'photo-full-library',
          'photo-asset',
          'photo-picker',
          'photos-ui',
        ],
      );
      usageWithoutApi('NSCamera', const ['camera']);
      usageWithoutApi(
        'NSContacts',
        const ['contacts', 'contacts-legacy'],
      );
      usageWithoutApi('NSLocation', const ['location']);
      // 麦克风的**反向**检查要把 `camera` 也算进去：`AVCaptureSession` 配上
      // 音频输入同样能录音，而它留的符号就是 `AVCapture`。不认这一条的话，
      // 一个用 AVCapture 录音的应用会被误报成「声明了麦克风却没实现」——
      // 实测 `sun_signed.ipa` 正是这种情况。
      usageWithoutApi(
        'NSMicrophone',
        const ['microphone', 'microphone-engine', 'camera'],
      );
    }

    // ---- iOS 规则 A：完整照片库访问 + 未见更克制的输入路径 ----
    //
    // 与 Android 规则 A 同构（「广泛访问 + 未见明显业务用途」）。iOS 上的
    // 「更克制的路径」就是系统照片选择器：Apple 明确它**不需要**完整相册
    // 授权。因此「只有 PhotoKit、没有 PHPicker」才是值得复核的那一种。
    if (hasPhotoLibrary && !hasPhotoPicker) {
      findings.add(SecurityFinding(
        ruleId: 'IOS-RULE-A',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.photoAccess,
        severity: SecuritySeverity.p2,
        confidence: SecurityConfidence.suspected,
        finding: 'Found full photo library access (PhotoKit) clues, but no '
            'system photo picker (PHPickerViewController / PhotosUI) path, '
            'which would be the more restrained alternative. Listed as a '
            'medium-risk candidate for manual review — requesting full '
            'library access is not necessarily unreasonable (gallery '
            'management apps genuinely need it), but it is worth confirming '
            'whether a lower-privilege alternative exists.',
        messageCode: 'ios.rule_a',
        evidence: _clueEvidence(clues, const [
          'photo-full-library',
          'photo-asset',
        ]),
        relationship: '"The picker path is missing" is a **static '
            'inference**: the picker may also be used through the SwiftUI '
            '`PhotosPicker` or loaded dynamically, and those do not '
            'necessarily leave a scannable symbol.',
        relationshipCode: 'ios.rule_a.relationship',
        limitation: 'The presence of a symbol does not mean it is called at '
            'runtime, and the absence of a symbol does not mean the feature '
            'is missing (dynamic loading, reflection, SwiftUI wrappers).',
        limitationCode: 'ios.rule_a.limitation',
        recommendation: 'Manual review: can the system photo picker replace '
            'full library access? This item is a candidate for review, not a '
            'malicious verdict.',
        recommendationCode: 'ios.rule_a.manual_review',
      ));
    }

    // ---- OCR ----
    if (hasOcr) {
      findings.add(SecurityFinding(
        ruleId: 'IOS-OCR-CAPABILITY',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.ocrImage,
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.independentCapability,
        finding: 'Image text recognition capability found: the Vision '
            'framework text recognition API. This only reports a capability; '
            'it is not a malicious verdict.',
        messageCode: 'ios.ocr_capability',
        evidence: _clueEvidence(clues, const ['ocr', 'ocr-image-request']),
        recommendation: 'Confirm the source of the input (user-provided / '
            'photo library) and where the result goes.',
        recommendationCode: 'ios.ocr_capability.confirm_input_and_sink',
      ));
    }

    // ---- 上传能力（与 Android 的 ANDROID-UPLOAD-API 对称）----
    //
    // **只认上传专用的线索**（`multipart/form-data`），不把 `NSURLSession`
    // 算进来：后者几乎每个应用都有，按「具备上传能力」报等于给所有包加一条
    // 恒亮的记录。Android 侧也是把「上传线索」与「网络客户端」分成两条规则。
    if (clues.containsKey('network-upload')) {
      findings.add(SecurityFinding(
        ruleId: 'IOS-UPLOAD-API',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.dataExfiltration,
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.independentCapability,
        finding: 'Upload-related code found: the multipart/form-data '
            'construction used to attach files or binary payloads. This only '
            'proves the upload capability exists; it does not prove sensitive '
            'data was uploaded.',
        messageCode: 'ios.upload_api',
        evidence: _clueEvidence(clues, const ['network-upload']),
        recommendation: 'Confirm what is uploaded and what triggers it. A '
            'multipart body is also how crash reports, log bundles and avatar '
            'uploads are sent, so the capability alone is not a finding.',
        recommendationCode: 'ios.upload_api.confirm_sink',
      ));
    }

    // ---- iOS 规则 B：图像输入 + 文字识别 ----
    //
    // 与 Android 规则 B 同构：两段线索同现，但**没有**证实它们位于同一条
    // 调用路径上。这一步只到「疑似关联」。
    if ((hasPhotoLibrary || hasPhotoPicker || hasCamera) && hasOcr) {
      // 来源用**稳定 id**传给呈现层，本地化名字由呈现层组装 ——
      // 引擎不能产出中文（否则英文界面混中文），也不能自己拼一句话
      // 塞进参数（那等于把没本地化的句子藏进占位符里）。
      final imageSources = [
        if (hasPhotoLibrary) 'photo_library',
        if (hasPhotoPicker) 'photo_picker',
        if (hasCamera) 'camera',
      ];
      findings.add(SecurityFinding(
        ruleId: 'IOS-RULE-B',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.ocrImage,
        severity: SecuritySeverity.p2,
        confidence: SecurityConfidence.suspected,
        finding: 'Both an image input source and text recognition capability '
            'were found: input (${_sourceLabels(imageSources)}) and '
            'recognition (Vision text recognition). This combination may '
            'correspond to a normal feature (document scanning, translation, '
            'business card reading).',
        messageCode: 'ios.rule_b',
        messageArgs: {'sources': imageSources},
        evidence: [
          ..._clueEvidence(clues, const [
            'photo-full-library',
            'photo-asset',
            'photo-picker',
            'camera',
          ]),
          ..._clueEvidence(clues, const ['ocr', 'ocr-image-request']),
        ],
        relationship: 'Image input → text recognition: the two clues '
            'co-occur, but they are not proven to lie on the same call path.',
        relationshipCode: 'ios.rule_b.relationship',
        limitation: 'No disassembly was performed, so it cannot be '
            'determined whether the recognition module actually handles '
            'user-selected images or batch-scanned media files.',
        limitationCode: 'ios.rule_b.limitation',
        recommendation: 'Confirm the recognition input source and how the '
            'user authorises it (whether it goes through the system photo '
            'picker).',
        recommendationCode: 'ios.rule_b.confirm_pipeline',
      ));
    }

    // ---- iOS 规则 C：图像输入 + OCR + 网络 ----
    if ((hasPhotoLibrary || hasPhotoPicker || hasCamera) &&
        hasOcr &&
        hasUpload) {
      findings.add(SecurityFinding(
        ruleId: 'IOS-RULE-C',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.dataExfiltration,
        severity: SecuritySeverity.p1,
        confidence: SecurityConfidence.suspected,
        finding: 'Image input, text recognition and network capability clues '
            'all appear together: a suspected path for sensitive data leaving '
            'the device. This is a high-risk candidate; static analysis could '
            'not prove that recognition results actually reach a network '
            'request.',
        messageCode: 'ios.rule_c',
        evidence: [
          ..._clueEvidence(clues, const [
            'photo-full-library',
            'photo-asset',
            'photo-picker',
            'camera',
          ]),
          ..._clueEvidence(clues, const ['ocr', 'ocr-image-request']),
          ..._clueEvidence(clues, const [
            'network-session',
            'network-upload',
            'network-alamofire',
            'network-afnetworking',
          ]),
        ],
        dataSource: '照片/媒体文件与其中的识别文本',
        dataSink: '网络请求（NSURLSession / 上传）',
        relationship: 'Image input → text recognition → network send: there '
            'is evidence for each of the three stages, but the hop "the '
            'recognition result enters the request body" is not proven.',
        relationshipCode: 'ios.rule_c.relationship',
        limitation: 'No disassembly and no traffic observation; a framework '
            'reference does not mean the code is called.',
        limitationCode: 'ios.rule_c.limitation',
        recommendation: 'Manual review; if necessary, capture and verify '
            'traffic in an isolated environment.',
        recommendationCode: 'ios.rule_c.manual_review',
      ));
    }

    // ---- iOS 规则 G：非图片类敏感来源 + 上传 ----
    //
    // Android 侧早就有 `ANDROID-RULE-G`（通讯录 / 短信 / 录音 → 上传），
    // iOS 侧此前只有 A/B/C/E/F —— 缺的正是这一类。
    //
    // 三个方向的规则各自成立，不要合并：
    //   C：图片 → OCR → 上传（同一条链）
    //   E：后台 + 敏感读取 + 上传（三个条件齐备）
    //   G：通讯录 / 定位 / 麦克风 → 上传（**不需要** OCR，也不需要后台）
    //
    // 分级按来源稀有度：通讯录 / 麦克风 → P2（正常应用里「读这些 + 上传」
    // 并不常见）；定位 → P3（几乎每个应用都有，一律 P2 会让这条规则在
    // 九成应用上出现，读者会学会忽略它）。
    final hasContacts =
        clues.containsKey('contacts') || clues.containsKey('contacts-legacy');
    final hasMicrophone = clues.containsKey('microphone') ||
        clues.containsKey('microphone-engine');
    final hasLocation = clues.containsKey('location');
    final hasBluetooth = clues.containsKey('bluetooth');
    final hasMotion = clues.containsKey('motion');
    // 广告标识符 / ATT：与上传同现时是「数据流向广告侧」的候选。
    final hasTracking =
        clues.containsKey('tracking-id') || clues.containsKey('tracking-auth');
    if (hasUpload &&
        (hasContacts ||
            hasMicrophone ||
            hasLocation ||
            hasBluetooth ||
            hasMotion ||
            hasTracking)) {
      final rareSources = [
        if (hasContacts) 'contacts',
        if (hasMicrophone) 'microphone',
        if (hasBluetooth) 'bluetooth',
        if (hasTracking) 'tracking',
      ];
      final commonSources = [
        if (hasLocation) 'location',
        if (hasMotion) 'motion',
      ];
      final escalated = rareSources.isNotEmpty;
      findings.add(SecurityFinding(
        ruleId: escalated ? 'IOS-RULE-G' : 'IOS-RULE-G-COMMON',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.dataExfiltration,
        severity: escalated ? SecuritySeverity.p2 : SecuritySeverity.p3,
        confidence: SecurityConfidence.suspected,
        finding: 'Sensitive data sources and network upload capability '
            'appear together: ${_sourceLabels([
              ...rareSources,
              ...commonSources
            ])} '
            'on one side, network requests (NSURLSession / upload) on the '
            'other. Both stages have evidence, but it is not shown that the '
            'data actually reaches the request.',
        messageCode: escalated ? 'ios.rule_g' : 'ios.rule_g_common',
        messageArgs: {
          'sources': [...rareSources, ...commonSources],
        },
        evidence: [
          ..._clueEvidence(clues, const [
            'contacts',
            'contacts-legacy',
            'microphone',
            'microphone-engine',
            'location',
            'bluetooth',
            'motion',
            'tracking-id',
            'tracking-auth',
          ]),
          ..._clueEvidence(clues, const [
            'network-session',
            'network-upload',
            'network-alamofire',
            'network-afnetworking',
          ]),
        ],
        limitation: 'This is a co-occurrence observation, not a data flow: '
            'it is not shown that what was read is sent. The specific '
            'request body would need runtime inspection.',
        limitationCode: 'ios.rule_g.limitation',
        recommendation: 'Check whether the app really needs these '
            'sensitive reads, and whether the data they return is part of '
            'an upload payload.',
        recommendationCode: 'ios.rule_g.manual_review',
      ));
    }

    // ---- iOS 规则 E：后台执行 + 敏感读取 + 回传 ----
    //
    // 与 Android 规则 E 同构（后台 + 敏感读取 + 上传）。iOS 的「后台」
    // 对应 `UIBackgroundModes` —— 它是**声明性事实**：申请了某个模式不等于
    // 运行时真的在后台跑。
    final backgroundModes = infoPlist.backgroundModes;
    final hasBackground =
        backgroundModes.hasValue && backgroundModes.value!.isNotEmpty;
    final hasSensitiveRead =
        hasPhotoLibrary || hasPhotoPicker || hasCamera || hasClipboard;
    if (hasBackground && hasSensitiveRead && hasUpload) {
      final sensitiveSources = [
        if (hasPhotoLibrary) 'photo_library',
        if (hasPhotoPicker) 'photo_picker',
        if (hasCamera) 'camera',
        if (hasClipboard) 'clipboard',
      ];
      findings.add(SecurityFinding(
        ruleId: 'IOS-RULE-E',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.dataExfiltration,
        severity: SecuritySeverity.p2,
        confidence: SecurityConfidence.suspected,
        finding: 'A background execution declaration, sensitive data read '
            'capability and network upload capability all appear together: '
            'background modes (${backgroundModes.value!.join(', ')}), '
            'sensitive reads (${_sourceLabels(sensitiveSources)}), network '
            '(NSURLSession / upload). This combination may correspond to a '
            'normal feature (background backup, message sync).',
        messageCode: 'ios.rule_e',
        messageArgs: {
          'modes': backgroundModes.value!.join(', '),
          'sources': sensitiveSources,
        },
        evidence: [
          SecurityEvidence(
            source: SecurityEvidenceSource.infoPlist,
            location: '${infoPlist.bundle.path}/Info.plist / UIBackgroundModes',
            detail: backgroundModes.value!.join(', '),
          ),
          ..._clueEvidence(clues, const [
            'photo-full-library',
            'photo-asset',
            'photo-picker',
            'camera',
            'clipboard',
          ]),
          ..._clueEvidence(clues, const [
            'network-session',
            'network-upload',
            'network-alamofire',
            'network-afnetworking',
          ]),
        ],
        dataSource: '相册 / 相机 / 剪贴板中的敏感内容',
        dataSink: '网络请求（后台执行期间）',
        relationship: 'Background execution declaration → sensitive data '
            'read → network upload: there is evidence for each of the three '
            'stages, but **not a single hop is proven** — it is not shown '
            'that the sensitive read happens in the background, nor that '
            'what was read reaches the request body.',
        relationshipCode: 'ios.rule_e.relationship',
        limitation: '`UIBackgroundModes` is a **declaration** and does not '
            'equal actual background behaviour at runtime; no disassembly and '
            'no traffic observation.',
        limitationCode: 'ios.rule_e.limitation',
        recommendation: 'Manually review what is uploaded in the background '
            'and what triggers it; if necessary, observe network behaviour '
            'while the app is backgrounded in an isolated environment.',
        recommendationCode: 'ios.rule_e.manual_review',
      ));
    }

    // ---- ATS ----
    final ats = infoPlist.allowsArbitraryLoads;
    if (ats.hasValue && ats.value == true) {
      final withSensitive =
          hasPhotoLibrary || hasPhotoPicker || hasCamera || hasOcr || hasUpload;
      findings.add(SecurityFinding(
        ruleId: withSensitive ? 'IOS-RULE-D-ESCALATED' : 'IOS-RULE-D',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.configuration,
        severity: withSensitive ? SecuritySeverity.p1 : SecuritySeverity.p2,
        confidence: SecurityConfidence.confirmed,
        finding: withSensitive
            ? 'App Transport Security allows arbitrary cleartext traffic '
                '(NSAllowsArbitraryLoads=true), and image / recognition / '
                'network clues are present at the same time: sensitive data '
                'may travel over an unencrypted channel.'
            : 'App Transport Security allows arbitrary cleartext traffic '
                '(NSAllowsArbitraryLoads=true).',
        messageCode: withSensitive ? 'ios.rule_d_escalated' : 'ios.rule_d',
        evidence: [
          SecurityEvidence(
            source: SecurityEvidenceSource.infoPlist,
            location: '${infoPlist.bundle.path}/Info.plist / '
                'NSAppTransportSecurity',
            detail: 'NSAllowsArbitraryLoads = true',
          ),
        ],
        limitation: 'Allowing cleartext in the configuration is not the same '
            'as actually using cleartext; the per-domain exception settings '
            'are not expanded.',
        limitationCode: 'ios.rule_d.limitation',
        recommendation: 'Confirm whether cleartext requests exist, and turn '
            'the switch off if necessary.',
        recommendationCode: 'ios.rule_d.manual_review',
      ));
    }

    // ---- ATS 例外域名 ----
    //
    // 此前这一节只解析了域名、**没有任何消费者**：报告里看不到，界面也看不到。
    // 而 `NSExceptionDomains` 里两个标志的性质完全不同 ——
    // `NSExceptionAllowsInsecureHTTPLoads` 是允许明文，
    // `NSExceptionMinimumTLSVersion` 是降 TLS 版本；只报「有这个域名」
    // 会让读者以为都放开了。
    final atsExceptions = infoPlist.atsExceptions;
    if (atsExceptions.hasValue && atsExceptions.value!.isNotEmpty) {
      final all = atsExceptions.value!;
      final weakened = all.where((e) => e.weakensTransport).toList();
      findings.add(SecurityFinding(
        ruleId: 'IOS-ATS-EXCEPTION',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.network,
        // 只有真的放宽了才给 P3；单纯声明域名的例外沿用默认策略，是 info。
        severity:
            weakened.isEmpty ? SecuritySeverity.info : SecuritySeverity.p3,
        confidence: SecurityConfidence.confirmed,
        finding: 'Info.plist declares ATS exceptions for ${all.length} '
            'domain(s), ${weakened.length} of which actually weaken transport '
            'security. ATS exceptions are scoped to those hosts and are a '
            'common, legitimate practice — but a host that allows insecure '
            'HTTP is a real downgrade for that host.',
        messageCode: 'ios.ats_exception',
        messageArgs: {
          'count': all.length,
          'weakened': weakened.length,
          'domains': [for (final e in weakened) e.domain],
        },
        evidence: [
          for (final e in all)
            SecurityEvidence(
              source: SecurityEvidenceSource.infoPlist,
              location: '${infoPlist.bundle.path}/Info.plist / '
                  'NSAppTransportSecurity / NSExceptionDomains',
              detail: e.detail,
            ),
        ],
        limitation: 'These are the flags the plist declares for those hosts. '
            'Whether the app actually contacts them, and over which scheme, '
            'cannot be determined statically.',
        recommendation: 'Check that every exception is still needed, and '
            'prefer removing NSExceptionAllowsInsecureHTTPLoads in favour of '
            'a valid certificate for that host.',
        recommendationCode: 'ios.ats_exception.review',
      ));
    }

    // ---- 隐私清单：声明性材料 ----
    final privacy = infoPlist.privacyInfo;
    if (privacy.hasValue) {
      final info = privacy.value!;
      findings.add(SecurityFinding(
        ruleId: 'IOS-PRIVACY-INFO',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.other,
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.confirmed,
        finding: 'Found a privacy manifest (PrivacyInfo.xcprivacy); its '
            'declarations are listed below. Note: this is **declarative '
            'material** and does not equal actual data access proven by the '
            'system.',
        messageCode: 'ios.privacy_info',
        evidence: [
          SecurityEvidence(
            source: SecurityEvidenceSource.privacyInfo,
            location: '${infoPlist.bundle.path}/PrivacyInfo.xcprivacy',
            detail: [
              if (info.tracking != null) 'NSPrivacyTracking = ${info.tracking}',
              if (info.trackingDomains.isNotEmpty)
                'NSPrivacyTrackingDomains = '
                    '${info.trackingDomains.join(', ')}',
              if (info.collectedDataTypes.isNotEmpty)
                'NSPrivacyCollectedDataTypes = '
                    '${info.collectedDataTypes.join(', ')}',
              // 必需理由 API：iOS 17 起上架要逐条声明，缺这一节
              // 「隐私清单审计」就没覆盖到最容易被退的那块。
              if (info.accessedApiTypes.isNotEmpty)
                'NSPrivacyAccessedAPITypes = '
                    '${info.accessedApiTypes.map((a) => a.reasons.isEmpty ? a.type : '${a.type} (${a.reasons.join(', ')})').join('；')}',
            ].join('；'),
          ),
        ],
        limitation: 'The privacy manifest does not record actual behaviour; '
            'runtime data access would require the system App Privacy Report '
            '(not provided in this version).',
        limitationCode: 'ios.privacy_info.limitation',
        recommendation: 'Manually compare the declarations against the API '
            'clues and the privacy policy.',
        recommendationCode: 'ios.privacy_info.cross_check',
      ));
      if (info.tracking == true) {
        findings.add(SecurityFinding(
          ruleId: 'IOS-PRIVACY-TRACKING',
          platform: SecurityPlatform.ios,
          category: SecurityCategory.thirdPartySdk,
          severity: SecuritySeverity.p3,
          confidence: SecurityConfidence.confirmed,
          finding: 'The privacy manifest declares that the app tracks the '
              'user (NSPrivacyTracking=true).',
          messageCode: 'ios.privacy_tracking',
          evidence: [
            SecurityEvidence(
              source: SecurityEvidenceSource.privacyInfo,
              location: '${infoPlist.bundle.path}/PrivacyInfo.xcprivacy',
              detail: 'NSPrivacyTracking = true',
            ),
          ],
          recommendation: 'Confirm that the tracking purpose and the ATT '
              'authorisation flow match expectations.',
          recommendationCode: 'ios.privacy_tracking.confirm_att',
        ));
      }
    } else if (privacy.status == FieldStatus.failed) {
      limitations.add(AnalysisNote(
        'ios.privacy_info.unparsable',
        'A privacy manifest exists but failed to parse: '
            '${privacy.diagnostic ?? 'reason not recorded'}. The '
            'declarations cannot be cross-checked.',
        {'reason': privacy.diagnostic ?? 'reason not recorded'},
      ));
    } else {
      limitations.add(AnalysisNote(
        'ios.privacy_info.absent',
        'No privacy manifest (PrivacyInfo.xcprivacy) was found: this is not '
            'anomalous by itself (only some apps provide one), but it means '
            'the declared data collection types cannot be cross-checked.',
      ));
    }

    // ---- FairPlay 加密：不是“发现风险”，是“有内容看不见” ----
    //
    // App Store 下发的 IPA 常见 `cryptid == 1`：`__TEXT` 里的字符串是密文。
    // 静态扫描仍然会跑，但“没找到上传/钱包特征”不能当成“没有”。这条发现
    // 是元信息（isMeta），用于把范围说清楚，而不是给应用扣风险分。
    if (encryptedPaths.isNotEmpty) {
      final encryptedCount = encryptedPaths.length;
      final firstEncrypted = encryptedPaths.first;
      final mainEncrypted = mainCryptId != null && mainCryptId != 0;
      findings.add(SecurityFinding(
        ruleId: 'IOS-ENCRYPTED-BINARY',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.other,
        severity: SecuritySeverity.info,
        confidence: SecurityConfidence.confirmed,
        finding: mainEncrypted
            ? 'The main executable is FairPlay-encrypted (cryptid=$mainCryptId): '
                'its __TEXT bytes are ciphertext, so the string/symbol scan '
                'cannot see the original code or literals.'
            : '$encryptedCount executable(s) are FairPlay-encrypted: their '
                'ciphertext was not visible to the string/symbol scan.',
        messageCode: 'ios.encrypted_binary',
        messageArgs: {
          'count': encryptedCount,
          'path': firstEncrypted,
          'cryptid': mainCryptId ?? 1,
          'mainEncrypted': mainEncrypted,
        },
        evidence: [
          for (final path in encryptedPaths.take(8))
            SecurityEvidence(
              source: SecurityEvidenceSource.machoSymbol,
              location: path,
              detail: 'LC_ENCRYPTION_INFO cryptid=1 (encrypted __TEXT range)',
            ),
        ],
        limitation: 'Encrypted __TEXT content cannot be inspected statically: '
            'strings, Objective-C selectors and literal addresses inside that '
            'range are not visible. Absence of a marker in this scan is not '
            'evidence that the app cannot perform the behaviour.',
        limitationCode: 'ios.encrypted_binary.limitation',
        recommendation: 'Decrypt the binary in a controlled environment or '
            'obtain a decrypted build before drawing conclusions about '
            'capabilities that may be hidden in the encrypted range.',
        recommendationCode: 'ios.encrypted_binary.manual_review',
        isMeta: true,
      ));
    }

    // ---- 规则 F：未发现上传/网络特征 ----
    if (!hasUpload) {
      final noExecutable = executableBytes == null || executableBytes.isEmpty;
      // **否定结论的强度跟着实际扫描范围走**（与 Android 规则 F 同一纪律）。
      // 此前只判「有没有可执行字节」：单个可执行文件超过预算、只扫了前
      // 一段时，报告仍然给 `confirmed` +「未发现」，读者会理解成「这个应用
      // 不联网/不上传」。
      // 密文同样属于「没看清」：`IOS-RULE-F` 看的是明文里的上传特征，
      // FairPlay 加密后 `__TEXT` 是密文，找不到不代表没有。
      final encrypted = encryptedPaths.isNotEmpty;
      final incomplete =
          overBudgetCount > 0 || unscanned.isNotEmpty || encrypted;
      final percent = attempted <= 0 ? 0 : (scanned * 100 ~/ attempted);
      findings.add(SecurityFinding(
        ruleId: 'IOS-RULE-F',
        platform: SecurityPlatform.ios,
        category: SecurityCategory.dataExfiltration,
        severity: SecuritySeverity.info,
        confidence: (noExecutable || incomplete)
            ? SecurityConfidence.unknown
            : SecurityConfidence.confirmed,
        finding: encrypted
            ? 'No network upload characteristics were found in the plaintext '
                'content this scan could read, but ${encryptedPaths.length} '
                'executable(s) are FairPlay-encrypted: the encrypted __TEXT '
                'range ($scanned of $attempted bytes scanned) is ciphertext, '
                'so this does not mean the app has no upload behaviour.'
            : incomplete
                ? 'No network upload characteristics were found in the part of '
                    'the executable content this scan examined, but that part '
                    'is incomplete: $scanned of $attempted bytes ($percent%), '
                    '$overBudgetCount executable(s) exceeded the scan budget '
                    'and ${unscanned.length} could not be read. The unexamined '
                    'part could contain upload markers, so this does not mean '
                    'the app has no network behaviour.'
                : 'No network upload characteristics were found within the '
                    'current analysis scope (no hits for NSURLSession, multipart '
                    'or common networking library markers). This does not mean '
                    'the app has no network behaviour; it only means this scan '
                    'found none.',
        messageCode: encrypted
            ? 'ios.rule_f_encrypted'
            : (incomplete ? 'ios.rule_f_truncated' : 'ios.rule_f'),
        messageArgs: encrypted
            ? {
                'scannedBytes': scanned,
                'totalBytes': attempted,
                'percent': percent,
                'encrypted': encryptedPaths.length,
              }
            : incomplete
                ? {
                    'scannedBytes': scanned,
                    'totalBytes': attempted,
                    'percent': percent,
                    'overBudget': overBudgetCount,
                    'unread': unscanned.length,
                  }
                : const {},
        // 证据不能为空：模型约定每条发现都要能指回「在哪里看的」。
        // 此前这里是 `const []`，于是「未发现上传」在报告里没有任何可核对
        // 的范围说明 —— 读者无法判断那是在多大范围内得出的。
        evidence: [
          SecurityEvidence(
            source: SecurityEvidenceSource.machoSymbol,
            location: _scannedScopeLabel(
              hasMain: scannedPaths.isNotEmpty,
              nestedCount:
                  scannedPaths.length > 1 ? scannedPaths.length - 1 : 0,
            ),
            detail: 'scanned $scanned of $attempted byte(s) of ASCII / UTF-8 / '
                'UTF-16 strings (${scannedPaths.length} executable(s)); no '
                'NSURLSession / multipart / networking-library markers were '
                'found',
            // 与 Android 的 `rule_f.scope` 对齐：中文界面上这条证据此前
            // 一直是英文原文。
            detailCode: 'ios.rule_f.scope',
            detailArgs: {
              'executables': scannedPaths.length,
              'nested': scannedPaths.length > 1 ? scannedPaths.length - 1 : 0,
              'scannedBytes': scanned,
              'totalBytes': attempted,
              'percent': percent,
            },
          ),
        ],
        limitation: encrypted
            ? 'FairPlay-encrypted executables were not decrypted: the '
                'ciphertext was scanned as bytes, so upload markers hidden in '
                'the encrypted __TEXT range cannot be found by this static '
                'scan.'
            : incomplete
                ? 'Part of the executable content was not examined (scan budget '
                    'or unreadable nested binaries), so this "not found" '
                    'conclusion covers only the scanned part.'
                : 'ASCII, UTF-8 Unicode and UTF-16 (LE/BE) strings are '
                    'scanned (main executable plus nested executables). Code in '
                    'the shared dyld cache, code loaded at runtime, Swift '
                    'small-string constants and .strings / localization '
                    'resources are outside the coverage.',
        limitationCode: encrypted
            ? 'ios.rule_f.limitation_encrypted'
            : (incomplete
                ? 'ios.rule_f.limitation_incomplete'
                : 'ios.rule_f.limitation'),
        recommendation: 'To confirm, combine this with runtime traffic '
            'observation (not provided in this version).',
        recommendationCode: 'ios.rule_f.runtime_traffic',
      ));
    }

    limitations.add(AnalysisNote(
      'ios.offline_static_analysis',
      'This is an offline static analysis: the app was not installed, not '
          'run, and no network traffic was observed. Runtime evidence '
          '(includesRuntimeEvidence) is always false.',
    ));
    if (truncated) {
      // 已在上面记录具体截断信息，这里只做归类提示。
      limitations.add(AnalysisNote(
        'ios.scan.truncated',
        'Some scan ranges were truncated because of the budget, so the '
            'conclusions are not complete.',
      ));
    }

    // ---- 原生符号（Mach-O 的 LC_SYMTAB）----
    //
    // 与 Android 侧读 ELF `.dynsym` 对应：C/C++ 代码不经过 Objective-C /
    // Swift 运行时，字符串扫描看不到它导入了哪些系统能力。
    onStage?.call('native:symbols:begin');
    final nativeResult = IosNativeSymbolAudit.scan(
      executableBytes: executableBytes,
      executablePath: executablePath,
      // **嵌套可执行文件也要看符号表**：扩展 / 框架里的 C/C++ 代码不在主
      // 二进制里，此前完全没进符号层（实测 25 个可执行文件只看了 1 个）。
      nested: [
        for (final nested in nestedExecutables)
          if (nested.bytes case final bytes?) (path: nested.path, bytes: bytes),
      ],
    );
    final nativeReport = IosNativeSymbolAudit.report(
      result: nativeResult,
      executablePath: executablePath,
    );
    findings.addAll(nativeReport.findings);
    limitations.addAll(nativeReport.limitations);

    // ---- 结构化覆盖 ----
    //
    // 与 Android 侧同一套模型：把「覆盖了什么」从 limitations 的句子里收敛成
    // 带稳定 id 的数据，UI 与报告读同一份。
    // 覆盖说明用「三件套」：稳定 code + 英文回退 + 占位符实参（见
    // `CoverageEntry.noted`）。此前这里写的是中文，而本包不依赖 slang，
    // 于是英文/日文/韩文报告里会混进中文。
    // ---- 函数级覆盖：iOS 侧**没有**指令级分析，这里给出分母 ----
    //
    // `LC_FUNCTION_STARTS` 能回答「这个二进制有多少个函数」，但回答不了
    // 「哪个函数调用了某个选择子」—— 后者需要反汇编。把分母摆出来，
    // 「0 / 121807」比一句「没有调用点分析」有用得多。
    var totalFunctions = 0;
    var functionsKnown = false;
    for (final target in targets) {
      onStage?.call('strings:${target.path}:begin');
      final bytes = target.bytes;
      if (bytes == null || bytes.isEmpty) continue;
      final parsed = MachOParser.parse(bytes);
      final count =
          parsed.images.isEmpty ? null : parsed.images.first.functionCount;
      if (count == null) continue;
      functionsKnown = true;
      totalFunctions += count;
    }

    final coverage = AnalysisCoverage(entries: [
      CoverageEntry.noted(
        id: 'ios.infoPlist',
        status: usage.hasValue || infoPlist.raw != null
            ? CoverageStatus.covered
            : CoverageStatus.notCovered,
        note: usage.hasValue || infoPlist.raw != null
            ? null
            : (
                'ios.info_plist.unparsed',
                'Info.plist could not be parsed',
                const <String, Object>{},
              ),
      ),
      CoverageEntry.noted(
        id: 'ios.usageDescriptions',
        status:
            usage.hasValue ? CoverageStatus.covered : CoverageStatus.notCovered,
        // 覆盖量 = 主应用的用途说明 + 嵌套 bundle 的用途说明。
        // 只算主应用会让「扩展声明了 5 条相册用途」在覆盖率上完全看不见。
        covered: usage.hasValue
            ? usage.value!.length + nestedDescriptionCount
            : null,
        note: usage.hasValue
            ? null
            : (
                'ios.usage_descriptions.not_read',
                'Info.plist not parsed; usage descriptions were not read',
                const <String, Object>{},
              ),
      ),
      CoverageEntry.noted(
        id: 'ios.privacyManifest',
        status: infoPlist.privacyInfo.hasValue
            ? CoverageStatus.covered
            : CoverageStatus.notApplicable,
        note: infoPlist.privacyInfo.hasValue
            ? null
            : (
                'ios.privacy_manifest.absent',
                'No PrivacyInfo.xcprivacy in this bundle '
                    '(not required before iOS 17)',
                const <String, Object>{},
              ),
      ),
      _iosAssetsCoverage(iconResolution),
      CoverageEntry.noted(
        id: 'ios.executables',
        // 分母是 `executablesLimit`（包里一共有的），不是 `targets.length`
        //（传进来准备扫的）。两者在触发嵌套数量上限时不同。
        status: scannedPaths.length == executablesLimit
            ? CoverageStatus.covered
            : (scannedPaths.isEmpty
                ? CoverageStatus.notCovered
                : CoverageStatus.partial),
        covered: scannedPaths.length,
        limit: executablesLimit,
        note: unparsedNested > 0
            ? (
                'ios.executables.truncated',
                '$unparsedNested nested bundle(s) were never parsed '
                    '(of $nestedDenominator with code)',
                {'count': unparsedNested, 'total': nestedDenominator},
              )
            : (unscanned.isEmpty
                ? null
                : (
                    'ios.executables.unscanned',
                    '${unscanned.length} executable(s) were not scanned',
                    {'count': unscanned.length},
                  )),
      ),
      CoverageEntry.noted(
        // FairPlay：回答「可执行文件的明文是否真的看得到」。`cryptid == 0`
        // 只是「已解密」；没有加密命令（`null`）不等于「确认未加密」，标成
        // notApplicable 而不是 covered，避免把“没这条命令”读成“验证通过”。
        id: 'ios.encryption',
        status: (mainCryptId != null && mainCryptId != 0)
            ? CoverageStatus.notCovered
            : (encryptedPaths.isNotEmpty
                ? CoverageStatus.partial
                : (mainCryptId == 0
                    ? CoverageStatus.covered
                    : CoverageStatus.notApplicable)),
        note: (mainCryptId != null && mainCryptId != 0)
            ? (
                'ios.encryption.encrypted',
                'The main executable is FairPlay-encrypted (cryptid=$mainCryptId); '
                    'its __TEXT range is ciphertext',
                {'cryptid': mainCryptId},
              )
            : (encryptedPaths.isNotEmpty
                ? (
                    'ios.encryption.nested_encrypted',
                    '${encryptedPaths.length} executable(s) are '
                        'FairPlay-encrypted; their __TEXT ranges are ciphertext',
                    {'count': encryptedPaths.length},
                  )
                : (mainCryptId == 0
                    ? (
                        'ios.encryption.decrypted',
                        'The main executable is marked decrypted (cryptid=0)',
                        const <String, Object>{},
                      )
                    : (
                        'ios.encryption.no_marker',
                        'No readable LC_ENCRYPTION_INFO command was found; '
                            'this is not a confirmation that the executable '
                            'is plaintext',
                        const <String, Object>{},
                      ))),
      ),
      CoverageEntry.noted(
        id: 'ios.macho.strings',
        status: scannedPaths.isEmpty
            ? CoverageStatus.notCovered
            : (truncated ? CoverageStatus.partial : CoverageStatus.covered),
        covered: scanned,
        // `limit` = 参与扫描的文件总字节（不是所有可执行文件的总字节 ——
        // 没读到的那些算在 `ios.executables` 里，两个维度各管一段）。
        limit: attempted == 0 ? null : attempted,
        note: scannedPaths.isEmpty
            ? (
                'ios.macho.no_content',
                'No Mach-O executable content could be read',
                const <String, Object>{},
              )
            : (truncated
                ? (
                    'ios.macho.truncated',
                    'Some executables exceeded the per-file scan budget',
                    const <String, Object>{},
                  )
                : null),
      ),
      CoverageEntry.noted(
        // Unicode 字符串覆盖：与 `ios.macho.strings` 共用同一份字节预算，
        // 但回答的是「中文/宽字符文案有没有被看过」。`covered`/`limit` 与
        // `status` 回答同一个问题 —— 这些字节里扫了多少；命中了多少条话术
        // 是发现项的事，不拿来当覆盖率分子。
        id: 'ios.unicodeStrings',
        status: scannedPaths.isEmpty
            ? CoverageStatus.notCovered
            : (phraseSignals.truncated
                ? CoverageStatus.partial
                : CoverageStatus.covered),
        covered: scanned,
        limit: attempted == 0 ? null : attempted,
        note: scannedPaths.isEmpty
            ? (
                'ios.unicode_strings.no_content',
                'No executable content was available for Unicode string scanning',
                const <String, Object>{},
              )
            : (phraseSignals.truncated
                ? (
                    'ios.unicode_strings.truncated',
                    'Some executables exceeded the scan budget or the '
                        '__ustring cap; Unicode strings past that point were not '
                        'examined',
                    const <String, Object>{},
                  )
                : (
                    'ios.unicode_strings.scope',
                    'UTF-8 text and UTF-16 (LE/BE) literals in the scanned '
                        'executable bytes were examined; Swift small-string '
                        'constants, .strings / localization resources and symbols '
                        'in the dyld shared cache are not visible',
                    const <String, Object>{},
                  )),
      ),
      CoverageEntry.noted(
        // 调用点归属的覆盖：分子是「成功归属到函数的指令数」，分母是
        // 「命中已知选择子的指令数」。两者之差就是「看到了引用但说不清在
        // 哪个函数」—— 通常是没有 `LC_FUNCTION_STARTS`。
        id: 'ios.machoSites',
        status: callSiteFailure != null && callSiteAttributed == 0
            ? CoverageStatus.notCovered
            : (callSiteTruncated || callSiteAttributed < callSiteTotal)
                ? CoverageStatus.partial
                : CoverageStatus.covered,
        covered: callSiteAttributed,
        limit: callSiteTotal == 0 ? null : callSiteTotal,
        note: callSiteAttributed > 0
            ? (
                'ios.macho.call_sites',
                'Attributed $callSiteAttributed of $callSiteTotal selector '
                    '/ class references to functions'
                    '${functionsKnown ? ' ($totalFunctions functions in the binary)' : ''}. '
                    '"Referenced" still does not mean "called": ADRP+ADD only '
                    'loads the selector address, and what it is passed to is '
                    'not visible statically.',
                {
                  'attributed': callSiteAttributed,
                  'total': callSiteTotal,
                  'functions': totalFunctions,
                },
              )
            : (
                'ios.macho.call_sites_unavailable',
                'No selector reference could be attributed to a function '
                    '(${callSiteFailure ?? 'no ADRP+ADD/LDR pair targeted '
                        '__objc_selrefs'}). Clues are reported as '
                    '"referenced", not "called".',
                const <String, Object>{},
              ),
      ),
      CoverageEntry.noted(
        id: 'ios.nativeSymbols',
        status: nativeResult.scannedImages == 0
            ? CoverageStatus.notCovered
            : (nativeResult.unreadableImages.isNotEmpty ||
                    nativeResult.hasImageWithoutSymtab
                ? CoverageStatus.partial
                : CoverageStatus.covered),
        covered: nativeResult.scannedImages,
        // `limit` 是「尝试解析的镜像数」。没有它，`covered: 1` 看不出
        // 「25 个可执行文件只看了 1 个」。
        limit: nativeResult.imagesAttempted == 0
            ? null
            : nativeResult.imagesAttempted,
        note: nativeResult.scannedImages == 0
            ? (
                'ios.native_symbols.no_symtab',
                'No Mach-O image with a readable symbol table',
                const <String, Object>{},
              )
            : (nativeResult.unreadableImages.isNotEmpty
                ? (
                    'ios.native_symbols.unreadable',
                    '${nativeResult.unreadableImages.length} image(s) had an '
                        'out-of-range symbol table',
                    {'count': nativeResult.unreadableImages.length},
                  )
                : (nativeResult.hasImageWithoutSymtab
                    ? (
                        'ios.native_symbols.stripped',
                        'Some images have no LC_SYMTAB '
                            '(symbol table stripped)',
                        const <String, Object>{},
                      )
                    : null)),
      ),
      CoverageEntry.noted(
        id: 'ios.entitlements',
        status: !provisioningProfilePresent
            ? CoverageStatus.notApplicable
            : (entitlements.isEmpty
                ? CoverageStatus.partial
                : CoverageStatus.covered),
        covered: provisioningProfilePresent ? entitlements.length : null,
        note: !provisioningProfilePresent
            ? (
                'ios.entitlements.no_profile',
                'No embedded.mobileprovision (App Store distribution keeps '
                    'the entitlements inside the signature), so the '
                    'entitlement list cannot be read statically',
                const <String, Object>{},
              )
            : (entitlements.isEmpty
                ? (
                    'ios.entitlements.empty',
                    'The provisioning profile was found but declares no '
                        'entitlements',
                    const <String, Object>{},
                  )
                : null),
      ),
      CoverageEntry.noted(
        id: 'ios.signature',
        // 签名验证由 codesign 在**主 isolate** 单独执行，不在本审计里 ——
        // 标 notApplicable 而不是 notCovered，避免报告凭空多出一个假缺口。
        status: CoverageStatus.notApplicable,
        note: (
          'ios.signature.separate_step',
          'Signature verification is performed separately by codesign; '
              'see the signature card',
          const <String, Object>{},
        ),
      ),
    ]);

    if (seal?.state == SealState.mismatch) {
      findings.add(_sealMismatchFinding(seal!));
    }
    if (baseline?.isMismatch ?? false) {
      findings.add(_baselineMismatchFinding(baseline!));
    }

    onStage?.call('done');
    return SecurityAnalysisResult(
      engineVersion: engineVersion,
      rulesVersion: rulesVersion,
      findings: findings,
      limitations: limitations,
      // 静态提取的端点。**空表示没提取到，不表示没有网络行为** ——
      // 与 `NetworkFacts` 的文档一致。
      network: NetworkFacts(
        domains: domainSet.take(NetworkEndpoints.maxEndpoints).toList()..sort(),
        ips: ipSet.take(NetworkEndpoints.maxEndpoints).toList()..sort(),
        clues: networkClues,
        derivedClues: deobfuscator.clues
            .where((clue) =>
                !domainSet.contains(clue.value) &&
                !ipSet.contains(clue.value) &&
                !networkClues.any((plain) => plain.value == clue.value))
            .toList(growable: false),
      ),
      coverage: coverage,
      cryptoTheft: IosCryptoTheftChain.assess(
        signals: cryptoSignals,
        phrases: phraseSignals,
        layout: layout,
        artifacts: artifacts,
        loadGraph: loadGraph,
        payloadProbe: payloadProbe,
        seal: seal,
        baseline: baseline,
        encryptedBinary: encryptedPaths.isNotEmpty,
      ),
      seal: seal,
      baseline: baseline,
    );
  }

  /// 授权项（Entitlements）里的两条硬事实。
  ///
  /// 只收**确定有害或确定异常**的两项：
  ///
  /// | 键 | 后果 | 等级 |
  /// |---|---|---|
  /// | `get-task-allow=true` | 调试器可附加进程、读内存、替换代码 —— iOS 的 `debuggable` | P1 |
  /// | `aps-environment=development` | 推送走沙箱环境，说明是开发/企业签名的包 | P3 |
  ///
  /// 另外收 4 个**稀有**能力授权项（见 [_capabilityEntitlements]）。判据是
  /// 「普通应用里不常见 + 扩大可达范围」，与上面刻意排除的那三项同一个标准。
  ///
  /// **刻意不收** `keychain-access-groups` / `application-groups` /
  /// `associated-domains`：它们在正常应用里极其常见（几乎每个带登录或
  /// 分享的应用都有），一律报会让读者学会忽略整个面板。
  static List<SecurityFinding> _auditEntitlements(
    List<IosEntitlement> entitlements,
  ) {
    final findings = <SecurityFinding>[];
    for (final e in entitlements) {
      switch (e.key) {
        case 'get-task-allow':
          // 只认**布尔 true**：`PlistString('true')` 之类不是平台写的形态，
          // 当成「读不懂」而不是「开着了」。
          final value = e.value;
          if (value is! PlistBoolean || !value.value) continue;
          findings.add(SecurityFinding(
            ruleId: 'IOS-GET-TASK-ALLOW',
            platform: SecurityPlatform.ios,
            category: SecurityCategory.configuration,
            severity: SecuritySeverity.p1,
            confidence: SecurityConfidence.confirmed,
            finding: 'The provisioning profile grants get-task-allow: a '
                'debugger can attach to the process, read its memory and '
                'replace code. Release builds must not carry this.',
            messageCode: 'ios.get_task_allow',
            evidence: [
              SecurityEvidence(
                source: SecurityEvidenceSource.provisioning,
                location: 'embedded.mobileprovision / Entitlements',
                detail: 'get-task-allow = true',
              ),
            ],
            limitation: 'This is the entitlement declared in the '
                'provisioning profile; whether the build was actually '
                'distributed to users cannot be determined statically. '
                'Development and enterprise profiles legitimately carry it.',
            limitationCode: 'ios.get_task_allow.limitation',
            recommendation: 'Ship App Store / ad-hoc builds signed without '
                'get-task-allow, and treat any build that has it as a '
                'debug-capable artifact.',
            recommendationCode: 'ios.get_task_allow.review',
          ));
        case 'aps-environment':
          final value = e.value;
          if (value is! PlistString) continue;
          if (value.value.toLowerCase() != 'development') continue;
          findings.add(SecurityFinding(
            ruleId: 'IOS-PUSH-SANDBOX',
            platform: SecurityPlatform.ios,
            category: SecurityCategory.configuration,
            severity: SecuritySeverity.p3,
            confidence: SecurityConfidence.confirmed,
            finding: 'The provisioning profile declares '
                'aps-environment="development": push notifications are bound '
                'to the sandbox APNs environment, which indicates a '
                'development-signed build.',
            messageCode: 'ios.push_sandbox',
            evidence: [
              SecurityEvidence(
                source: SecurityEvidenceSource.provisioning,
                location: 'embedded.mobileprovision / Entitlements',
                detail: 'aps-environment = development',
              ),
            ],
            limitation: 'The APNs environment is a property of the signing '
                'profile, not of the app logic; a distribution build uses '
                '"production" instead.',
            limitationCode: 'ios.push_sandbox.limitation',
            recommendation: 'Confirm this build is meant for testing; '
                'production releases should be signed with '
                'aps-environment="production".',
            recommendationCode: 'ios.push_sandbox.review',
          ));
        default:
          // 常见能力项（keychain / application-groups / associated-domains）
          // **仍然不判** —— 见上面的说明。只收「稀有且扩大攻击面」的几项。
          final capability = _capabilityEntitlements[e.key];
          if (capability == null) continue;
          findings.add(SecurityFinding(
            ruleId: 'IOS-ENTITLEMENT-CAPABILITY',
            platform: SecurityPlatform.ios,
            category: SecurityCategory.other,
            severity: SecuritySeverity.p3,
            confidence: SecurityConfidence.confirmed,
            finding: 'The provisioning profile grants the capability '
                'entitlement ${e.key} ($capability). Unlike keychain or app '
                'groups, this one is rare in ordinary apps and widens what the '
                'app can reach.',
            messageCode: 'ios.entitlement_capability',
            messageArgs: {'name': e.key, 'capability': capability},
            evidence: [
              SecurityEvidence(
                source: SecurityEvidenceSource.provisioning,
                location: 'embedded.mobileprovision / Entitlements',
                detail: '${e.key} = ${e.valueText}',
              ),
            ],
            limitation: 'This is what the profile authorises, not what the '
                'app does with it; the code side would need to be checked '
                'separately.',
            recommendation: 'Confirm the capability is required by a visible '
                'feature, and that the profile is the one you intended to '
                'ship.',
            recommendationCode: 'ios.entitlement_capability.review',
          ));
      }
    }
    return findings;
  }

  /// 稀有但扩大攻击面的能力授权项。
  ///
  /// 为什么不收 `keychain-access-groups` / `application-groups` /
  /// `associated-domains`：几乎每个带登录或分享的应用都有，报了只会让
  /// 读者学会忽略整个面板。这里收的四项在普通应用里很少见。
  static const Map<String, String> _capabilityEntitlements = {
    'com.apple.developer.networking.networkextension':
        'network extension — can inspect or redirect traffic',
    'com.apple.developer.healthkit': 'HealthKit data access',
    'com.apple.developer.homekit': 'HomeKit accessory control',
    'com.apple.developer.family-controls':
        'parental control (device management)',
  };

  /// 「这些选择子在 N 个函数里被引用」——附在证据行末尾。
  ///
  /// 没有调用点数据时返回空串（不是「0 处」）：「我们没扫到」与「扫到了 0 处」
  /// 是两件事，写成 0 会让读者以为确认过。
  static String _callSiteSuffix(
    Map<String, IosSelectorCallSite> callSites,
    Iterable<String> selectors,
  ) {
    var calls = 0;
    final functions = <int>{};
    for (final selector in selectors) {
      final hit = callSites[selector];
      if (hit == null) continue;
      calls += hit.callSites;
      functions.addAll(hit.functions);
    }
    if (calls == 0) return '';
    return ' — $calls call site(s) in ${functions.length} function(s)';
  }

  static List<SecurityEvidence> _clueEvidence(
    Map<String, _MachOClue> clues,
    List<String> ids,
  ) {
    final evidence = <SecurityEvidence>[];
    for (final id in ids) {
      final clue = clues[id];
      if (clue == null) continue;
      evidence.add(SecurityEvidence(
        source: SecurityEvidenceSource.machoSymbol,
        location: clue.sources.isEmpty
            ? 'Mach-O executable strings'
            : clue.sources.join(', '),
        detail: '${clue.markerId}'
            '${clue.classReference ? ' (class table)' : ''}: '
            '${clue.samples.join(' | ')}',
      ));
      // 调用点单独一条证据：它回答的是「在哪个函数里」，与上面「出现过几次
      // 这个字符串」是两个不同的问题，合成一条会丢掉这个区别。
      final callSites = clue.callSites;
      if (callSites != null) {
        evidence.add(SecurityEvidence(
          source: SecurityEvidenceSource.machoSymbol,
          location: '${callSites.selector} call sites',
          detail: '${callSites.callSites} instruction(s) in '
              '${callSites.functionCount} function(s)'
              '${callSites.samples.isEmpty ? '' : ': ${callSites.samples.join(', ')}'}',
        ));
      }
    }
    return evidence;
  }

  /// 扫描范围的**人话**描述 —— 让读者知道「没有符号」是在多大范围里得出的。
  ///
  /// 不写「全包」：预算截断、读取失败都可能让范围变小，那属于覆盖不足，
  /// 由 `IOS-SCAN-COVERAGE` 单独说明。
  static String _scannedScopeLabel({
    required bool hasMain,
    required int nestedCount,
  }) {
    if (hasMain && nestedCount > 0) {
      return 'main executable + $nestedCount nested executable(s)';
    }
    if (hasMain) return 'main executable only';
    return '$nestedCount nested executable(s)';
  }

  /// `ios.assets` 覆盖维度：主应用 bundle 的 `Assets.car` 资源目录有没有读出来。
  ///
  /// 五种情况必须分开，否则读者会把「没读」当成「没有」：
  /// - 没传图标解析结果 → `notScanned`（审计没拿到这份数据）；
  /// - 索引解析成功 → `covered`，`covered/limit` 都是 rendition 数；
  /// - 容器读到了但索引解析失败 → `notCovered`，带原因；
  /// - 声明了 `CFBundleIconName` 但取不到（缺失或读不出）→ `notCovered`；
  /// - 包里有 `Assets.car` 但没被 `CFBundleIconName` 引用 → `notCovered`
  ///   （确实存在、确实没解析，不能标成「不适用」）；
  /// - 包里根本没有 `Assets.car` → `notApplicable`。
  static CoverageEntry _iosAssetsCoverage(IosIconResolution? icon) {
    if (icon == null) {
      return CoverageEntry.noted(
        id: 'ios.assets',
        status: CoverageStatus.notScanned,
        note: (
          'ios.assets.not_scanned',
          'Icon resolution was not passed to the audit; '
              'Assets.car was not examined',
          const <String, Object>{},
        ),
      );
    }
    final catalog = icon.assetCatalog;
    if (catalog != null && catalog.parsed) {
      final renditions = catalog.images.length;
      final assets = catalog.assetNames.length;
      return CoverageEntry.noted(
        id: 'ios.assets',
        status: CoverageStatus.covered,
        covered: renditions,
        limit: renditions,
        note: (
          'ios.assets.indexed',
          'Assets.car index parsed: $renditions rendition(s), '
              '$assets named asset(s). Only the icon rendition named by '
              'CFBundleIconName is decoded to pixels; deepmap2-compressed '
              'renditions are not decoded.',
          {'renditions': renditions, 'assets': assets},
        ),
      );
    }
    if (catalog != null) {
      final reason = catalog.failure ?? 'unknown reason';
      return CoverageEntry.noted(
        id: 'ios.assets',
        status: CoverageStatus.notCovered,
        note: (
          'ios.assets.unparsed',
          'Assets.car was read but its index could not be parsed ($reason)',
          {'reason': reason},
        ),
      );
    }
    if (icon.assetCatalogDeclared) {
      return icon.assetCatalogPresent
          ? CoverageEntry.noted(
              id: 'ios.assets',
              status: CoverageStatus.notCovered,
              note: (
                'ios.assets.unreadable',
                'CFBundleIconName is declared and Assets.car exists, '
                    'but the container could not be read',
                const <String, Object>{},
              ),
            )
          : CoverageEntry.noted(
              id: 'ios.assets',
              status: CoverageStatus.notCovered,
              note: (
                'ios.assets.missing',
                'CFBundleIconName is declared but the bundle contains '
                    'no Assets.car entry',
                const <String, Object>{},
              ),
            );
    }
    if (icon.assetCatalogPresent) {
      return CoverageEntry.noted(
        id: 'ios.assets',
        status: CoverageStatus.notCovered,
        note: (
          'ios.assets.unreferenced',
          'Assets.car exists in the bundle but CFBundleIconName is not set, '
              'so the catalog was not parsed',
          const <String, Object>{},
        ),
      );
    }
    return CoverageEntry.noted(
      id: 'ios.assets',
      status: CoverageStatus.notApplicable,
      note: (
        'ios.assets.absent',
        'The main bundle contains no Assets.car',
        const <String, Object>{},
      ),
    );
  }

  static SecurityCategory _categoryForKey(String key) {
    if (key.contains('Photo')) return SecurityCategory.photoAccess;
    if (key.contains('Camera')) return SecurityCategory.photoAccess;
    if (key.contains('Location')) return SecurityCategory.deviceData;
    if (key.contains('Contacts')) return SecurityCategory.deviceData;
    if (key.contains('Microphone')) return SecurityCategory.deviceData;
    return SecurityCategory.other;
  }
}

/// 英文回退里的来源名。
///
/// 呈现层用**同一组 id** 组装本地化名字（`AnalysisReport.findingText`），
/// 因此这里的措辞要与 `assets/i18n/*.json` 的 `security.sources.*` 对齐 ——
/// 否则「回退」与「本地化」会说出两种不同的东西。
String _sourceLabels(List<String> ids) => ids
    .map((id) => switch (id) {
          'photo_library' => 'full photo library (PhotoKit)',
          'photo_picker' => 'system photo picker',
          'camera' => 'camera',
          'clipboard' => 'clipboard',
          // 这几个此前没有分支，句子会直接把 id 摆出来（`contacts, location`）。
          'contacts' => 'contacts',
          'microphone' => 'microphone',
          'location' => 'location',
          'bluetooth' => 'Bluetooth peripherals',
          'motion' => 'motion sensors',
          'tracking' => 'advertising identifier (IDFA)',
          _ => id,
        })
    .join(', ');
