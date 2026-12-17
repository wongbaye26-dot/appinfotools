import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:analysis_model/analysis_model.dart';
import 'package:archive/archive.dart';
import 'package:logging/logging.dart';
import 'package:archive_safety/archive_safety.dart';

import 'container_structure.dart';
import 'icp_filing.dart';
import 'hardening.dart';
import 'manifest_parser.dart';
import 'arsc_parser.dart';
import 'apk_signing_block.dart';
import 'content/maven_manifest.dart';
import 'models.dart';
import 'security/network_security_config.dart';

final _log = Logger('ApkReader');

/// 解析推进到的阶段。
///
/// 用途是向 UI 报告**真实**进度，因此只暴露实际可观测的边界，
/// 不提供虚构的百分比。
enum ApkParseStage {
  /// 打开归档容器（由调用方在 [ApkReader.open] 前后报告）。
  openContainer,

  /// 解析 `AndroidManifest.xml`。
  manifest,

  /// 解析 `resources.arsc` 资源表 —— 通常是耗时最长的一步。
  resources,

  /// 扫描 `lib/` 下的原生库，得到 ABI 列表。
  nativeLibraries,

  /// 全部完成。
  done,
}

/// APK 文件读取和解析的统一入口
class ApkReader {
  Archive? _archive;

  /// 当前打开的归档；未打开时为 `null`。
  Archive? get archive => _archive;

  /// [open] 传进来的路径；[openBytes] 时为 `null`。
  ///
  /// 解析 APK Signing Block 需要随机读文件尾部 —— 归档对象本身不保留原始
  /// 字节（`decodeStream`），所以只能记路径、事后再读两次小范围。
  String? _filePath;

  /// 最近一次 [parse] 的结果。
  ///
  /// 保存它是为了让 [scanHardeningSignals] 能带上 manifest 层的线索 ——
  /// 那一层的信息只有在 manifest 解出来之后才存在。
  ApkMeta? _meta;
  ArscParser? _arscParser;

  /// 最近一次打开时发现的**结构异常**说明；正常时为 `null`。
  ///
  /// 目前只有一项：EOCD 声明的条目数与实际解析出的不一致（被裁剪或拼接的
  /// 归档）。**不拒绝打开** —— 这类不一致在正常打包工具产出的包里几乎不会
  /// 出现，但也不是绝对不可能（某些自研打包器会留下不一致的注释长度），
  /// 因此记为异常供上层参考，而不是直接判死。
  String? structureAnomaly;

  /// 最近一次 [parse] 里 manifest 未能解析的原因；成功时为 `null`。
  ///
  /// [parse] 在「文件里没有 manifest」与「manifest 解析失败」两种情况下都
  /// 返回 `null`，但这两件事的措辞不该一样 —— 前者是事实，后者意味着
  /// 我们没读到。调用方读这个字段来区分。
  String? manifestFailure;

  /// 最近一次 [parse] 里 `resources.arsc` 解析失败的原因；成功或没有该文件
  /// 时为 `null`。
  ///
  /// 与「资源表里没有这一项」分开：`ApkMeta.hasNightMode` 保持 `null` 表示
  /// 「没读到」，而这个字段说明**为什么**没读到。
  String? arscParseFailure;

  /// 最近一次 [open] / [openBytes] 因解压预算被拒绝时的**具体原因**；
  /// 其余情况为 `null`。
  ///
  /// 只返回 `resourceBudgetExceeded` 这个枚举值时，界面只能显示「超出安全
  /// 解压上限」—— 用户既不知道是哪个条目，也不知道超了多少，更没法判断这
  /// 是不是自己那个包本身有问题。这里补上「哪个条目 + 声明/实际多少字节 +
  /// 上限多少」。
  String? budgetFailure;

  /// 打开 APK 文件（ZIP 格式）。
  ///
  /// 返回具体的失败原因而非笼统的 `false`：调用方需要区分
  /// 「不是归档」「归档损坏」「命中解压预算」「IO 失败」。
  Future<ArchiveOpenResult> open(String filePath) async {
    InputFileStream? inputStream;
    budgetFailure = null;
    _filePath = filePath;
    try {
      if (!looksLikeZip(await readArchiveHeader(filePath))) {
        return ArchiveOpenResult.notArchive;
      }
      final length = await File(filePath).length();
      inputStream = InputFileStream(filePath);
      _ledger = BoundedReadLedger(
        maxTotalBytes: ZipBudgetLimits.maxSessionOutputBytes,
      );
      final archive = ZipDecoder().decodeStream(inputStream);
      if (looksStructurallyBroken(archive, length)) {
        _log.warning('open failed: $filePath looks structurally broken');
        _archive = null;
        return ArchiveOpenResult.corrupt;
      }
      final violation = ZipBudget.check(archive);
      if (violation != null) {
        budgetFailure = violation.describe();
        _log.warning('open refused: $filePath — $budgetFailure');
        _archive = null;
        return ArchiveOpenResult.resourceBudgetExceeded;
      }
      // 流式解码拿不到原始字节，改为**只读文件尾部**再找 EOCD —— 读
      // `maxTailBytes`（约 64 KiB）就够，不必把几百 MB 的包读进内存。
      structureAnomaly =
          await _checkEntryCountFromFile(filePath, archive.files.length);
      if (structureAnomaly != null) {
        _log.warning('open: structural anomaly: $structureAnomaly');
      }
      _archive = archive;
      return ArchiveOpenResult.ok;
    } on FileSystemException catch (e) {
      _log.warning('open failed (io): $e');
      return ArchiveOpenResult.ioError;
    } catch (e, stackTrace) {
      _log.warning('open failed: $e\n$stackTrace');
      return ArchiveOpenResult.corrupt;
    } finally {
      inputStream?.closeSync();
    }
  }

