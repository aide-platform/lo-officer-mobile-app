import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// ios/Runner/DeviceIntegrity.swift compares the running app with values
/// compiled into it, and a release build blocks on any difference. These
/// tests keep those values in step with Info.plist and the Xcode project, so
/// a change there cannot ship a build that blocks every user.
void main() {
  final swift = File('ios/Runner/DeviceIntegrity.swift').readAsStringSync();
  final plist = File('ios/Runner/Info.plist').readAsStringSync();
  final project = File(
    'ios/Runner.xcodeproj/project.pbxproj',
  ).readAsStringSync();

  String swiftString(String name) =>
      RegExp('static let $name = "([^"]*)"').firstMatch(swift)!.group(1)!;

  Set<String> swiftSet(String name) => RegExp('"([^"]+)"')
      .allMatches(
        RegExp(
          'static let $name: Set<String> = \\[([^\\]]*)\\]',
        ).firstMatch(swift)!.group(1)!,
      )
      .map((m) => m.group(1)!)
      .toSet();

  String? plistString(String key) => RegExp(
    '<key>$key</key>\\s*<string>([^<]*)</string>',
  ).firstMatch(plist)?.group(1);

  Set<String> plistArray(String key) {
    final body = RegExp(
      '<key>$key</key>\\s*<array>(.*?)</array>',
      dotAll: true,
    ).firstMatch(plist)?.group(1);
    if (body == null) return {};
    return RegExp(
      '<string>([^<]*)</string>',
    ).allMatches(body).map((m) => m.group(1)!).toSet();
  }

  test('bundle id and team match the Runner target', () {
    final ids = RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);')
        .allMatches(project)
        .map((m) => m.group(1)!)
        .where((id) => !id.contains('Tests'))
        .toSet();
    expect(ids, {swiftString('expectedBundleId')});
    final teams = RegExp(
      r'DEVELOPMENT_TEAM = ([^;]+);',
    ).allMatches(project).map((m) => m.group(1)!).toSet();
    expect(teams, {swiftString('expectedTeamId')});
  });

  test('Info.plist values match what the app checks', () {
    expect(
      plistString('CFBundleDisplayName'),
      swiftString('expectedDisplayName'),
    );
    expect(
      plistArray('LSApplicationQueriesSchemes'),
      swiftSet('expectedQuerySchemes'),
    );
    expect(
      plistArray('UIBackgroundModes'),
      swiftSet('expectedBackgroundModes'),
    );
    expect(plistString('CFBundleExecutable'), r'$(EXECUTABLE_NAME)');
    expect(swiftString('expectedExecutable'), 'Runner');
  });

  test('Info.plist has none of the keys the app refuses', () {
    final forbidden = RegExp('"([^"]+)"')
        .allMatches(
          RegExp(
            r'static let forbiddenInfoKeys = \[([^\]]*)\]',
          ).firstMatch(swift)!.group(1)!,
        )
        .map((m) => m.group(1)!);
    expect(forbidden, isNotEmpty);
    for (final key in forbidden) {
      expect(plist.contains('<key>$key</key>'), isFalse, reason: key);
    }
  });

  test('Swift knows debug and profile builds, so they never block', () {
    expect(
      project,
      contains(r'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited) DEBUG";'),
    );
    expect(
      project,
      contains(
        r'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited) PROFILE";',
      ),
    );
  });
}
