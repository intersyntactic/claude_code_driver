import 'dart:async';

import 'package:checked_json/checked_json.dart';
import 'package:is_content_id/is_content_id.dart';
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show LiveText, LiveTextPassed, LiveTextRefused, NobodyListening;
import 'package:is_node_vocabulary/is_node_vocabulary.dart';

/// Passes a call's whole text so far to whoever may show it, as
/// [LogbookWriter.passLiveText] does.
typedef PassesLiveText = Future<LiveTextResult> Function(
  ObjectId call,
  LiveText text,
);

/// Sends one model call's text through the logbook service while the call is
/// answering. Each message is the whole text so far and replaces the one
/// before; an empty one takes back what was shown. Nothing is stored.
///
/// The text is a preview: the call's outcome holds the whole answer, so
/// nothing here fails the call. When nobody was listening or no answer came,
/// the newest text is sent again after [leastGap].
final class LiveTextSender {
  /// The text of the call that [decision] allowed, sent through [pass].
  /// [log] gets why sending stopped, and the first message with no answer;
  /// [wait] waits out [leastGap] and [withdrawalLimit].
  LiveTextSender({
    required this.decision,
    required this._pass,
    required this._log,
    this._wait = Future<void>.delayed,
  });

  /// The least time from one message's answer to the next message.
  static const leastGap = Duration(seconds: 1);

  /// The longest a message should wait for its answer. The logbook's writer
  /// that sends them is given it as its timeout.
  static const answerLimit = Duration(seconds: 2);

  /// The longest [withdraw] holds up the call's outcome.
  static const withdrawalLimit = Duration(seconds: 5);

  final EntryId decision;
  final PassesLiveText _pass;
  final void Function(String line) _log;
  final Future<void> Function(Duration time) _wait;

  /// The reply's text so far.
  String _text = '';

  /// The text sent last, null before the first message and when the last one
  /// was dropped or had no answer.
  String? _sent;

  Future<void> _rest = Future.value();
  Future<void>? _sending;

  /// Whether a message has no answer yet.
  bool _underWay = false;
  bool _withdrawing = false;
  bool _stopped = false;
  bool _unansweredLogged = false;

  /// Sends the empty text every run of a call starts with: a process can't
  /// tell whether an earlier one left text for the same call.
  void open() => _send();

  /// Takes [text], the reply's next part.
  void add(String text) {
    if (_withdrawing || _stopped) return;
    _text += text;
    _send();
  }

  /// Takes back all the text so far. It waits its turn like any message, so
  /// text that arrives meanwhile goes in its place.
  void retract() {
    _text = '';
    _send();
  }

  /// Takes back all the text for good, for a call that failed, and
  /// completes once that is passed on, sending is refused, or
  /// [withdrawalLimit] is over.
  Future<void> withdraw() async {
    _withdrawing = true;
    retract();
    if (_underWay || _newest() != null) {
      await Future.any([?_sending, _wait(withdrawalLimit)]);
    }
    close();
  }

  /// Sends no more. It doesn't wait for a message under way: the logbook
  /// refuses one that comes after the call's outcome.
  void close() => _stopped = true;

  void _send() {
    if (_sending == null && _newest() != null) _sending = _sendNewest();
  }

  /// Sends the newest text, one message at a time, until there is none.
  Future<void> _sendNewest() async {
    while (true) {
      await _rest;
      final newest = _newest();
      if (newest == null) break;
      _sent = newest.text;
      _underWay = true;
      await _sendOne(newest);
      _underWay = false;
      if (_withdrawing && _newest() == null) break;
      _rest = _wait(leastGap);
    }
    _sending = null;
  }

  /// The text so far when it is to be sent: null when sending has stopped,
  /// when it was sent last, or when it is over the size a message may have.
  /// Half a character at its end is left for the message that has the rest.
  /// Blank text shows nothing, so it is sent as empty.
  LiveText? _newest() {
    // Each UTF-16 unit is a byte or more, so this is over without encoding.
    if (_stopped || _text.length > LiveText.maxBytes) return null;
    final end =
        _text.isNotEmpty &&
            (_text.codeUnitAt(_text.length - 1) & 0xFC00) == 0xD800
        ? _text.length - 1
        : _text.length;
    final whole = replaceNonInterchangeCharacters(_text.substring(0, end));
    final shown = whole.trim().isEmpty ? '' : whole;
    return shown == _sent ? null : LiveText.of(shown);
  }

  Future<void> _sendOne(LiveText text) async {
    LiveTextResult result;
    try {
      result = await _pass(
        ObjectId.parse(decision.hex)!, // both are a sha256 in hex
        text,
      );
    } on Object catch (e) {
      result = LiveTextUnanswered('$e');
    }
    if (_stopped) return;
    switch (result) {
      case LiveTextAnswered(answer: LiveTextPassed()):
        break;
      case LiveTextAnswered(answer: NobodyListening()):
        _sent = null;
      case LiveTextAnswered(answer: LiveTextRefused(:final refusal)):
        close();
        _log(
          'decision ${decision.hex}: no more of its text is sent live: the '
          'logbook refused it: ${refusal.why}',
        );
      case LiveTextUnanswered(:final why):
        _sent = null;
        if (_unansweredLogged) return;
        _unansweredLogged = true;
        _log(
          'decision ${decision.hex}: the logbook did not answer live text, '
          'and is sent it again: $why',
        );
    }
  }
}
