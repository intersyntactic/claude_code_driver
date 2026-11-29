import 'dart:convert';
import 'dart:io';

/// `stand_in_anthropic_api <port> <log> <tool> [plain|calls=N]`: a stand-in
/// for the Messages API that logs each request body to `<log>` and streams
/// a canned reply. By default the first reply holds a text block and two
/// `tool_use` blocks for `<tool>`, and every later reply is "done".
Future<void> main(List<String> args) async {
  final port = int.parse(args[0]);
  final log = File(args[1]);
  final tool = args[2];
  final plan = args.length > 3
      ? ReplyPlan.parse(args[3]) ??
            (throw ArgumentError.value(args[3], 'plan', 'plain or calls=N'))
      : const ProposeFirst(1);
  var n = 0;
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln('listening $port');
  await for (final req in server) {
    final body = await utf8.decoder.bind(req).join();
    log.writeAsStringSync(
      '${jsonEncode({'path': req.uri.path, 'body': body})}\n',
      mode: FileMode.append,
    );
    if (!req.uri.path.startsWith('/v1/messages') ||
        req.uri.path.contains('count_tokens')) {
      req.response
        ..statusCode = req.uri.path.contains('count_tokens') ? 200 : 404
        ..write('{"input_tokens":1}');
      await req.response.close();
      continue;
    }
    n++;
    final res = req.response
      ..headers.contentType = ContentType('text', 'event-stream');
    void event(String type, Map<String, Object?> data) => res.write(
      'event: $type\ndata: ${jsonEncode({'type': type, ...data})}\n\n',
    );
    event('message_start', {
      'message': {
        'id': 'msg_fake$n',
        'type': 'message',
        'role': 'assistant',
        'model': 'claude-haiku-5-5',
        'content': <Object?>[],
        'stop_reason': null,
        'usage': {'input_tokens': 10, 'output_tokens': 1},
      },
    });
    if (plan.proposesOn(n)) {
      event('content_block_start', {
        'index': 0,
        'content_block': {'type': 'text', 'text': ''},
      });
      event('content_block_delta', {
        'index': 0,
        'delta': {'type': 'text_delta', 'text': 'Reading both.'},
      });
      event('content_block_stop', {'index': 0});
      for (final (i, file) in [(1, 'a.txt'), (2, 'b.txt')]) {
        event('content_block_start', {
          'index': i,
          'content_block': {
            'type': 'tool_use',
            'id': 'toolu_fake${n}_$i',
            'name': tool,
            'input': <String, Object?>{},
          },
        });
        event('content_block_delta', {
          'index': i,
          'delta': {
            'type': 'input_json_delta',
            'partial_json': jsonEncode({'file_path': '/nonexistent/$file'}),
          },
        });
        event('content_block_stop', {'index': i});
      }
      event('message_delta', {
        'delta': {'stop_reason': 'tool_use', 'stop_sequence': null},
        'usage': {'output_tokens': 30},
      });
    } else {
      event('content_block_start', {
        'index': 0,
        'content_block': {'type': 'text', 'text': ''},
      });
      event('content_block_delta', {
        'index': 0,
        'delta': {'type': 'text_delta', 'text': 'done'},
      });
      event('content_block_stop', {'index': 0});
      event('message_delta', {
        'delta': {'stop_reason': 'end_turn', 'stop_sequence': null},
        'usage': {'output_tokens': 3},
      });
    }
    event('message_stop', <String, Object?>{});
    await res.close();
  }
}

/// Which replies propose the two tool calls.
sealed class ReplyPlan {
  const ReplyPlan();

  /// `plain` or `calls=N`, or null for anything else.
  static ReplyPlan? parse(String raw) {
    if (raw == plainWord) return const AlwaysText();
    if (raw.startsWith(callsPrefix)) {
      final n = int.tryParse(raw.substring(callsPrefix.length));
      return n == null ? null : ProposeFirst(n);
    }
    return null;
  }

  static const plainWord = 'plain';
  static const callsPrefix = 'calls=';

  /// Whether the [n]th reply (from 1) proposes the calls.
  bool proposesOn(int n);
}

/// Every reply is text.
final class AlwaysText extends ReplyPlan {
  const AlwaysText();

  @override
  bool proposesOn(int n) => false;
}

/// The first [count] replies propose the calls.
final class ProposeFirst extends ReplyPlan {
  const ProposeFirst(this.count);

  final int count;

  @override
  bool proposesOn(int n) => n <= count;
}
