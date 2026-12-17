import 'dart:convert';
import 'dart:io';

import 'package:claude_code_as_model/claude_code_as_model.dart';
import 'package:is_claude_code_driver/is_claude_code_driver.dart';
import 'package:test/test.dart';

final secret = 'sk-ant-oat01-${'x' * 95}';

void main() {
  test('loads one credential per file, named for its account', () async {
    final dir = await Directory.systemTemp.createTemp('ccd-cred');
    addTearDown(() => dir.delete(recursive: true));
    File('${dir.path}/nick-claude-team').writeAsStringSync(
      jsonEncode({'kind': 'claude-code-setup-token', 'token': secret}),
    );
    final loaded = await loadCredentials(dir);
    expect(loaded.keys.map((k) => k.name), ['nick-claude-team']);
    expect(loaded.values.single, ClaudeCodeSetupToken.parse(secret));

    File('${dir.path}/Bad Name').writeAsStringSync('{}');
    expect(() => loadCredentials(dir), throwsA(isA<FormatException>()));
  });

  test('names the file whose credential is wrong, never its secret', () async {
    final dir = await Directory.systemTemp.createTemp('ccd-cred');
    addTearDown(() => dir.delete(recursive: true));
    File('${dir.path}/nick-claude-team').writeAsStringSync(
      '{"kind":"claude-code-setup-token","token":"$secret","x":1}',
    );
    expect(
      () => loadCredentials(dir),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          allOf(startsWith('nick-claude-team: '), isNot(contains('x' * 20))),
        ),
      ),
    );
  });
}
