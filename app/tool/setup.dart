// Përshtat dosjet që krijon `flutter create` (iOS dhe Windows).
// Mund të ekzekutohet disa herë pa dëm: dart run tool/setup.dart
import 'dart:io';

void edit(String path, String Function(String) fn) {
  final f = File(path);
  if (!f.existsSync()) return stdout.writeln('U kapërcye: $path');
  final before = f.readAsStringSync(), after = fn(before);
  if (after != before) f.writeAsStringSync(after);
  stdout.writeln('Gati: $path');
}

void main() {
  edit('ios/Runner/Info.plist', (s) {
    const keys = '''
	<key>NSPhotoLibraryUsageDescription</key>
	<string>Që të zgjedhësh fotot për printim dhe që dyqani të ruajë fotot e porosive.</string>
	<key>NSPhotoLibraryAddUsageDescription</key>
	<string>Që dyqani të ruajë fotot e porosive në galeri.</string>
	<key>ITSAppUsesNonExemptEncryption</key>
	<false/>
''';
    if (!s.contains('NSPhotoLibraryUsageDescription')) {
      final i = s.lastIndexOf('</dict>');
      s = s.substring(0, i) + keys + s.substring(i);
    }
    return s
        // Vetëm në këmbë.
        .replaceFirst(RegExp(r'<key>UISupportedInterfaceOrientations</key>\s*<array>.*?</array>', dotAll: true),
            '<key>UISupportedInterfaceOrientations</key>\n\t<array>\n\t\t<string>UIInterfaceOrientationPortrait</string>\n\t</array>')
        .replaceFirst(RegExp(r'<key>CFBundleDisplayName</key>\s*<string>[^<]*</string>'),
            '<key>CFBundleDisplayName</key>\n\t<string>FotoLab KS</string>')
        .replaceFirst(RegExp(r'<key>CFBundleDevelopmentRegion</key>\s*<string>[^<]*</string>'),
            '<key>CFBundleDevelopmentRegion</key>\n\t<string>sq</string>');
  });
  // Vetëm iPhone: App Store nuk kërkon pamje për iPad.
  edit('ios/Runner.xcodeproj/project.pbxproj',
      (s) => s.replaceAll('TARGETED_DEVICE_FAMILY = "1,2";', 'TARGETED_DEVICE_FAMILY = 1;'));
  edit(
      'windows/runner/main.cpp',
      (s) => s
          .replaceFirst(RegExp(r'window\.Create\(L"[^"]*"'), 'window.Create(L"FotoLab KS"')
          .replaceFirst(RegExp(r'Win32Window::Size size\(\d+, \d+\)'), 'Win32Window::Size size(1440, 900)'));
}
