/// iOS 动态库识别：把 Mach-O 的 `LC_LOAD_DYLIB` 路径归类到已知 SDK。
///
/// 与 Android 侧不同，iOS 没有 LibChecker 那样的社区规则库，这里只收录
/// 常见三方 SDK 的路径特征。**按名字匹配是启发式**：命中说明包里链接了
/// 同名动态库，不等于运行时一定调用；未命中也不代表没有三方 SDK（静态
/// 链接的代码不产生 dylib 依赖）。
library;

/// 动态库的归属类型。
enum IosDylibKind { app, system, thirdParty, unknown }

/// 一条已知 SDK 特征。
class IosDylibEntry {
  const IosDylibEntry({
    required this.label,
    required this.vendor,
    required this.description,
    this.url,
    required this.patterns,
  });

  final String label;
  final String vendor;
  final String description;
  final String? url;

  /// 小写子串，任一命中即算命中该 SDK。
  final List<String> patterns;
}

/// 单个动态库的识别结果。
class IosDylibMatch {
  const IosDylibMatch({
    required this.path,
    required this.name,
    required this.kind,
    this.entry,
  });

  final String path;

  /// 展示名：去掉目录与 `.framework` / `.dylib` 后缀。
  final String name;

  final IosDylibKind kind;
  final IosDylibEntry? entry;

  String get label => entry?.label ?? name;
}

class IosDylibCatalog {
  const IosDylibCatalog._();