  /// 从内存数据打开（用于嵌套 ZIP 场景）
  ArchiveOpenResult openBytes(Uint8List data) {
    budgetFailure = null;
    try {
      if (!looksLikeZip(data)) {
        return ArchiveOpenResult.notArchive;
      }
      _ledger = BoundedReadLedger(
        maxTotalBytes: ZipBudgetLimits.maxSessionOutputBytes,
      );
      final archive = ZipDecoder().decodeBytes(data);
      if (looksStructurallyBroken(archive, data.length)) {
        return ArchiveOpenResult.corrupt;
      }
      final violation = ZipBudget.check(archive);
      if (violation != null) {
        budgetFailure = violation.describe();
        _log.warning('openBytes refused: $budgetFailure');
        _archive = null;
        return ArchiveOpenResult.resourceBudgetExceeded;
      }
      // EOCD 声明的条目数与实际条目数比对（这里手上就有完整字节）。
      structureAnomaly =
          ZipStructure.checkEntryCount(data, archive.files.length);
      if (structureAnomaly != null) {
        _log.warning('openBytes: structural anomaly: $structureAnomaly');
      }
      _archive = archive;
      return ArchiveOpenResult.ok;
    } catch (e, stackTrace) {
      _log.warning('openBytes failed: $e\n$stackTrace');
      return ArchiveOpenResult.corrupt;
    }
  }

  /// 只读文件尾部，比对 EOCD 声明的条目数与实际条目数。
  ///
  /// 供流式路径 [open] 使用：`ZipDecoder().decodeStream` 不保留原始字节，
  /// 但 EOCD 必然位于文件末尾 [ZipStructure.maxTailBytes] 字节以内，因此
  /// 单独读这一小段即可。
  ///
  /// 读不到 EOCD（例如调用方传了个不完整的尾部）时返回 `null` ——
  /// **不把「读不到」当异常**，避免误报。
  Future<String?> _checkEntryCountFromFile(
    String filePath,
    int actualCount,
  ) async {
    RandomAccessFile? raf;
    try {
      final length = await File(filePath).length();
      if (length < ZipStructure.eocdLength) return null;
      final tailLength = length < ZipStructure.maxTailBytes
          ? length
          : ZipStructure.maxTailBytes;

      raf = await File(filePath).open();
      await raf.setPosition(length - tailLength);
      final tail = await raf.read(tailLength);
      return ZipStructure.checkEntryCount(tail, actualCount);
    } catch (e) {
      // 读尾部失败只是少了一项检查，不该让整个打开流程失败。
      _log.warning('_checkEntryCountFromFile failed: $e');
      return null;
    } finally {
      await raf?.close();
    }
  }

  /// 解析 APK 基础信息。
  ///
  /// [onStage] 在每个阶段**开始时**被调用，用于向调用方报告真实进度。
  ///
  /// 刻意不提供百分比：各阶段耗时分布极不均匀（`resources.arsc` 通常占绝大
  /// 部分），编一个百分比只会误导用户。阶段本身就是最细的可信粒度。
  /// 读取当前归档里的 Maven 坐标（含同目录 `pom.xml` 的许可证声明）。
  ///
  /// 与 [parse] 分开：只需要坐标与许可证时不必解析清单 / 资源表 / 签名。
  /// 未打开归档时返回空列表。
  List<MavenArtifact> readMavenArtifacts() {
    final archive = _archive;
    if (archive == null) return const [];
    return _readMavenArtifacts(archive);
  }

