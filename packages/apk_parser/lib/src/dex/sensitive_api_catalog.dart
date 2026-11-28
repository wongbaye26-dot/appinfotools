/// 敏感 API 的分类。
///
/// 分类是**粗粒度**的：只回答「调用了哪一类能力」，不回答「传了什么数据」。
/// 名称与权限风险分组刻意不同 —— 权限是「申请了」，这里是「代码里真调了」。
enum SensitiveApiCategory {
  location('location'),
  camera('camera'),
  microphone('microphone'),
  contacts('contacts'),
  sms('sms'),
  callLog('call_log'),
  deviceId('device_id'),
  installedApps('installed_apps'),
  clipboard('clipboard'),
  accessibility('accessibility'),
  screenCapture('screen_capture'),
  accounts('accounts'),
  notification('notification'),
  bluetooth('bluetooth'),
  wifi('wifi'),
  calendar('calendar'),
  biometric('biometric');

  const SensitiveApiCategory(this.id);

  /// 稳定的英文 id，用于本地化查找与报告。
  final String id;

  static SensitiveApiCategory? fromId(String id) {
    for (final value in SensitiveApiCategory.values) {
      if (value.id == id) return value;
    }
    return null;
  }
}

/// 一条敏感 API 规则。
///
/// 匹配单位是「类描述符（可前缀）+ 方法名（可空）」。类用前缀是为了覆盖
/// `ContactsContract$*` 这类嵌套类；方法为空表示「这个类的任何方法」——
/// 只在类本身语义明确时才这么写（例如 `AccessibilityService`）。
class SensitiveApiRule {
  /// 稳定 id，报告与测试用。
  final String id;

  /// 分类。
  final SensitiveApiCategory category;

  /// 类描述符或前缀（`Landroid/location/LocationManager;`）。
  final String classDescriptor;

  /// 是否按前缀匹配嵌套类。
  final bool prefix;

  /// 方法名；空集合表示整个类。
  final Set<String> methods;

  const SensitiveApiRule({
    required this.id,
    required this.category,
    required this.classDescriptor,
    this.prefix = false,
    this.methods = const {},
  });

  bool matches(String descriptor, String method) {
    final classHit = prefix
        ? descriptor.startsWith(classDescriptor)
        : descriptor == classDescriptor;
    if (!classHit) return false;
    if (methods.isEmpty) return true;
    return methods.contains(method);
  }

  @override
  String toString() => 'SensitiveApiRule($id, ${category.id})';
}

/// 内置敏感 API 目录。
///
/// 只收**平台或官方库明确提供**的 API：没有靠字符串猜（`content://` 之类），
/// 也不把 `ContentResolver.query` 这种通用方法整类算敏感 —— 那会把几乎所有
/// 应用都标红，等于没有信号。
class SensitiveApiCatalog {
  SensitiveApiCatalog._();

