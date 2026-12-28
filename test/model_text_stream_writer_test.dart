import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:is_claude_code_driver/src/model_text_stream_writer.dart';
import 'package:is_content_id/is_content_id.dart';
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show AttachedBody, SenderWritableKind, TakeNonce;
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart';
import 'package:test/test.dart';

void main() {
  final proposed = EntryId.parse('a1' * 32)!;
  final decision = EntryId.parse('b2' * 32)!;
  final decisionId = ObjectId.parse(decision.hex)!;
  final nonce = TakeNonce.generate();

  /// Each entry sent, as `retract` or its text, after its seq.
  late List<String> sent;
  late List<Completer<WriteResult>> answers;
  late List<Completer<void>> rests;
  late List<String> logged;
  late ModelTextStreamWriter stream;

  /// Lets everything already due run.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  /// Answers the entry sent last as recorded.
  Future<void> recorded() async {
    answers.last.complete(Written(ObjectId.of(utf8.encode('$sent'))));
    await settle();
  }

  /// Ends the rest after the last piece.
  Future<void> rested() async {
    rests.last.complete();
    await settle();
  }

  setUp(() {
    sent = [];
    answers = [];
    rests = [];
    logged = [];
    stream = ModelTextStreamWriter(
      proposed: proposed,
      decision: decision,
      nonce: nonce,
      write: (kind, body, {previous}) {
        expect(previous, isNull, reason: 'an attaching entry is a root');
        final attached = AttachedBody.parse(Uint8List.fromList(body))!;
        expect(attached.parent.hex, decision.hex);
        final json = JsonObject.decode(utf8.decode(attached.rest));
        final ModelTextStreamEntry entry = kind == ModelTextPiece.kind
            ? ModelTextPiece.fromJson(json)
            : ModelTextRetracted.fromJson(json);
        expect(entry.proposed, proposed);
        expect(entry.decision, decision);
        expect(entry.nonce, nonce);
        sent.add(switch (entry) {
          ModelTextPiece(:final seq, :final text) => '$seq $text',
          ModelTextRetracted(:final seq) => '$seq retract',
        });
        answers.add(Completer());
        return answers.last.future;
      },
      log: logged.add,
      wait: (gap) {
        expect(gap, const Duration(seconds: 1));
        rests.add(Completer());
        return rests.last.future;
      },
    );
  });

  test('opens with a retraction, then writes one entry at a time, resting '
      'after each piece', () async {
    stream.open();
    stream.add('Hel');
    stream.add('lo');
    expect(sent, ['0 retract']);
    await recorded();
    expect(sent, ['0 retract', '1 Hello']);
    stream.add(' there.');
    await recorded();
    expect(sent, hasLength(2), reason: 'the rest is not over');
    stream.add(' You');
    await rested();
    expect(sent.last, '2  there. You');
    expect(logged, isEmpty);
  });

  test('a retraction drops the unwritten text and goes without waiting for '
      'the rest', () async {
    stream.open();
    await recorded();
    stream.add('one');
    await recorded();
    stream.add('two');
    stream.retract();
    expect(sent, ['0 retract', '1 one', '2 retract']);
    await recorded();
    stream.add('three');
    expect(sent, hasLength(3), reason: 'the rest after a piece still holds');
    await rested();
    expect(sent.last, '3 three');
  });

  test('withdrawing text no piece held writes nothing', () async {
    stream.open();
    stream.add('one');
    stream.retract();
    await recorded();
    expect(sent, ['0 retract']);
    stream.add('two');
    expect(sent.last, '1 two');
  });

  test('a piece being written when its text is withdrawn is retracted '
      'after it', () async {
    stream.open();
    await recorded();
    stream.add('one');
    stream.retract();
    expect(sent.last, '1 one');
    await recorded();
    expect(sent.last, '2 retract');
  });

  test('keeps a character split between two parts whole, and replaces one '
      'the logbook cannot carry', () async {
    stream.open();
    await recorded();
    stream.add('\u{D83D}');
    expect(sent, hasLength(1), reason: 'half a character is no piece');
    stream.add('\u{DE00}\u{FDD0}\u{D83D}');
    expect(sent.last, '1 \u{1F600}\u{FFFD}');
    await recorded();
    stream.add('\u{DE00}');
    await rested();
    expect(sent.last, '2 \u{1F600}');
  });

  test('holds back blank text, which cannot be posted, to lead the next '
      'piece', () async {
    stream.open();
    await recorded();
    stream.add('One.');
    await recorded();
    stream.add('\n\n');
    await rested();
    expect(sent, hasLength(2));
    stream.add('Two.');
    expect(sent.last, '2 \n\nTwo.');
  });

  test('close waits for the entry being written, and writes no more', () async {
    stream.open();
    await recorded();
    stream.add('one');
    var closed = false;
    final closing = stream.close().then((_) => closed = true);
    stream.add('two');
    stream.retract();
    await settle();
    expect(closed, isFalse);
    await recorded();
    await closing;
    expect(sent, ['0 retract', '1 one']);
  });

  test('writes nothing when it is closed before it is opened', () async {
    await stream.close();
    stream.open();
    stream.add('one');
    expect(sent, isEmpty);
  });

  for (final (name, why, answer)
      in <(String, String, void Function(Completer<WriteResult>))>[
        (
          'refused',
          'refused not-owner',
          (a) =>
              a.complete(WriteResult.read('refused not-owner\n', decisionId)),
        ),
        (
          'unanswered',
          'no answer',
          (a) => a.complete(const Unanswered('no answer')),
        ),
        (
          'thrown',
          'Bad state: broken',
          (a) => a.completeError(StateError('broken')),
        ),
      ]) {
    test('stops, saying so once, when a write is $name', () async {
      stream.open();
      await recorded();
      stream.add('one');
      answer(answers.last);
      await settle();
      stream.add('two');
      stream.retract();
      await stream.close();
      expect(sent, ['0 retract', '1 one']);
      expect(logged, [
        'decision ${decision.hex}: no more of its text is streamed, since '
            'the logbook did not take entry 1: $why',
      ]);
    });
  }

  test('the kinds are ones a sender may write', () {
    expect(ModelTextPiece.kind, isA<SenderWritableKind>());
    expect(ModelTextRetracted.kind, isA<SenderWritableKind>());
  });
}