  /// 读取 `META-INF/maven/**/pom.properties` 与同目录 `pom.xml` 的许可证。
  ///
  /// 这些文件很小（通常几十字节），但路径与数量都来自归档 —— 因此逐条走
  /// `ZipBudget.readEntry`（有界），并给总数设上限。
  List<MavenArtifact> _readMavenArtifacts(Archive archive) {
    final result = <MavenArtifact>[];
    for (final file in archive.files) {
      if (result.length >= maxMavenArtifacts) break;
      final name = file.name;
      if (!name.startsWith('META-INF/maven/') ||
          !name.endsWith('/pom.properties')) {
        continue;
      }
      final read =
          ZipBudget.readEntry(file, maxBytes: 64 * 1024, ledger: _ledger);
      final bytes = read.bytes;
      if (bytes == null) continue;
      final text = String.fromCharCodes(bytes);
      final props = MavenPomLicenseParser.parseProperties(text);
      // 路径兜底：`META-INF/maven/<groupId>/<artifactId>/pom.properties`
      final segments = name.split('/');
      final groupId = props['groupId'] ??
          (segments.length >= 5 ? segments[segments.length - 3] : '');
      final artifactId = props['artifactId'] ??
          (segments.length >= 5 ? segments[segments.length - 2] : '');
      if (groupId.isEmpty || artifactId.isEmpty) continue;
      result.add(MavenArtifact(
        groupId: groupId,
        artifactId: artifactId,
        version: props['version'],
        path: name,
        licenses: _readMavenLicenses(archive, name),
      ));
    }
    result.sort((a, b) {
      final byGroup = a.groupId.compareTo(b.groupId);
      return byGroup != 0 ? byGroup : a.artifactId.compareTo(b.artifactId);
    });
    return result;
  }

  /// 读取与 `pom.properties` 同目录的 `pom.xml` 里的 `<licenses>` 声明。
  ///
  /// 没打包 `pom.xml` 时返回空列表（不是「无许可证」）。读取同样受本次
  /// 会话的 [BoundedReadLedger] 约束。
  List<String> _readMavenLicenses(Archive archive, String propertiesPath) {
    final pomPath = propertiesPath.replaceFirst(
      RegExp(r'/pom\.properties$'),
      '/pom.xml',
    );
    if (pomPath == propertiesPath) return const [];
    final pomFile = archive.findFile(pomPath);
    if (pomFile == null) return const [];
    final read = ZipBudget.readEntry(
      pomFile,
      maxBytes: MavenArtifactReader.maxPomXmlBytes,
      ledger: _ledger,
    );
    final bytes = read.bytes;
    if (bytes == null) return const [];
    final text = utf8.decode(bytes, allowMalformed: true);
    return MavenPomLicenseParser.parse(text);
  }

  /// 最多读多少份 `pom.properties`。一个正常包通常是个位数；上限只防畸形归档。
  static const int maxMavenArtifacts = 200;

  /// 资源表头是否是 `RES_TABLE_TYPE`（0x0002）且 headerSize 为 12。
  ///
  /// 只做头部两字段检查：完整校验属于解析器；这里回答的是「这份字节像不像
  /// 资源表」，用来决定要不要换一条读取路径。
  static bool _looksLikeArscTable(Uint8List bytes) {
    if (bytes.length < 12) return false;
    final type = bytes[0] | (bytes[1] << 8);
    final headerSize = bytes[2] | (bytes[3] << 8);
    return type == 0x0002 && headerSize >= 12 && headerSize <= 0x200;
  }

  /// manifest 不可用时，从 `resources.arsc` 的包名给出**部分结果**。
  ///
  /// 恶意/加固包经常把 manifest 破坏成不可解析的字节（本例根 manifest 的
  /// string pool 标识是 0x7ff4）。此时仍应拿到包名并继续审计 DEX，而不是
  /// 整包拒绝；`manifestParseFailure` 会明确标出「清单没读到」。
  ApkMeta? _fallbackFromResources(String reason) {
    final archive = _archive;
    if (archive == null) return null;
    final arscFile = archive.findFile('resources.arsc');
    if (arscFile == null) return null;
    final read = ZipBudget.readEntry(arscFile, ledger: _ledger);
    if (!read.isOk || read.bytes == null) return null;
    final parser = ArscParser(read.bytes!);
    if (parser.parseFailure != null) return null;
    final packageName = parser.packageName;
    if (packageName == null || packageName.isEmpty) return null;
    _arscParser = parser;
    final meta = ApkMeta()
      ..packageName = packageName
      ..manifestParseFailure = reason;
    _resolveLabel(meta);
    _resolveIconPaths(meta);
    meta.locales = parser.getLocales().toList();
    meta.densities = parser.getDensities().toList();
    meta.hasNightMode = parser.hasNightModeResources;
    meta.uiModeTypes = parser.getUiModeTypes();
    meta.icpFilings = IcpFilingScanner.scan(parser.globalStringPool);
    meta.signingSchemes = _readSigningSchemes();
    meta.hasV1Signature = _detectV1Signature();
    _meta = meta;
    return meta;
  }

