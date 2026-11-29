import 'dart:convert';
import 'dart:io';

/// `capture_api_request <dir>`: listens on a free port (printed), saves
/// each request body to `<dir>`, and answers 400, so nothing reaches a
/// model. Point claude at it with ANTHROPIC_BASE_URL.
Future<void> main(List<String> args) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  print('port ${server.port}');
  var n = 0;
  await for (final r in server) {
    final body = await utf8.decoder.bind(r).join();
    File('${args.single}/${n++}-${r.uri.path.replaceAll('/', '_')}.json')
        .writeAsStringSync(body);
    r.response
      ..statusCode = 400
      ..write(
        '{"type":"error","error":{"type":"invalid_request_error","message":"captured"}}',
      );
    await r.response.close();
  }
}
