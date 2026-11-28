/// iOS 隐私用途键的分类与风险。
///
/// 与 Android 侧一致：风险是**本工具的策略判断**，不是系统给出的等级。
/// iOS 的用途键本身没有 protectionLevel 这种客观字段，能依据的只有
/// 「这属于哪一类数据、这类数据被滥用时的后果」。
library;

/// 用途键的风险档。
///
/// `high` 对应「一旦被滥用后果直接落在用户身上」（通讯录、精确位置、
/// 健康、广告追踪）；`sensitive` 是常见的敏感能力（相机、麦克风、相册、
/// 日历等）；`normal` 是低敏感或仅声明性质的能力。
enum IosPrivacyRisk { high, sensitive, normal, unknown }

/// 一类用途键的静态描述。
class IosPermissionEntry {
  const IosPermissionEntry({
    required this.categoryId,
    required this.risk,
  });

  /// 与 i18n `ios_perm.cat_<categoryId>` 对应。
  final String categoryId;

  final IosPrivacyRisk risk;
}

/// 用途键 → 分类/风险。
///
/// 只收录 Apple 文档里公开的 `NS*UsageDescription` 键；未收录的键按
/// `unknown` 展示，不猜等级。
class IosPermissionCatalog {
  const IosPermissionCatalog._();

  static const Map<String, IosPermissionEntry> entries = {
    'NSCameraUsageDescription': IosPermissionEntry(
        categoryId: 'camera', risk: IosPrivacyRisk.sensitive),
    'NSMicrophoneUsageDescription': IosPermissionEntry(
        categoryId: 'microphone', risk: IosPrivacyRisk.sensitive),
    'NSPhotoLibraryUsageDescription': IosPermissionEntry(
        categoryId: 'photos', risk: IosPrivacyRisk.sensitive),
    'NSPhotoLibraryAddUsageDescription':
        IosPermissionEntry(categoryId: 'photos', risk: IosPrivacyRisk.normal),
    'NSContactsUsageDescription':
        IosPermissionEntry(categoryId: 'contacts', risk: IosPrivacyRisk.high),
    'NSLocationWhenInUseUsageDescription': IosPermissionEntry(
        categoryId: 'location', risk: IosPrivacyRisk.sensitive),
    'NSLocationAlwaysAndWhenInUseUsageDescription':
        IosPermissionEntry(categoryId: 'location', risk: IosPrivacyRisk.high),
    'NSLocationAlwaysUsageDescription':
        IosPermissionEntry(categoryId: 'location', risk: IosPrivacyRisk.high),
    'NSCalendarsUsageDescription': IosPermissionEntry(
        categoryId: 'calendar', risk: IosPrivacyRisk.sensitive),
    'NSRemindersUsageDescription': IosPermissionEntry(
        categoryId: 'reminders', risk: IosPrivacyRisk.sensitive),
    'NSHealthShareUsageDescription':
        IosPermissionEntry(categoryId: 'health', risk: IosPrivacyRisk.high),
    'NSHealthUpdateUsageDescription':
        IosPermissionEntry(categoryId: 'health', risk: IosPrivacyRisk.high),
    'NSMotionUsageDescription': IosPermissionEntry(
        categoryId: 'motion', risk: IosPrivacyRisk.sensitive),
    'NSBluetoothAlwaysUsageDescription': IosPermissionEntry(
        categoryId: 'bluetooth', risk: IosPrivacyRisk.sensitive),
    'NSBluetoothPeripheralUsageDescription': IosPermissionEntry(
        categoryId: 'bluetooth', risk: IosPrivacyRisk.sensitive),
    'NSUserTrackingUsageDescription':
        IosPermissionEntry(categoryId: 'tracking', risk: IosPrivacyRisk.high),
    'NSSpeechRecognitionUsageDescription': IosPermissionEntry(
        categoryId: 'speech', risk: IosPrivacyRisk.sensitive),
    'NSFaceIDUsageDescription': IosPermissionEntry(
        categoryId: 'face_id', risk: IosPrivacyRisk.sensitive),
    'NSLocalNetworkUsageDescription': IosPermissionEntry(
        categoryId: 'local_network', risk: IosPrivacyRisk.sensitive),
    'NSAppleMusicUsageDescription': IosPermissionEntry(
        categoryId: 'media_library', risk: IosPrivacyRisk.sensitive),
    'NSHomeKitUsageDescription': IosPermissionEntry(
        categoryId: 'homekit', risk: IosPrivacyRisk.sensitive),
    'NSSiriUsageDescription':
        IosPermissionEntry(categoryId: 'siri', risk: IosPrivacyRisk.normal),
    'NSFocusStatusUsageDescription':
        IosPermissionEntry(categoryId: 'focus', risk: IosPrivacyRisk.normal),
  };

  static IosPermissionEntry of(String key) =>
      entries[key] ??
      const IosPermissionEntry(
          categoryId: 'unknown', risk: IosPrivacyRisk.unknown);

  /// 把 `NSCameraUsageDescription` 显示成 `Camera` 之类的短名。
  static String shortName(String key) {
    const suffix = 'UsageDescription';
    final base = key.endsWith(suffix)
        ? key.substring(0, key.length - suffix.length)
        : key;
    if (base.startsWith('NS')) return base.substring(2);
    return base;
  }

  static int riskOrder(IosPrivacyRisk risk) => switch (risk) {
        IosPrivacyRisk.high => 0,
        IosPrivacyRisk.sensitive => 1,
        IosPrivacyRisk.normal => 2,
        IosPrivacyRisk.unknown => 3,
      };
}
