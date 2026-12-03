import 'package:is_claude_code_driver/src/claude_code_driver.dart';
import 'package:test/test.dart';

import 'fake_claude.dart';

void main() {
  test('a line nested past the JSON depth limit is unreadable', () {
    // An event of no known type is the path that reads the whole line.
    const depth = 5000;
    final line = '{"type":"user","x":${'[' * depth}${']' * depth}}';
    expect(ClaudeEvent.parse(line, model: haiku), isA<Unreadable>());
  });
}
