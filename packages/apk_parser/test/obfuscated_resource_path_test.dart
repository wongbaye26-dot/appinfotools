import 'package:apk_parser/src/arsc_parser.dart';
import 'package:test/test.dart';

void main() {
  group('资源条目路径判定', () {
    test('普通资源扩展名仍然接受', () {
      for (final path in [
        'res/mipmap-xxxhdpi/ic_launcher.png',
        'res/drawable/splash.9.png',
        'res/drawable-xhdpi/bg.webp',
        'res/mipmap-anydpi-v26/ic_launcher.xml',
      ]) {
        expect(ArscParser.isValidResourcePath(path), isTrue, reason: path);
      }
    });

    test('混淆后的无扩展名条目也接受', () {
      // AndResGuard / apkprotect 会把 res/ 前缀和扩展名一起去掉；
      // 537de3nnv34-0725.apk 的图标条目就长这样。
      for (final path in [
        'ۉڛڈڸڶنٻھاڎ/7',
        'ېۈڨٸفڱںڔكۅڑڪڕ/7',
        'څڨۋرۏڟٱڜؽڼڙڹ/7.xml',
      ]) {
        expect(ArscParser.isValidResourcePath(path), isTrue, reason: path);
      }
    });

    test('系统文件与非法路径拒绝', () {
      for (final path in [
        'classes.dex',
        'AndroidManifest.xml',
        'resources.arsc',
        '../outside.png',
        '/abs/path.png',
        'res/foo.txt',
        'res/foo bar.png',
        '',
      ]) {
        expect(ArscParser.isValidResourcePath(path), isFalse, reason: path);
      }
    });
  });
}
