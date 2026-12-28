import 'dart:async';

import 'package:is_claude_code_driver/src/live_text_sender.dart';
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show
        LiveTextPassed,
        LiveTextRefused,
        NobodyListening,
        RefusalWithoutDetail,
        RefusedWithoutDetail;
import 'package:is_node_vocabulary/is_node_vocabulary.dart';
import 'package:test/test.dart';

void main() {
  final decision = EntryId.parse('b2' * 32)!;
  const passed = LiveTextAnswered(LiveTextPassed());

  late List<String> sent;
  late List<Completer<LiveTextResult>> answers;
  late List<Completer<void>> rests;
  late Completer<void> limit;
  late List<String> logged;
  late LiveTextSender live;

  /// Lets everything already due run.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<void> answered([LiveTextResult result = passed]) async {
    answers.last.complete(result);
    await settle();
  }

  /// Ends the gap after the last answer.
  Future<void> rested() async {
    rests.last.complete();
    await settle();
  }

  /// Opens, and lets the empty text and the gap after it pass.
  Future<void> opened() async {
    live.open();
    await settle();
    await answered();
    await rested();
  }

  setUp(() {
    sent = [];
    answers = [];
    rests = [];
    limit = Completer();
    logged = [];
    live = LiveTextSender(
      decision: decision,
      pass: (call, text) {
        expect(call.hex, decision.hex);
        sent.add(text.text);
        answers.add(Completer());
        return answers.last.future;
      },
      log: logged.add,
      wait: (time) {
        if (time == LiveTextSender.withdrawalLimit) return limit.future;
        expect(time, const Duration(seconds: 1));
        rests.add(Completer());
        return rests.last.future;
      },
    );
  });

  test('opens with an empty text, then sends the whole text so far, one '
      'message at a time and a gap after each answer', () async {
    live.open();
    live.open();
    await settle();
    expect(sent, ['']);
    live.add('Hel');
    await settle();
    expect(sent, [''], reason: 'not answered yet');
    await answered();
    expect(sent, [''], reason: 'the gap is not over');
    live.add('lo');
    await rested();
    expect(sent, ['', 'Hello']);
    await answered();
    live.add(' there');
    await rested();
    expect(sent.last, 'Hello there');
    await answered();
    await rested();
    expect(sent, hasLength(3), reason: 'nothing new to send');
    live.add('.');
    await settle();
    expect(sent.last, 'Hello there.');
    expect(logged, isEmpty);
  });

  test('taking text back waits its turn', () async {
    await opened();
    live.add('one');
    await settle();
    await answered();
    live.retract();
    await settle();
    expect(sent, ['', 'one']);
    await rested();
    expect(sent, ['', 'one', '']);
  });

  test(
    'text that arrives before the turn goes in place of the empty text',
    () async {
      await opened();
      live.add('one');
      await settle();
      live.retract();
      live.add('two');
      await answered();
      await rested();
      expect(sent, ['', 'one', 'two']);
    },
  );

  test('keeps a character split between two parts whole, and replaces one '
      'the logbook cannot carry', () async {
    await opened();
    live.add('a\u{D83D}');
    await settle();
    expect(sent.last, 'a');
    await answered();
    live.add('\u{DE00}\u{FDD0}');
    await rested();
    expect(sent.last, 'a\u{1F600}\u{FFFD}');
  });

  test('blank text alone is not sent', () async {
    await opened();
    live.add('\n\n');
    await settle();
    expect(sent, ['']);
    live.add('One');
    await settle();
    expect(sent.last, '\n\nOne');
  });

  test('text over the size of a message is not sent, and can still be taken '
      'back', () async {
    await opened();
    live.add('one');
    await settle();
    await answered();
    live.add('x' * 65536);
    await rested();
    expect(sent, ['', 'one']);
    live.retract();
    await settle();
    expect(sent, ['', 'one', '']);
  });

  test(
    'sends the newest text again, a gap later, until it is passed on',
    () async {
      live.open();
      await settle();
      await answered(const LiveTextAnswered(NobodyListening()));
      await rested();
      expect(sent, ['', '']);
      live.add('1');
      await answered(const LiveTextAnswered(NobodyListening()));
      expect(sent, hasLength(2), reason: 'the gap is not over');
      await rested();
      await answered(const LiveTextAnswered(NobodyListening()));
      await rested();
      await answered();
      await rested();
      expect(sent, ['', '', '1', '1']);
      expect(logged, isEmpty);
    },
  );

  test('goes on when there is no answer, logging only the first', () async {
    await opened();
    live.add('1');
    await settle();
    await answered(const LiveTextUnanswered('no answer'));
    await rested();
    answers.last.completeError(StateError('broken'));
    await settle();
    live.add('2');
    await rested();
    await answered();
    await rested();
    expect(sent, ['', '1', '1', '12']);
    expect(logged, [
      'decision ${decision.hex}: the logbook did not answer live text, and '
          'is sent it again: no answer',
    ]);
  });

  test('stops at a refusal, saying so', () async {
    await opened();
    live.add('one');
    await settle();
    await answered(
      const LiveTextAnswered(
        LiveTextRefused(RefusedWithoutDetail(RefusalWithoutDetail.notOwner)),
      ),
    );
    live.add('two');
    await rested();
    await live.withdraw();
    expect(sent, ['', 'one']);
    expect(logged, [
      'decision ${decision.hex}: no more of its text is sent live: the '
          'logbook refused it: not-owner',
    ]);
  });

  test(
    'close sends no more, and says nothing of a message under way',
    () async {
      await opened();
      live.add('one');
      await settle();
      live.close();
      live.add('two');
      await answered(
        const LiveTextAnswered(
          LiveTextRefused(RefusedWithoutDetail(RefusalWithoutDetail.notOwner)),
        ),
      );
      await rested();
      expect(sent, ['', 'one']);
      expect(logged, isEmpty);
    },
  );

  group('withdraw', () {
    late bool done;
    void withdraw() {
      done = false;
      unawaited(live.withdraw().then((_) => done = true));
    }

    test(
      'sends the empty text after the gap, and completes at its answer',
      () async {
        await opened();
        live.add('one');
        await settle();
        withdraw();
        live.add('two');
        await answered();
        expect(sent.last, 'one');
        await rested();
        expect(sent, ['', 'one', '']);
        expect(done, isFalse);
        await answered();
        expect(done, isTrue);
      },
    );

    test('sends the empty text again while nobody listens', () async {
      await opened();
      live.add('one');
      await settle();
      withdraw();
      await answered();
      await rested();
      await answered(const LiveTextAnswered(NobodyListening()));
      expect(done, isFalse);
      await rested();
      expect(sent, ['', 'one', '', '']);
      await answered();
      expect(done, isTrue);
    });

    test('completes at its limit, and then sends nothing', () async {
      await opened();
      live.add('one');
      await settle();
      withdraw();
      limit.complete();
      await settle();
      expect(done, isTrue);
      await answered();
      for (final rest in rests) {
        if (!rest.isCompleted) rest.complete();
      }
      await settle();
      expect(sent, ['', 'one']);
    });

    test('waits for an empty text under way, which the outcome would '
        'overtake', () async {
      live.open();
      await settle();
      withdraw();
      await settle();
      expect(done, isFalse);
      await answered();
      expect(done, isTrue);
      expect(sent, ['']);
    });

    test('completes at once when nothing is shown', () async {
      await opened();
      withdraw();
      await settle();
      expect(done, isTrue);
      expect(sent, ['']);
    });
  });
}