  static const List<IosDylibEntry> entries = [
    IosDylibEntry(
      label: 'Firebase',
      vendor: 'Google',
      description: 'Google 的移动后端套件（分析、崩溃、推送、远程配置等），各子模块以独立 framework 链接。',
      url: 'https://firebase.google.com/docs/ios/setup',
      patterns: [
        'firebasecore',
        'firebaseanalytics',
        'firebasecrashlytics',
        'firebaseinstallations',
        'firebasemessaging',
        'googleutilities',
        'googledatatransport',
        'nanopb'
      ],
    ),
    IosDylibEntry(
      label: 'Google Mobile Ads',
      vendor: 'Google',
      description: 'AdMob 广告 SDK。',
      url: 'https://developers.google.com/admob/ios/quick-start',
      patterns: ['googlemobileads', 'googleads', 'admob'],
    ),
    IosDylibEntry(
      label: 'Facebook SDK',
      vendor: 'Meta',
      description: 'Facebook 登录、分享与广告归因（FBSDK*）。',
      url: 'https://developers.facebook.com/docs/ios',
      patterns: ['fbsdk', 'facebookcore', 'facebooklogin', 'facebookshare'],
    ),
    IosDylibEntry(
      label: 'Flutter',
      vendor: 'Google',
      description: 'Flutter 引擎与 App 框架（Flutter.framework / App.framework）。',
      url: 'https://flutter.dev',
      patterns: ['flutter.framework', '/flutter', 'app.framework/app'],
    ),
    IosDylibEntry(
      label: 'React Native',
      vendor: 'Meta',
      description: 'React Native 运行时（React / hermes / RCT*）。',
      url: 'https://reactnative.dev',
      patterns: ['react', 'hermes', 'rct', 'yoga'],
    ),
    IosDylibEntry(
      label: 'Alamofire',
      vendor: 'Alamofire',
      description: 'Swift 的 HTTP 网络库。',
      url: 'https://github.com/Alamofire/Alamofire',
      patterns: ['alamofire'],
    ),
    IosDylibEntry(
      label: 'AFNetworking',
      vendor: 'Alamofire',
      description: 'Objective-C 的 HTTP 网络库。',
      url: 'https://github.com/AFNetworking/AFNetworking',
      patterns: ['afnetworking'],
    ),
    IosDylibEntry(
      label: 'SDWebImage',
      vendor: 'SDWebImage',
      description: '异步图片下载与缓存。',
      url: 'https://github.com/SDWebImage/SDWebImage',
      patterns: ['sdwebimage'],
    ),
    IosDylibEntry(
      label: 'Kingfisher',
      vendor: 'onevcat',
      description: 'Swift 的图片下载与缓存库。',
      url: 'https://github.com/onevcat/Kingfisher',
      patterns: ['kingfisher'],
    ),
    IosDylibEntry(
      label: 'RxSwift',
      vendor: 'ReactiveX',
      description: 'Swift 响应式编程库。',
      url: 'https://github.com/ReactiveX/RxSwift',
      patterns: ['rxswift', 'rxcocoa'],
    ),
    IosDylibEntry(
      label: 'SnapKit',
      vendor: 'SnapKit',
      description: 'Swift 的 Auto Layout DSL。',
      url: 'https://github.com/SnapKit/SnapKit',
      patterns: ['snapkit'],
    ),
    IosDylibEntry(
      label: 'Lottie',
      vendor: 'Airbnb',
      description: 'JSON 动画渲染库。',
      url: 'https://github.com/airbnb/lottie-ios',
      patterns: ['lottie'],
    ),
    IosDylibEntry(
      label: 'Realm',
      vendor: 'MongoDB',
      description: '移动端对象数据库。',
      url: 'https://github.com/realm/realm-swift',
      patterns: ['realm'],
    ),
    IosDylibEntry(
      label: 'FMDB',
      vendor: 'ccgus',
      description: 'SQLite 的 Objective-C 封装。',
      url: 'https://github.com/ccgus/fmdb',
      patterns: ['fmdb'],
    ),
    IosDylibEntry(
      label: 'MBProgressHUD',
      vendor: 'jdg',
      description: 'HUD 进度提示组件。',
      url: 'https://github.com/jdg/MBProgressHUD',
      patterns: ['mbprogresshud'],
    ),
    IosDylibEntry(
      label: 'Crashlytics',
      vendor: 'Google',
      description: '崩溃上报 SDK（旧版 Fabric 体系）。',
      url: 'https://firebase.google.com/docs/crashlytics',
      patterns: ['crashlytics', 'fabric.framework'],
    ),
    IosDylibEntry(
      label: 'Sentry',
      vendor: 'Sentry',
      description: '崩溃与性能监控 SDK。',
      url: 'https://docs.sentry.io/platforms/apple/',
      patterns: ['sentry'],
    ),
    IosDylibEntry(
      label: 'AppsFlyer',
      vendor: 'AppsFlyer',
      description: '归因与营销分析 SDK。',
      url: 'https://support.appsflyer.com/hc/en-us',
      patterns: ['appsflyer'],
    ),
    IosDylibEntry(
      label: 'Adjust',
      vendor: 'Adjust',
      description: '归因与营销分析 SDK。',
      url: 'https://help.adjust.com',
      patterns: ['adjust'],
    ),
    IosDylibEntry(
      label: 'OneSignal',
      vendor: 'OneSignal',
      description: '推送与站内消息 SDK。',
      url: 'https://documentation.onesignal.com/docs/ios-sdk-setup',
      patterns: ['onesignal'],
    ),
    IosDylibEntry(
      label: 'Braze',
      vendor: 'Braze',
      description: '用户互动与推送平台。',
      url:
          'https://www.braze.com/docs/developer_guide/platform_integration_guides/swift/initial_sdk_setup/overview/',
      patterns: ['braze', 'appboy'],
    ),
    IosDylibEntry(
      label: 'Amplitude',
      vendor: 'Amplitude',
      description: '产品分析 SDK。',
      url: 'https://www.docs.developer.amplitude.com/analytics/ios/',
      patterns: ['amplitude'],
    ),
    IosDylibEntry(
      label: 'Mixpanel',
      vendor: 'Mixpanel',
      description: '产品分析 SDK。',
      url: 'https://developer.mixpanel.com/docs/swift',
      patterns: ['mixpanel'],
    ),
    IosDylibEntry(
      label: 'Segment',
      vendor: 'Twilio',
      description: '事件管道 SDK。',
      url:
          'https://segment.com/docs/connections/sources/catalog/libraries/mobile/ios/',
      patterns: ['segment'],
    ),
    IosDylibEntry(
      label: 'WebRTC',
      vendor: 'Google',
      description: '实时音视频基础库。',
      url: 'https://webrtc.googlesource.com/src/',
      patterns: ['webrtc'],
    ),
    IosDylibEntry(
      label: 'Agora',
      vendor: 'Agora',
      description: '实时音视频 SDK。',
      url: 'https://docs.agora.io/en/',
      patterns: ['agora', 'agorartc'],
    ),
    IosDylibEntry(
      label: 'Zego',
      vendor: 'ZEGO',
      description: '实时音视频 SDK。',
      url: 'https://docs.zegocloud.com',
      patterns: ['zego'],
    ),
    IosDylibEntry(
      label: 'Protobuf',
      vendor: 'Google',
      description: 'Protocol Buffers 运行时。',
      url: 'https://github.com/protocolbuffers/protobuf',
      patterns: ['protobuf'],
    ),
    IosDylibEntry(
      label: 'BoringSSL / OpenSSL',
      vendor: 'Google / OpenSSL',
      description: 'TLS 实现（部分 SDK 自带）。',
      url: 'https://boringssl.googlesource.com/boringssl/',
      patterns: ['boringssl', 'openssl', 'libssl', 'libcrypto'],
    ),
    IosDylibEntry(
      label: 'Unity',
      vendor: 'Unity',
      description: 'Unity 引擎运行时（UnityFramework）。',
      url: 'https://unity.com',
      patterns: ['unityframework', 'unity.framework'],
    ),
  ];

  /// 分类：`/usr/lib` 与 `/System/Library` 视为系统库。
  static IosDylibKind kindOf(String path, {String? executablePath}) {
    if (executablePath != null && path == executablePath) {
      return IosDylibKind.app;
    }
    if (path.startsWith('/usr/lib/') || path.startsWith('/System/Library/')) {
      return IosDylibKind.system;
    }
    return IosDylibKind.thirdParty;
  }

  static String displayName(String path) {
    var name = path.split('/').last;
    if (name.contains('.')) {
      final parts = name.split('.');
      name = parts.first;
    }
    if (name.isEmpty) name = path;
    return name;
  }

  static IosDylibEntry? match(String path) {
    final lower = path.toLowerCase();
    for (final entry in entries) {
      for (final pattern in entry.patterns) {
        if (lower.contains(pattern)) return entry;
      }
    }
    return null;
  }

  /// 把一条依赖路径解析为展示用的识别结果。
  static IosDylibMatch resolve(String path, {String? executablePath}) {
    final kind = kindOf(path, executablePath: executablePath);
    return IosDylibMatch(
      path: path,
      name: displayName(path),
      kind: kind,
      entry: kind == IosDylibKind.system ? null : match(path),
    );
  }
}
