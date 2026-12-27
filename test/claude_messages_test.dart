import 'dart:convert';

import 'package:claude_code_as_model/claude_code_as_model.dart' as claude_code;
import 'package:is_claude_code_driver/src/claude_messages.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:test/test.dart';

void main() {
  ToolCall called(String id) => ToolCall(
    id: ToolCallId.parse(id)!,
    name: CalledToolName.fromSent('fetch_page'),
    input: ToolInput.parse(jsonEncode({'url': id}))!,
  );
  ToolAnswered answered(String id) =>
      ToolAnswered(callId: ToolCallId.parse(id)!, result: ToolRan('page $id'));
  final step1 = <ModelInputItem>[
    const UserSaid('read two pages'),
    AgentCalledTools(text: '', calls: [called('toolu_a')]),
    answered('toolu_a'),
  ];
  final step2 = [
    ...step1,
    AgentCalledTools(text: '', calls: [called('toolu_b')]),
    answered('toolu_b'),
  ];
  List<Object?> types(claude_code.ClaudeMessage message) => [
    for (final block in message.content)
      if (block case {'type': final String type}) type,
  ];

  test('every message of tool results ends with the end-of-results block', () {
    final messages = messagesOf(step2);
    for (final i in [2, 4]) {
      expect(types(messages[i]), ['tool_result', 'text']);
      expect(messages[i].content.last, {
        'type': 'text',
        'text': endOfToolResultsLine,
      });
    }
  });

  test('a step repeats the step before it exactly, so the cache matches', () {
    final before = messagesOf(step1);
    final after = messagesOf(step2);
    expect(
      jsonEncode(after.take(before.length).map((m) => m.content).toList()),
      jsonEncode(before.map((m) => m.content).toList()),
    );
  });

  test('no block when the person speaks after the results', () {
    final messages = messagesOf([...step1, const UserSaid('and then?')]);
    expect(types(messages.last), ['tool_result', 'text']);
    expect(messages.last.content.last, {'type': 'text', 'text': 'and then?'});
  });

  test('refuses a turn defining tools known by name alone', () {
    expect(
      () => messagesOf([
        const UserSaid('hi'),
        NamedToolsDefined([ToolName.parse('fetch_page')!]),
      ]),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          'item 1: this driver offers no tool by name alone',
        ),
      ),
    );
  });

  test('sends a tool result\'s images after its text, in order', () {
    final png = ToolImage.fromBytes(const [
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
    ])!;
    final jpeg = ToolImage.fromBytes(const [0xFF, 0xD8, 0xFF, 0xE0])!;
    final messages = messagesOf([
      const UserSaid('look'),
      AgentCalledTools(text: '', calls: [called('toolu_a')]),
      ToolAnswered(
        callId: ToolCallId.parse('toolu_a')!,
        result: ToolRan.withImages('the screen', [png, jpeg]),
      ),
    ]);
    expect(messages.last.content.first, {
      'type': 'tool_result',
      'tool_use_id': 'toolu_a',
      'content': [
        {'type': 'text', 'text': '$ranLine\nthe screen'},
        for (final (image, type) in [(png, 'image/png'), (jpeg, 'image/jpeg')])
          {
            'type': 'image',
            'source': {
              'type': 'base64',
              'media_type': type,
              'data': image.base64Text,
            },
          },
      ],
    });
  });

  test('a withheld image is its placeholder line after the text, and is '
      'not sent', () {
    final png = ToolImage.fromBytes(const [
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
    ])!;
    final jpeg = ToolImage.fromBytes(const [0xFF, 0xD8, 0xFF, 0xE0])!;
    final gif = ToolImage.fromBytes(const [
      0x47,
      0x49,
      0x46,
      0x38,
      0x39,
      0x61,
    ])!;
    final withheldJpeg = WithheldImage.of(jpeg);
    final withheldGif = WithheldImage.of(gif);
    final result = ToolRan.withImages('the screen', [
      withheldJpeg,
      png,
      withheldGif,
    ]);
    expect(
      toolResultText(result),
      '$ranLine\nthe screen\n'
      '${withheldJpeg.placeholder}\n${withheldGif.placeholder}',
    );
    expect(
      [for (final image in toolResultImages(result, 0)) image.base64Text],
      [png.base64Text],
    );
  });

  test('a failed or refused tool sends no images', () {
    expect(toolResultImages(const ToolFailed('no'), 0), isEmpty);
    expect(toolResultImages(const ToolRefused('denied'), 0), isEmpty);
  });
}
