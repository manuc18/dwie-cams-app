import 'dart:convert';
import 'dart:io';

/// Remove Flutter's dev-only integration-test registration from release Java.
///
/// Flutter 3.48's Gradle plugin omits dev dependencies from the release
/// classpath, but its generated Android registrant still references them.
/// This is a generated, ignored file; questionnaire and study code are not
/// modified by this step.
void main() {
  final metadata =
      jsonDecode(File('.flutter-plugins-dependencies').readAsStringSync())
          as Map<String, dynamic>;
  final plugins =
      (metadata['plugins'] as Map<String, dynamic>)['android'] as List<dynamic>;
  final testPlugin = plugins.cast<Map<String, dynamic>>().where(
    (plugin) => plugin['name'] == 'integration_test',
  );
  if (testPlugin.isEmpty) return;
  if (testPlugin.single['dev_dependency'] != true) {
    throw StateError('integration_test must remain a dev-only dependency');
  }

  final registrant = File(
    'android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java',
  );
  final source = registrant.readAsStringSync();
  const block = '''    try {
      flutterEngine.getPlugins().add(new dev.flutter.plugins.integration_test.IntegrationTestPlugin());
    } catch (Exception e) {
      Log.e(TAG, "Error registering plugin integration_test, dev.flutter.plugins.integration_test.IntegrationTestPlugin", e);
    }
''';
  if (!source.contains(block)) {
    if (source.contains('integration_test')) {
      throw StateError('Unexpected integration_test registrant format');
    }
    return;
  }
  registrant.writeAsStringSync(source.replaceFirst(block, ''));
  stdout.writeln('Excluded dev-only integration_test from release registrant.');
}