  static final List<SensitiveApiRule> rules = List.unmodifiable([
    SensitiveApiRule(
      id: 'location.manager',
      category: SensitiveApiCategory.location,
      classDescriptor: 'Landroid/location/LocationManager;',
      methods: {
        'requestLocationUpdates',
        'requestSingleUpdate',
        'getLastKnownLocation',
      },
    ),
    SensitiveApiRule(
      id: 'location.fused',
      category: SensitiveApiCategory.location,
      classDescriptor:
          'Lcom/google/android/gms/location/FusedLocationProviderClient;',
      methods: {'getLastLocation', 'requestLocationUpdates'},
    ),
    SensitiveApiRule(
      id: 'camera.camera1',
      category: SensitiveApiCategory.camera,
      classDescriptor: 'Landroid/hardware/Camera;',
      methods: {'open', 'openLegacy'},
    ),
    SensitiveApiRule(
      id: 'camera.manager',
      category: SensitiveApiCategory.camera,
      classDescriptor: 'Landroid/hardware/camera2/CameraManager;',
      methods: {'openCamera'},
    ),
    SensitiveApiRule(
      id: 'camera.image_capture',
      category: SensitiveApiCategory.camera,
      classDescriptor: 'Landroidx/camera/core/ImageCapture;',
      methods: {'takePicture'},
    ),
    SensitiveApiRule(
      id: 'microphone.audio_record',
      category: SensitiveApiCategory.microphone,
      classDescriptor: 'Landroid/media/AudioRecord;',
    ),
    SensitiveApiRule(
      id: 'microphone.media_recorder',
      category: SensitiveApiCategory.microphone,
      classDescriptor: 'Landroid/media/MediaRecorder;',
      methods: {'start'},
    ),
    SensitiveApiRule(
      id: 'microphone.speech',
      category: SensitiveApiCategory.microphone,
      classDescriptor: 'Landroid/speech/SpeechRecognizer;',
      methods: {'startListening'},
    ),
    SensitiveApiRule(
      id: 'contacts.contract',
      category: SensitiveApiCategory.contacts,
      classDescriptor: 'Landroid/provider/ContactsContract',
      prefix: true,
    ),
    SensitiveApiRule(
      id: 'sms.manager',
      category: SensitiveApiCategory.sms,
      classDescriptor: 'Landroid/telephony/SmsManager;',
      methods: {
        'sendTextMessage',
        'sendMultipartTextMessage',
        'sendDataMessage'
      },
    ),
    SensitiveApiRule(
      id: 'call_log.contract',
      category: SensitiveApiCategory.callLog,
      classDescriptor: 'Landroid/provider/CallLog',
      prefix: true,
    ),
    SensitiveApiRule(
      id: 'device_id.telephony',
      category: SensitiveApiCategory.deviceId,
      classDescriptor: 'Landroid/telephony/TelephonyManager;',
      methods: {
        'getDeviceId',
        'getImei',
        'getMeid',
        'getSubscriberId',
        'getSimSerialNumber',
        'getLine1Number',
      },
    ),
    SensitiveApiRule(
      id: 'installed_apps.package_manager',
      category: SensitiveApiCategory.installedApps,
      classDescriptor: 'Landroid/content/pm/PackageManager;',
      methods: {
        'getInstalledPackages',
        'getInstalledApplications',
        'queryIntentActivities',
        'queryIntentServices',
        'getPackagesForUid',
      },
    ),
    SensitiveApiRule(
      id: 'clipboard.manager',
      category: SensitiveApiCategory.clipboard,
      classDescriptor: 'Landroid/content/ClipboardManager;',
      methods: {'getPrimaryClip', 'setPrimaryClip'},
    ),
    SensitiveApiRule(
      id: 'accessibility.service',
      category: SensitiveApiCategory.accessibility,
      classDescriptor: 'Landroid/accessibilityservice/AccessibilityService;',
    ),
    SensitiveApiRule(
      id: 'screen_capture.projection',
      category: SensitiveApiCategory.screenCapture,
      classDescriptor: 'Landroid/media/projection/MediaProjectionManager;',
      methods: {'createScreenCaptureIntent', 'getMediaProjection'},
    ),
    SensitiveApiRule(
      id: 'accounts.manager',
      category: SensitiveApiCategory.accounts,
      classDescriptor: 'Landroid/accounts/AccountManager;',
      methods: {'getAccounts', 'getAccountsByType', 'getAuthToken'},
    ),
    SensitiveApiRule(
      id: 'notification.listener',
      category: SensitiveApiCategory.notification,
      classDescriptor:
          'Landroid/service/notification/NotificationListenerService;',
    ),
    SensitiveApiRule(
      id: 'bluetooth.adapter',
      category: SensitiveApiCategory.bluetooth,
      classDescriptor: 'Landroid/bluetooth/BluetoothAdapter;',
      methods: {'getBondedDevices', 'startDiscovery'},
    ),
    SensitiveApiRule(
      id: 'wifi.manager',
      category: SensitiveApiCategory.wifi,
      classDescriptor: 'Landroid/net/wifi/WifiManager;',
      methods: {'getConnectionInfo', 'getScanResults'},
    ),
    SensitiveApiRule(
      id: 'calendar.contract',
      category: SensitiveApiCategory.calendar,
      classDescriptor: 'Landroid/provider/CalendarContract',
      prefix: true,
    ),
    SensitiveApiRule(
      id: 'biometric.prompt',
      category: SensitiveApiCategory.biometric,
      classDescriptor: 'Landroidx/biometric/BiometricPrompt;',
      methods: {'authenticate'},
    ),
  ]);

  /// 按类描述符 + 方法名查第一条命中的规则。
  ///
  /// 规则按声明顺序匹配；同一调用只归一条规则，避免「一个 API 算两类」。
  static SensitiveApiRule? match(String descriptor, String method) {
    for (final rule in rules) {
      if (rule.matches(descriptor, method)) return rule;
    }
    return null;
  }
}