  /// 清单开头若是一个超大未知 chunk（加固包的零填充块），跳过它读后面一段。
  Uint8List? _manifestTailAfterLeadingPadding(Uint8List manifest, int cap) {
    if (manifest.length < 16) return null;
    final data = ByteData.sublistView(manifest);
    final chunkType = data.getUint16(8, Endian.little);
    final chunkSize = data.getUint32(12, Endian.little);
    const known = {0x0001, 0x0180, 0x0100, 0x0102, 0x0103, 0x0104, 0x0105};
    if (known.contains(chunkType) || chunkSize <= manifest.length) return null;
    final skipTo = 8 + chunkSize;
    final tail = readLocalEntrySlice(
      _filePath!,
      'AndroidManifest.xml',
      maxBytes: 8 * 1024 * 1024,
      skipBytes: skipTo,
    );
    if (tail == null || tail.length < 8) return null;
    // 后面这一段自带字符串池，但缺 AXML 文件头；补一个尺寸正确的头，
    // 解析器只读 chunk 序列，不依赖头里的总长度。
    final size = tail.length + 8;
    final out = Uint8List(size);
    final view = ByteData.sublistView(out);
    view.setUint16(0, 0x0003, Endian.little);
    view.setUint16(2, 0x0008, Endian.little);
    view.setUint32(4, size, Endian.little);
    out.setRange(8, size, tail);
    return out;
  }

