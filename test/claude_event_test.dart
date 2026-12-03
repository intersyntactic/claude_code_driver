import 'package:is_claude_code_driver/src/claude_code_driver.dart';
import 'package:test/test.dart';

import 'fake_claude.dart';

void main() {
  /// A line of a type the driver has no case for, the path that reads the
  /// whole line, holding lists nested [lists] deep inside its object.
  String unknownLine(int lists) =>
      '{"type":"user","x":${'[' * lists}${']' * lists}}';

  test('a line at the JSON depth limit is read, one past it is unreadable', () {
    // The object counts as one level, so 511 lists inside it is 512 levels.
    expect(ClaudeEvent.parse(unknownLine(511), model: haiku), isA<Other>());
    expect(
      ClaudeEvent.parse(unknownLine(512), model: haiku),
      isA<Unreadable>(),
    );
  });
}
