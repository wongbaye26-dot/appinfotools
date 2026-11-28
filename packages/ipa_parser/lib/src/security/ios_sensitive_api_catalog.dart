/// iOS 侧「值得注意」的系统能力符号目录。
///
/// 与 Android 的敏感 API 目录同一定位：**只做标注，不做判定**。命中说明
/// 「二进制导入了这个符号」，不说明运行时真的调用了、更不说明调用合法。
///
/// 匹配对象是 Mach-O 的**未定义符号**（`N_UNDF`）。ObjC 类以
/// `_OBJC_CLASS_$_<Name>` 形式出现，C 函数以 `_<name>` 出现，因此这里按
/// 子串/前缀匹配，而不是精确相等。
class IosSensitiveApiRule {
  /// 稳定的规则 id，用于聚合与本地化键（`ios_cat_<id>`）。
  final String id;

  /// 归类，供 UI 分组。
  final String category;

  /// 需要匹配的符号片段；命中任意一条即算。
  final List<String> needles;

  const IosSensitiveApiRule({
    required this.id,
    required this.category,
    required this.needles,
  });
}

/// 能力目录。**故意保守**：只收隐私敏感、且符号名足够稳定的 API。
abstract final class IosSensitiveApiCatalog {
  static const List<IosSensitiveApiRule> rules = [
    IosSensitiveApiRule(
      id: 'contacts',
      category: 'privacy',
      needles: ['_OBJC_CLASS_\$_CNContactStore', '_ABAddressBook'],
    ),
    IosSensitiveApiRule(
      id: 'location',
      category: 'privacy',
      needles: ['_OBJC_CLASS_\$_CLLocationManager', '_CLLocationManager'],
    ),
    IosSensitiveApiRule(
      id: 'photos',
      category: 'privacy',
      needles: ['_OBJC_CLASS_\$_PHPhotoLibrary', '_OBJC_CLASS_\$_PHAsset'],
    ),
    IosSensitiveApiRule(
      id: 'camera',
      category: 'privacy',
      needles: ['_OBJC_CLASS_\$_AVCaptureDevice', '_AVCaptureSession'],
    ),
    IosSensitiveApiRule(
      id: 'microphone',
      category: 'privacy',
      needles: ['_OBJC_CLASS_\$_AVAudioRecorder', '_AVAudioSession'],
    ),
    IosSensitiveApiRule(
      id: 'calendar',
      category: 'privacy',
      needles: ['_OBJC_CLASS_\$_EKEventStore'],
    ),
    IosSensitiveApiRule(
      id: 'health',
      category: 'privacy',
      needles: ['_OBJC_CLASS_\$_HKHealthStore'],
    ),
    IosSensitiveApiRule(
      id: 'motion',
      category: 'privacy',
      needles: ['_OBJC_CLASS_\$_CMMotionActivityManager', '_CMMotionManager'],
    ),
    IosSensitiveApiRule(
      id: 'bluetooth',
      category: 'hardware',
      needles: ['_OBJC_CLASS_\$_CBCentralManager', '_CBCentralManager'],
    ),
    IosSensitiveApiRule(
      id: 'pasteboard',
      category: 'privacy',
      needles: ['_OBJC_CLASS_\$_UIPasteboard'],
    ),
    IosSensitiveApiRule(
      id: 'keychain',
      category: 'credential',
      needles: ['_SecItemAdd', '_SecItemCopyMatching', '_SSKeychain'],
    ),
    IosSensitiveApiRule(
      id: 'device_identifier',
      category: 'identifier',
      needles: ['_OBJC_CLASS_\$_ASIdentifierManager'],
    ),
    IosSensitiveApiRule(
      id: 'telephony',
      category: 'identifier',
      needles: [
        '_OBJC_CLASS_\$_CTTelephonyNetworkInfo',
        '_CTTelephonyNetworkInfo'
      ],
    ),
    IosSensitiveApiRule(
      id: 'biometrics',
      category: 'credential',
      needles: ['_OBJC_CLASS_\$_LAContext'],
    ),
    IosSensitiveApiRule(
      id: 'push',
      category: 'network',
      needles: ['_OBJC_CLASS_\$_UNUserNotificationCenter'],
    ),
    IosSensitiveApiRule(
      id: 'webview',
      category: 'network',
      needles: ['_OBJC_CLASS_\$_UIWebView'],
    ),
  ];

  /// 返回符号命中的第一条规则（目录顺序即优先级）。
  static IosSensitiveApiRule? match(String symbol) {
    for (final rule in rules) {
      for (final needle in rule.needles) {
        if (symbol.contains(needle)) return rule;
      }
    }
    return null;
  }
}