  Future<ApkMeta?> parse({void Function(ApkParseStage stage)? onStage}) async {
    final archive = _archive;
    if (archive == null) return null;

    // 1. 读取并解析 AndroidManifest.xml
    onStage?.call(ApkParseStage.manifest);
    final manifestFile = archive.findFile('AndroidManifest.xml');
    if (manifestFile == null) {
      // 「文件里没有」与「我们没读到」要分得开：两者都会让 parse 返回 null，
      // 但原因不同，报告里的措辞也该不同。
      manifestFailure = 'AndroidManifest.xml not found in the archive';
      return _fallbackFromResources(manifestFailure!);
    }
    // **有界前缀读取**（V3.1.1）：清单被零填充到几十甚至几百 MB 是加固包的
    // 常见形态（实测样本声明 52 MB / 441 MB，压缩后仅 59 KB / 958 KB）。
    // 完整解压会把峰值内存交给攻击者；解析只需要开头，因此按前缀读。
    // 32 MiB 足够覆盖真实清单（实测最大的正常清单 < 2 MiB）；再大只会
    // 在 Windows 上把峰值内存推高，而填充块的真实长度靠声明值即可跳过，
    // 不需要先把它读进内存。
    const manifestPrefixBytes = 32 * 1024 * 1024;
    var manifestRead = readEntryPrefix(
      manifestFile,
      maxBytes: manifestPrefixBytes,
      ledger: _ledger,
    );
    if (!manifestRead.isOk) {
      // 本地头加密位被伪造时 `archive` 会先「解密」再解压，结果必然是坏流。
      // 回退到按本地头直接读原始 deflate —— 中央目录才是权威元数据，
      // 只要字节真能解出 AXML，就说明加密位是假的。
      final raw = readLocalEntryPrefix(
        _filePath!,
        'AndroidManifest.xml',
        maxBytes: manifestPrefixBytes,
      );
      if (raw != null) {
        manifestRead = BoundedEntryRead.ok(raw);
      }
    }
    if (!manifestRead.isOk) {
      manifestFailure = 'AndroidManifest.xml was refused: '
          '${manifestRead.failure?.describe()}';
      _log.warning('parse: $manifestFailure');
      return _fallbackFromResources(manifestFailure!);
    }
    var rawManifestBytes = manifestRead.bytes!;
    var manifestBytes =
        rawManifestBytes.buffer.lengthInBytes == rawManifestBytes.length
            ? rawManifestBytes
            : Uint8List.fromList(rawManifestBytes);
    // 前导填充块：AXML 头之后直接跟一个未知类型、尺寸超过我们读取上限的
    // chunk（实测 quye1 是 440 MB 全零块），真实清单从该块之后才开始。
    // 这里按块头跳过它再读后面这一段，避免为了 440 MB 填充把内存交出去。
    final tail = _manifestTailAfterLeadingPadding(
      manifestBytes,
      manifestPrefixBytes,
    );
    if (tail != null) {
      rawManifestBytes = tail;
      manifestBytes = tail;
    }
    final meta = ManifestParser.parse(manifestBytes);
    if (meta.manifestUnparsed) {
      manifestFailure = 'AndroidManifest.xml could not be parsed: '
          '${meta.manifestParseFailure}';
      return _fallbackFromResources(manifestFailure!);
    }
    manifestFailure = null;
    // 记下来供 scanHardeningSignals 使用 —— manifest 层的加固线索只能在
    // 解析之后才有，而那个方法是在 parse 之后被调用的。
    _meta = meta;

    // 1.2 Maven 坐标（`META-INF/maven/**/pom.properties`）。
    //
    // DEX 里只有类名，**没有版本**；而用 Maven 构建的 SDK 常把这份文件打进
    // 包里，里面是精确的 groupId / artifactId / version。它是「这个 SDK 是
    // 哪个版本」唯一可靠的静态来源（Gradle 默认不打包，需要显式配置）。
    meta.mavenArtifacts = _readMavenArtifacts(archive);

    // 1.5 APK Signing Block（v2 / v3 签名方案）。
    //
    // **失败不阻断解析**：这一段回答的是「有没有 v2+ 签名块」，
    // 读不出来时记下原因即可 —— 基本信息与安全分析都不该因此拿不到。
    meta.signingSchemes = _readSigningSchemes();
    if (meta.signingSchemes != null && !meta.signingSchemes!.parsed) {
      _log.warning('signing block: ${meta.signingSchemes!.failure}');
    }
    // v1 是**另一件事**：签名块只回答「有没有 v2+」，未签名的包同样没有 v2+。
    // 不看 META-INF 就无法把「只有 v1」与「根本没签名」分开。
    meta.hasV1Signature = _detectV1Signature();

    // 2. 读取并解析 resources.arsc
    onStage?.call(ApkParseStage.resources);
    final arscFile = archive.findFile('resources.arsc');
    if (arscFile != null) {
      // 确保 arscBytes 是独立的 Uint8List（而非底层 ZIP 缓冲区的 view），
      // 避免 ByteDataReader 操作时因 buffer offset 不一致导致 RangeError。
      final arscRead = ZipBudget.readEntry(arscFile, ledger: _ledger);
      if (!arscRead.isOk) {
        arscParseFailure = 'resources.arsc was refused: '
            '${arscRead.failure?.describe()}';
        _log.warning('parse: $arscParseFailure');
      }
      var rawArscBytes = arscRead.bytes ?? Uint8List(0);
      // 有加固包让 archive 库按错误的本地头算出数据起点：读出来是 1.6 MB
      // 的垃圾（首字节 0x02 后面不是 table header）。发现头部不像资源表时
      // 按本地文件头重读一次 —— 这条路径只多做一次 IO，不会静默接受垃圾。
      if (!_looksLikeArscTable(rawArscBytes) && _filePath != null) {
        final direct = readLocalEntrySlice(
          _filePath!,
          'resources.arsc',
          maxBytes: 64 * 1024 * 1024,
        );
        if (direct != null && _looksLikeArscTable(direct)) {
          rawArscBytes = direct;
        }
      }
      final arscBytes = rawArscBytes.buffer.lengthInBytes == rawArscBytes.length
          ? rawArscBytes
          : Uint8List.fromList(rawArscBytes);
      final parser = ArscParser(arscBytes);
      if (parser.parseFailure != null) {
        // 资源表读不出来不影响基本信息，但要把原因记下来 ——
        // 「资源表解析失败」与「资源表里没有这一项」是两件事。
        arscParseFailure = parser.parseFailure;
        _log.warning('arsc parse failed: ${parser.parseFailure}');
      } else {
        _arscParser = parser;
        _resolveLabel(meta);
        _resolveIconPaths(meta);
        meta.locales = parser.getLocales().toList();
        meta.densities = parser.getDensities().toList();
        // 只有资源表真的解析成功了才设这两项 —— 保持 `null` 表示「没读到」，
        // 免得把「资源表解析失败」呈现成「没有夜间资源」。
        meta.hasNightMode = parser.hasNightModeResources;
        meta.uiModeTypes = parser.getUiModeTypes();
        // ICP 备案号：只能从字符串池里找（manifest 里没有标准字段）。
        // 放在这一支里是因为它要用刚解析好的字符串池 —— 没读到资源表就没有。
        meta.icpFilings = IcpFilingScanner.scan(parser.globalStringPool);
        // 网络安全配置：声明了它之后 `usesCleartextTraffic` 就被平台忽略，
        // 明文策略完全由这份 XML 决定。必须真的打开它，否则规则 D 在
        // 真实包上要么误报、要么静默失效（实测 3/5 个真实包属于这种情况）。
        _resolveNetworkSecurityConfig(meta);
      }
    }

    // 3. 扫描 lib/ 目录获取 native codes
    onStage?.call(ApkParseStage.nativeLibraries);
    meta.nativeCodes = _scanNativeCodes();

    onStage?.call(ApkParseStage.done);
    return meta;
  }

  ArscParser? get arscParser => _arscParser;

  /// 收集容器结构信息（DEX 数量、原生库、ABI、顶层目录、解压后总字节数）。
  ///
  /// 需要在 [open] 之后调用；未打开时返回空结构。
  ContainerStructure collectStructure() {
    final archive = _archive;
    if (archive == null) return const ContainerStructure();
    return ContainerStructureCollector.collect(archive);
  }

