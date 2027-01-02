<p align="center">
  <img src="docs/assets/icon_512.png" width="112" alt="AppInfoTool">
</p>

<h1 align="center">AppInfoTool</h1>

<p align="center">
  Open an app package and see what is actually inside — manifest, permissions, signature,
  native libraries, SDKs, network clues, SBOM, and the evidence behind every verdict.
  <br>
  Android APK / XAPK / APKM / APKS / AAB · iOS IPA · macOS / Windows / Linux
</p>

<p align="center">
  <a href="https://github.com/wongbaye26-dot/appinfotools/releases/latest"><b>Download</b></a>
  ·
  <a href="https://github.com/wongbaye26-dot/appinfotools/issues">Issues</a>
  ·
  <a href="docs/audit/APPINFOTOOL_3.1.0_RELEASE_ACCEPTANCE.md">Acceptance record</a>
  ·
  <a href="README.md">简体中文</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-Dart-02569B?style=flat-square&logo=flutter" alt="Flutter">
  <img src="https://img.shields.io/badge/macOS%20%7C%20Windows%20%7C%20Linux-3.1.0--rc.22-blue?style=flat-square" alt="Platforms">
  <img src="https://img.shields.io/badge/report%20schema-v16-6E56CF?style=flat-square" alt="Schema v16">
  <img src="https://img.shields.io/badge/tests-3%2C372%20passing-3DDC84?style=flat-square" alt="Tests">
  <img src="https://img.shields.io/badge/License-MIT-green?style=flat-square" alt="MIT">
</p>

---

**AppInfoTool** is a local-first package inspector for Android and iOS builds. Drop in an `.apk` or `.ipa` and it lays out the manifest, permissions, components, signature, native libraries, third-party SDKs, network clues, and risk verdicts in one window — with JSON / Markdown / HTML export for the record, and one-click installs through adb or libimobiledevice.

It does not execute samples, does not upload anything, and never turns "could not check" into "looks fine". Every finding points back to a file entry or a rule id.

