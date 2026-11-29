/// 报告 JSON 的**版本与顶层键**，只此一处。
///
/// GUI 的报告渲染器与 CLI 的 `--format report` 是两套代码，但契约必须一份：
/// 版本号写两遍迟早会漂（CLI 侧曾把 14 写死，仅靠测试读源码正则对齐）。
///
/// 这里只放**结构**（版本号、合法顶层键），不放判定逻辑 —— 具体字段怎么算
/// 仍由各自的引擎负责。
abstract final class ReportSchema {
  /// 当前报告 schema 版本。改字段语义时必须同时更新契约文件
  /// `docs/contracts/analysis-report-v14.schema.json`。
  static const int version = 14;

  /// 契约里声明过的顶层键（GUI 全量；CLI 只产出其中一部分）。
  static const Set<String> topLevelKeys = {
    'reportSchemaVersion',
    'reportId',
    'generatedAt',
    'analysisRun',
    'inputArtifact',
    'fieldStatus',
    'platformFacts',
    'application',
    'signatureSummary',
    'securitySummary',
    'security',
    'network',
    'splitConsistency',
    'findings',
    'coverage',
    'diagnostics',
    'engineVersions',
    'rulesVersions',
    'limitations',
    'libraries',
    'secrets',
    'dispositions',
    'sbom',
  };

  /// CLI 额外追加的顶层键（GUI 把这两项放在 `application` 里）。
  ///
  /// 契约 `additionalProperties: true`，所以加键本身合法；单独列出来是为了
  /// 让消费者知道「这个键只在 CLI 输出里有」。
  static const Set<String> cliExtraKeys = {
    'permissions',
    'components',
    'producedBy',
  };

  /// 契约文件里 `properties` 声明的全部键（GUI 全量 + CLI 额外 + 元信息）。
  static Set<String> get contractKeys => {
        ...topLevelKeys,
        ...cliExtraKeys,
        'unavailableSections',
      };

  /// CLI 在共享分节里额外带的**嵌套**键路径。
  ///
  /// 其中 `limitations[].code/detail` 是**已知的形状分歧**：GUI 的
  /// `limitations` 是字符串数组（人读句子），CLI 给 `{code, detail}` 对象
  /// （脚本要能分支）。统一成对象需要 schema v15，记在
  /// `docs/contracts/cli-report-alignment.md` 的待办里。
  ///
  /// 顶层额外键在 [cliExtraKeys] 里；嵌套的这些不改变 GUI 语义，只是 CLI 多给
  /// 一点定位信息（文件的绝对路径、归档类型）。
  static const Set<String> cliExtraPaths = {
    'inputArtifact.path',
    'inputArtifact.platform',
    'inputArtifact.archiveType',
    'application.minSdk',
    'application.targetSdk',
    'application.compileSdk',
    'application.debuggable',
    'security.findingCount',
    'security.severityCounts',
    'security.coverage',
    'security.limitations',
    'limitations[].code',
    'limitations[].detail',
  };

  /// CLI 不产出的分节：它没有分析运行记录、字段三态、网络线索这些概念。
  ///
  /// 列出来的意义是「说清没做」，而不是让消费者从缺键反推。
  static const Set<String> cliUnavailableSections = {
    'analysisRun',
    'fieldStatus',
    'platformFacts',
    'signatureSummary',
    'network',
    'splitConsistency',
    'diagnostics',
    'engineVersions',
    'rulesVersions',
  };
}