  /// 扫描容器结构，收集可解释的加固线索。
  ///
  /// 需要在 [open] 之后调用；未打开时返回空列表。
  ///
  /// 只观察结构事实（DEX 分片与头部、原生库命名、assets 布局、资源表），
  /// **不做厂商判定** —— 见 [HardeningSignal] 的说明。
  List<HardeningObservation> scanHardeningSignals() {
    final archive = _archive;
    if (archive == null) return const [];

    return [
      // 容器层的结构事实（条目名、DEX、SO、资源表）。
      ...HardeningScanner.scan(archive),
      // manifest 层的结构事实（非标准 AXML 布局）。
      //
      // 与容器层分开是因为它们来自不同的解析阶段：容器层只看条目名，
      // 这一层要先把 manifest 解出来。两处的判据都是「正常构建流程不会
      // 产出这个结构」，与具体是哪家的加固器无关。
      // 字符串版与结构化版**按下标一一对应**（`manifest_parser` 同时填两份）。
      for (final (i, evidence)
          in (_meta?.manifestLayoutAnomalies ?? const <String>[]).indexed)
        HardeningObservation(
          HardeningSignal.manifestLayoutAnomaly,
          evidence,
          note: i < (_meta?.manifestLayoutNotes.length ?? 0)
              ? _meta!.manifestLayoutNotes[i]
              : null,
        ),
    ];
  }

  /// 本次打开期间的**共享**读取预算（V2.4.12）。
  ///
  /// 同一个归档里的所有条目共用一个 ledger —— 否则「几千个条目各自在限额内、
  /// 加起来几十 GiB」就没人管。每次 `open` / `openBytes` 重置。
  BoundedReadLedger _ledger = BoundedReadLedger(
    maxTotalBytes: ZipBudgetLimits.maxSessionOutputBytes,
  );

  Uint8List? readFile(String fileName) {
    final file = _archive?.findFile(fileName);
    if (file == null) return null;
    // **两道闸**：声明值 + 实际产出。中央目录可以撒谎 —— 实测把 100 MiB 条目的
    // CD `uncompressedSize` 改成 1024，`ZipBudget.check` 会放行。见
    // `ZipBudget.readEntry` 的注释（含「峰值内存仍不受限」这条已知局限）。
    final read = ZipBudget.readEntry(file, ledger: _ledger);
    if (!read.isOk) {
      _log.warning('readFile refused: ${read.failure?.describe()}');
      return null;
    }
    return read.bytes;
  }

  /// 只读条目**开头**最多 [maxBytes] 字节。
  ///
  /// 用途是「只看文件头」的场景（载荷嗅探只要前 4 KiB）。**不要**用它读取
  /// 需要完整内容的条目 —— 它不保证内容完整。
  ///
  /// 存在的理由是省掉无谓的解压：`readFile` 会把整条条目解压出来，
  /// 而 `assets/` 下的资源包动辄 8 MiB —— 64 条就是 512 MiB 的纯浪费。
  /// `HardeningScanner` 早在 V2.4.12 就踩过同一个坑（343 MB 的包
  /// 30ms → 896ms），这里补齐同一纪律。
  ///
  /// 与 [readFile] 共用同一个 [_ledger]，因此前缀读取同样计入本次会话预算。
  Uint8List? readFilePrefix(String fileName, {required int maxBytes}) {
    final file = _archive?.findFile(fileName);
    if (file == null) return null;
    if (maxBytes <= 0) return Uint8List(0);
    final read = readEntryPrefix(file, maxBytes: maxBytes, ledger: _ledger);
    final bytes = read.bytes;
    if (bytes == null) {
      _log.warning('readFilePrefix refused: ${read.failure?.describe()}');
      return null;
    }
    return bytes;
  }

  List<String> listFiles({String? extension}) {
    final files = _archive?.files ?? [];
    final lowerExt = extension?.toLowerCase();
    return files
        .where((f) => f.isFile)
        .map((f) => f.name)
        .where(
            (name) => lowerExt == null || name.toLowerCase().endsWith(lowerExt))
        .toList();
  }

  /// 列出匹配扩展名的条目及其**声明的**解压后尺寸。
  ///
  /// 存在的理由是**预算必须在读取之前判定** —— 读进来才知道大小就已经晚了，
  /// 那正是「先分配再检查」的老问题。尺寸取自 ZIP 头部（`ZipFile.size`），
  /// 因此是**声明值**：少报时无法阻止分配，只能读完复核（与归档层的取舍一致）。
  List<({String name, int size})> listFilesWithSize({String? extension}) {
    final files = _archive?.files ?? [];
    final lowerExt = extension?.toLowerCase();
    return [
      for (final file in files)
        if (file.isFile &&
            (lowerExt == null || file.name.toLowerCase().endsWith(lowerExt)))
          (name: file.name, size: file.size),
    ];
  }