> Built on [huanfeng/ApkInfoTool](https://github.com/huanfeng/ApkInfoTool): the UI and information architecture were rebuilt, iOS and the security engine were added, and the report contract, SBOM support, CLI, and offline vulnerability matching are new.

<p align="center">
  <img src="docs/prototypes/ui-redesign-v4/renders/00-gallery.png" width="900" alt="UI (V4 design)">
  <br>
  <sub>Design reference (V4 · Paper & Signal). Shipped builds may differ slightly.</sub>
</p>

## What it does

| Area | Capability |
|---|---|
| **Parsing** | Manifest and resources (AXML / `resources.arsc` / binary plist / proto manifest), DEX, ELF, Mach-O, `Assets.car`, APK Signing Block — pure Dart, most fields readable without external tools |
| **Security** | 47 Android and 44 iOS rule ids; P0–P3 plus `UNKNOWN`; each finding carries evidence, location, and a recommendation; coverage is reported per dimension (covered / partial / not covered / not applicable) |
| **Evidence chain** | Finding → Evidence → Artifact → LoadGraph: which file entry, which DEX string, which call site |
| **Permissions** | Android: official descriptions, raw `protectionLevel` bitmask and 24 flags, five risk buckets. iOS: 23 `NS*UsageDescription` keys with risk, cross-checked against actual API usage |
| **Libraries / SBOM** | LibChecker-Rules (3,053 rules, `dataVersion 50`) with 197 bundled SVG icons; component list exports to **CycloneDX 1.5** and **SPDX 2.3**; license declarations from in-package Maven `pom.xml` / npm `package.json` / PyPI `METADATA` feed components and SBOMs (declarations, not a legal conclusion); offline import of upstream `portable-v5.zip` |
| **Privacy** | iOS `PrivacyInfo.xcprivacy` (including required-reason APIs) and declaration-vs-usage comparison; Android sensitive-data clues |
| **Secrets** | Key / token / private-key scanning inside text archive entries; only redacted values plus a hash are written, plaintext needs an explicit action |
| **Network clues** | Static domain / IP / URL / WebSocket extraction; single-layer base64 / base64url / hex / reversed decoding of DEX / Mach-O strings yields "decoded candidates" with encoding and source (candidates only, not proof of runtime access) |
| **Call graph** | Android class-level DEX graph (classes, call sites, top out-degree, sensitive API hits), with 2–4 hop static path queries between classes (capped at 6 hops, simple paths with a budget); iOS ARM64 direct `BL`/`B` calls in the main executable |
| **Signature** | Certificate details without Java: v1 PKCS#7 and v2/v3/v3.1 blocks — DN, serial, validity, algorithms, key size, SHA-256 / SHA-1 / MD5. Real verification only with `apksigner` / `codesign`; missing tools report "unverified", not "invalid" |
| **Diff** | Structural difference between two packages: field level plus set level (permissions, components, native libraries, domains), tri-state, exportable to Markdown / HTML / JSON |
| **Batch analysis** | Select or drop multiple APK / IPA files, run headless analysis in a queue, and summarize package name, version, signer SHA-256, and finding counts per severity; stop / clear and export CSV / JSON / HTML; formats without a security audit show "not audited"; **same-origin clustering** groups by signing certificate / package name (same package with different signers is flagged), and exports carry the group id |
| **Install** | Android over USB or wireless (pairing, split selection, replace / downgrade / test / uninstall-first); iOS via `ideviceinstaller` (install, uninstall, list apps) |
| **Reports** | `schema v16`: field tri-state, findings and evidence, coverage, limitations as `{code, text}`, permission grading, libraries, certificates, SBOM components, offline vulnerability hits; Markdown / JSON / HTML |
| **CLI** | Headless analysis with `json` / `report` / `sarif` / `markdown` / `cyclonedx` / `spdx`, plus `--secrets`, `--call-graph`, `--vuln`, `--ai`; `--fail-on` / `--baseline` for CI gates (exit code 3 on threshold, baseline reports only new or escalated findings) |
| **UI** | Overview / Analysis (11 tabs each for Android and iOS) / Batch analysis / Diff / Install / Settings; light and dark; six fully translated languages |

## Supported formats

| Platform | Format | Notes |
|---|---|---|
| Android | `.apk` `.xapk` `.apkm` `.apks` | Full parsing; split-archive metadata and icons prefer the built-in parser, falling back to `aapt2` only if that fails |
| Android | `.aab` | Permissions, features, components, and `compileSdk` from the proto manifest. **No signature or library identification** (an AAB has no verifiable signature and its DEX layout differs from an APK), and no install entry point |
| iOS | `.ipa` | Bundle, Info.plist, frameworks, signature and provisioning profile, privacy declarations, Mach-O, `Assets.car` icons |

## Download

| Platform | File |
|---|---|
| macOS | `AppInfoTool-<version>-macOS-universal.dmg` (Intel + Apple Silicon) |
| Windows | `AppInfoTool-<version>-Windows-x86_64-Setup.exe` / `.zip` (portable) |
| Linux | `AppInfoTool-<version>-Linux-x86_64.AppImage` |

This is **3.1.0-rc.22**, a release candidate: analysis is complete, while Windows/Linux on-device acceptance and iOS device installs still need confirmation on real machines. See the [acceptance record](docs/audit/APPINFOTOOL_3.1.0_RELEASE_ACCEPTANCE.md).

**macOS:** the build is ad-hoc signed. If Gatekeeper blocks the first launch, right-click → Open, or run:

```bash
xattr -dr com.apple.quarantine "/Applications/AppInfoTool.app"
```

**Windows:** the installer uses Inno Setup and can register file associations; the portable build registers user-level associations on startup (`HKCU`, no admin rights). `UserChoice` is never modified — whether this app becomes the default is yours to decide.

## Quick start

1. Open the app and drop a package in (or use **Open file**).
2. The overview shows identity and a risk posture; **Analysis** opens the details.
3. Switch tabs: manifest, components, permissions, libraries, SBOM, security, secrets, signature, files, diagnostics.
4. For the record, **Export report** (Markdown / JSON / HTML) or export CycloneDX / SPDX straight from the SBOM panel.
5. To install, open **Install**, connect a device over USB or wireless, and watch the log in the same page.
6. To rename, use **Rename file** in the overview header — it defaults to app name + version and works for both APK and IPA.

## CLI

```bash
cd packages/app_analysis
dart run bin/appinfotool_cli.dart <package> [options]
```

| Option | Meaning |
|---|---|
| `--format <fmt>` | `json` (`appinfotool.cli.v1`) / `report` (same schema v16 as the GUI) / `sarif` 2.1.0 / `markdown` / `html` (self-contained page) / `cyclonedx` 1.5 / `spdx` 2.3 |
| `--out <path>` | Write to a file; stdout by default |
| `--rules <path>` | LibChecker rules; defaults to the bundled `assets/libchecker/libchecker_v5.json` |
| `--secrets` | Scan text entries for secrets (redacted values only) |
| `--call-graph` | Class-level call graph summary (top 30, sensitive API hits, one-hop upstream) |
| `--vuln <file>` | Match Maven / npm / PyPI coordinates against a local OSV database (JSON / NDJSON) |
| `--ai` | Run AI analysis (evidence package → model → citation check); needs `--ai-key` or `APPINFOTOOL_AI_KEY` |
| `--ai-provider` / `--ai-model` / `--ai-base-url` | Provider and endpoint (openai / deepseek / gemini / compatible) |
| `--ai-format` / `--ai-out` | `json`, `markdown` or `html`; writes to stdout by default |
| `--compact` / `--quiet` | Non-indented JSON / no stderr summary |
| `--fail-on <level>` | CI gate: `p0` / `p1` / `p2` / `p3` / `any`; exits with code 3 when a finding reaches the threshold (usage error 2, input error 1) |
| `--baseline <file>` | With `--fail-on`: only findings that are new or escalated relative to the baseline count as violations |

```bash
APPINFOTOOL_AI_KEY=sk-... dart run bin/appinfotool_cli.dart app.apk \
    --secrets --ai --ai-provider deepseek --ai-format markdown --ai-out ai.md
```

AI output carries only redacted values and stable ids; when evidence is insufficient the CLI prints an explicit refusal (exit code stays 0, so scripts do not retry it as a transport error).

Budgets: `--secrets` reads at most 200 text entries, 512 KiB each and 8 MiB total; anything skipped is counted in `skippedByBudget` rather than silently truncated.

## Design principles

- **Tri-state, never invented.** A value is extracted, absent, unsupported, or failed — and rendered as such. `UNKNOWN` is kept apart from low risk.
- **Every verdict is replayable.** Findings point at evidence ids that resolve back to file entries and rule ids in the report.
- **Local-first.** Analysis never uploads or phones home; the only outbound requests are an explicit tool download in settings and links you click.
- **Untrusted input gets bounds first.** Archive extraction has budgets, parsers have depth and cycle limits, and over-budget work is marked `partial` with a ratio.
- **Rather unsupported than guessed.** Unsupported modes return stable error codes (deepmap2 in `Assets.car`, `bvx1`, …) instead of a result that merely looks plausible.
- **Signatures trust tools, not wishes.** A missing verifier means "unverified", never "invalid".

## Known limitations

| Limitation | Detail |
|---|---|
| `Assets.car` extraction is about 50% | The remainder are deepmap2 multi-plane variants (`0x02` / `0x03`); four reconstruction strategies were tested against known pixels and none held, so it is reported unsupported |
| Runtime-loaded code is invisible | Anything loaded through `DexClassLoader` is not in the archive and counts as partial coverage |
| Large packages hit scan budgets | Over-budget dimensions are marked `partial` with a ratio (e.g. "266 native libraries, 24 scanned") |
| iOS installs require per-device signing | Enterprise or Ad-Hoc builds work; App Store and decrypted builds do not, and `ideviceinstaller` errors are kept verbatim in the log |
| Verification needs external tools | Without `apksigner` / `codesign`, the result is "unverified" |
| Windows thumbnail handler is opt-in | Disabled by default; enabling writes `HKCU`. Runtime behaviour still needs confirmation on Windows |
| Release candidate, not full device acceptance | Windows/Linux on-device checks and iOS device installs remain manual items |
| **Maximizing the window crashes on Windows** | Upstream embedder bug [flutter#192220](https://github.com/flutter/flutter/issues/192220), unrelated to this project's code; since rc.16 UIA is experimentally disabled (not yet confirmed on real hardware); keep the default window size or resize manually, see [docs/known-issues/WINDOWS_MAXIMIZE_CRASH.md](docs/known-issues/WINDOWS_MAXIMIZE_CRASH.md) |

## Build from source

Requires Flutter (stable) and the platform toolchains.

```bash
git clone https://github.com/wongbaye26-dot/appinfotools.git
cd appinfotools

flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run -d macos      # windows / linux
```

Release builds:

```bash
flutter build macos --release --dart-define=GIT_COMMIT=$(git rev-parse --short HEAD)
flutter build windows --release
flutter build linux --release
```

macOS one-shot build + signature check + DMG: `tool/build_macos.sh`.

### Verification

```bash
flutter analyze
dart format --output=none --set-exit-if-changed lib test packages tool
flutter test                       # 2,329 passed / 25 skipped
for pkg in packages/*/; do (cd "$pkg" && dart analyze && dart test); done
python3 -m unittest tool/acceptance/test_run_acceptance.py
```

Real-sample gate: put APKs / IPAs in `samples/` (or set `APPINFOTOOL_SAMPLES`); tag CI runs the E2E suite for real. Without samples a release is blocked rather than green-by-skip. CI also fetches two public APKs (F-Droid, FFUpdater) and checks their hashes and key findings against `test/samples/manifest.json`.

## Project layout

```
lib/                     App layer (pages, providers, widgets, i18n)
packages/
  analysis_model/        Platform-neutral models and the report contract (schema v16)
  archive_safety/        Safe primitives for untrusted ZIPs (budgets, structure checks)
  apk_parser/            Android parsing (AXML / ARSC / DEX / ELF / Signing Block)
  ipa_parser/            iOS parsing (Mach-O / Assets.car / LZFSE / provisioning)
  app_analysis/          Headless analysis pipeline and CLI
  app_icon_extractor/    Flutter-free icon extraction
windows/thumbnail/       Explorer thumbnail handler (COM DLL + child process)
tool/                    Build, benchmarks, acceptance script, rule sync
test/fixtures/           Fixtures generated by public tools and real artifacts
docs/                    Audits, contracts, architecture notes, design references
```

## Documentation

- [3.1.0 acceptance record (GO / NO-GO with evidence)](docs/audit/APPINFOTOOL_3.1.0_RELEASE_ACCEPTANCE.md)
- [3.1.0 completeness audit (2026-12-17)](docs/audit/APPINFOTOOL_3.1.0_COMPLETENESS_AUDIT_2026-12-17.md)
- [V3 acceptance record (GO / NO-GO with evidence)](docs/audit/APPINFOTOOL_V3_RELEASE_ACCEPTANCE.md)
- [Analysis architecture](docs/architecture/APPINFOTOOL_V3_ANALYSIS_ARCHITECTURE.md)
- [Report contract (v16)](docs/contracts/analysis-report-v16.schema.json)
- [On-device acceptance script](tool/acceptance/README.md)

## Contributing

Issues and PRs are welcome. For parser or security-rule changes, include a reproducible sample and how the expected value was obtained (which tool, which version). Please make sure `flutter analyze`, `dart format`, and the relevant tests pass before submitting.

## Acknowledgements

- Upstream project: [huanfeng/ApkInfoTool](https://github.com/huanfeng/ApkInfoTool) (MIT)
- Library rules: [LibChecker-Rules](https://github.com/LibChecker/LibChecker-Rules) (Apache-2.0), bundled with icons
- This project: [wongbaye26-dot/appinfotools](https://github.com/wongbaye26-dot/appinfotools)

## License

- Upstream project: [huanfeng/ApkInfoTool](https://github.com/huanfeng/ApkInfoTool) (MIT)
- Library rules: [LibChecker-Rules](https://github.com/LibChecker/LibChecker-Rules) (Apache-2.0), bundled with icons
- This project: [wongbaye26-dot/appinfotools](https://github.com/wongbaye26-dot/appinfotools)

Released under the [MIT License](LICENSE), retaining the upstream copyright notice (Copyright © 2024 huanfeng).