  /// 归档条目的**平台无关事实表**（一次遍历，不读内容）。
  ///
  /// 这是 `AndroidArtifactInventoryScanner` / `PayloadProbe` 的输入：它们
  /// 需要「有哪些条目、多大、是不是目录」，但**不需要**解压内容。目录条目
  /// 一并返回（`isDirectory = true`）—— 「清单只收文件」的口径由清单层决定，
  /// 事实层不做取舍。
  ///
  /// 压缩字段的说法：
  /// - `compressedBytes` 取自中央目录声明的压缩大小；拿不到时为 `null`
  ///   （目录条目、非 ZIP 来源），**不**拿 `sizeBytes` 冒充；
  /// - `compressionMethod` 是 ZIP 方法号（0 stored / 8 deflate / 12 bzip2）。
  ///   优先读 `ZipFile` 里的**原始方法号**；退而用 `ArchiveFile.compression`
  ///   时只映射 deflate/bzip2 —— `none` 既可能是 stored，也可能是未登记的
  ///   压缩方法（解码器把未知方法也归成 `none`），映射成 0 就是猜；
  /// - 目录条目没有可压缩内容，两个字段都给 `null`，免得下游把 0 当成
  ///   「压缩率 0」参与比值计算。
  ///
  /// 需要在 [open] / [openBytes] 之后调用；未打开时返回空列表。
  List<ContainerEntryFact> entryFacts() {
    final archive = _archive;
    if (archive == null) return const [];
    final facts = <ContainerEntryFact>[];
    for (final file in archive.files) {
      final isDirectory = file.isDirectory;
      facts.add(ContainerEntryFact(
        path: normalizeArchivePath(file.name),
        sizeBytes: file.size,
        compressedBytes: isDirectory ? null : _compressedBytesOf(file),
        compressionMethod: isDirectory ? null : _compressionMethodOf(file),
        isDirectory: isDirectory,
      ));
    }
    return facts;
  }

  /// 中央目录声明的压缩大小；非 ZIP 来源或读不到时为 `null`。
  int? _compressedBytesOf(ArchiveFile file) {
    final raw = file.rawContent;
    if (raw is ZipFile) return raw.compressedSize;
    return null;
  }

  /// ZIP 压缩方法号；读不到**确切**值时 `null`（见 [entryFacts] 的说明）。
  int? _compressionMethodOf(ArchiveFile file) {
    final raw = file.rawContent;
    if (raw is ZipFile) {
      final method = raw.header?.compressionMethod;
      // 99 是 AES 加密条目的「方法占位符」，真实方法在 AES extra field 里，
      // 由 `ZipFile` 解进了 `compressionMethod` 枚举 —— 只有非 99 时原始号
      // 才是方法号。
      if (method != null && method != ZipFile.zipCompressionAexEncryption) {
        return method;
      }
      return _methodFromCompression(raw.compressionMethod);
    }
    return _methodFromCompression(file.compression);
  }

  static int? _methodFromCompression(CompressionType? type) {
    return switch (type) {
      CompressionType.deflate => 8,
      CompressionType.bzip2 => 12,
      // `none` 与「未知方法」不可区分，`null` / 未知 ⇒ 不猜。
      _ => null,
    };
  }

  void _resolveLabel(ApkMeta meta) {
    final parser = _arscParser;
    if (parser == null) return;

    if (meta.label != null && meta.label!.startsWith('@res/0x')) {
      final resId = int.tryParse(meta.label!.substring(7), radix: 16);
      if (resId != null) {
        final resolved = parser.getStringValue(resId);
        if (resolved != null) meta.label = resolved;

        for (final locale in parser.getLocales()) {
          final localizedLabel = parser.getStringValue(resId, locale: locale);
          if (localizedLabel != null) {
            meta.labels[locale] = localizedLabel;
          }
        }
      }
    }
  }

  void _resolveIconPaths(ApkMeta meta) {
    final parser = _arscParser;
    if (parser == null) return;

    final iconRef = meta.applicationIcon;
    if (iconRef == null || !iconRef.startsWith('@res/0x')) return;

    final resId = int.tryParse(iconRef.substring(7), radix: 16);
    if (resId == null) return;

    final paths = parser.getAllFilePaths(resId);
    // 资源表里的字符串不保证真在归档里（混淆器改过名、字符串池共用等）。
    // 只保留能打开到的条目 —— 下游 `loadIcon` 会直接按路径读取，留下不存在的
    // 路径只会让候选全灭。
    final existing = _archive?.files
            .where((file) => file.isFile)
            .map((file) => file.name)
            .toSet() ??
        const <String>{};
    for (final entry in paths) {
      if (existing.contains(entry.value)) {
        meta.iconPaths[entry.key] = entry.value;
      }
    }
  }

  /// 归档里是否带 **v1（JAR）签名材料**。
  ///
  /// v1 签名由两件套构成：`META-INF/<name>.SF`（清单摘要）与
  /// `META-INF/<name>.RSA|.DSA|.EC`（签名块）。**两件都要，且必须同名** ——
  /// 只有一个 `.SF` 不成其为签名，随便塞一个同名块也不算。
  ///
  /// 只认 `META-INF/` **顶层**：平台只在那里找，`META-INF/sub/x.SF` 不生效，
  /// 把它算进来会给出平台不认的结论。
  ///
  /// 返回值恒为 `true` / `false`（归档表已经打开，这个问题总能回答）。
  bool _detectV1Signature() {
    final files = _archive?.files ?? const [];
    final blocks = <String>{};
    final manifests = <String>{};
    for (final file in files) {
      if (!file.isFile) continue;
      final name = file.name.toUpperCase();
      if (!name.startsWith('META-INF/')) continue;
      final rest = name.substring('META-INF/'.length);
      // 顶层条目才生效。
      if (rest.isEmpty || rest.contains('/')) continue;
      if (rest.endsWith('.SF')) {
        manifests.add(rest.substring(0, rest.length - 3));
      } else if (rest.endsWith('.RSA') ||
          rest.endsWith('.DSA') ||
          rest.endsWith('.EC')) {
        blocks.add(rest.substring(0, rest.lastIndexOf('.')));
      }
    }
    for (final stem in manifests) {
      if (blocks.contains(stem)) return true;
    }
    return false;
  }

  /// 读 APK Signing Block。返回 `null` 表示**没法读**（不是「没有签名」）。
  ///
  /// 走两次有界读：先读 EOCD（尾部 ≤64 KiB），再按需读签名块本身。
  /// 不把整份文件读进内存 —— 真实 APK 有几百 MB。
  ApkSigningSchemes? _readSigningSchemes() {
    final path = _filePath;
    if (path == null) return null;
    RandomAccessFile? raf;
    try {
      raf = File(path).openSync();
      final length = raf.lengthSync();
      return parseApkSigningBlock(
        fileLength: length,
        read: (offset, count) {
          // 边界钳制：任何越界都返回空，由解析器报「读不到」，
          // 而不是让 RangeError 冒到这里。
          if (offset < 0 || count <= 0 || offset + count > length) {
            return Uint8List(0);
          }
          raf!.setPositionSync(offset);
          return raf.readSync(count);
        },
      );
    } catch (e) {
      _log.warning('read signing block failed: $e');
      return ApkSigningSchemes.unreadable('I/O error: $e');
    } finally {
      raf?.closeSync();
    }
  }

  /// 展开 `<application android:networkSecurityConfig>` 指向的 XML。
  ///
  /// 链路：资源 id → `resources.arsc` 里的文件路径 → 归档条目 → AXML。
  /// **每一步都可能失败**，而失败必须被记下来：`ApkMeta.networkSecurityConfigInfo`
  /// 的 `failure` 非空即表示「声明了但没读到」，与「没声明」（`null`）
  /// 是两件事，规则引擎与界面都要能分辨。
  void _resolveNetworkSecurityConfig(ApkMeta meta) {
    final resId = meta.networkSecurityConfigResId;
    if (resId == null) return;
    final parser = _arscParser;
    final archive = _archive;
    if (parser == null || archive == null) return;

    final path = parser.getFilePath(resId);
    if (path == null) {
      meta.networkSecurityConfigInfo = NetworkSecurityConfigInfo(
        path: '@res/0x${resId.toRadixString(16)}',
        failure: 'the resource id does not resolve to a file path',
      );
      return;
    }

    final entry = archive.findFile(path);
    if (entry == null) {
      meta.networkSecurityConfigInfo = NetworkSecurityConfigInfo(
        path: path,
        failure: 'the resolved path is not present in the archive',
      );
      return;
    }
    // 与 manifest 一样走**有界读取**：这条 XML 同样可以被零填充撑大。
    final read = ZipBudget.readEntry(entry, ledger: _ledger);
    if (!read.isOk) {
      meta.networkSecurityConfigInfo = NetworkSecurityConfigInfo(
        path: path,
        failure: 'the entry was refused: ${read.failure?.describe()}',
      );
      return;
    }
    meta.networkSecurityConfigInfo =
        parseNetworkSecurityConfig(read.bytes, path: path);
  }

  List<String> _scanNativeCodes() {
    final archive = _archive;
    if (archive == null) return [];

    final abis = <String>{};
    for (final file in archive.files) {
      if (!file.isFile) continue;
      final name = file.name;
      if (name.startsWith('lib/')) {
        final parts = name.split('/');
        if (parts.length >= 3) {
          abis.add(parts[1]);
        }
      }
    }
    return abis.toList()..sort();
  }

  void close() {
    _archive?.clearSync();
    _archive = null;
    _arscParser = null;
  }
}
