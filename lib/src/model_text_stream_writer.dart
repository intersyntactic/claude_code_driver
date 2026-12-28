import 'dart:async';
import 'dart:convert';

import 'package:checked_json/checked_json.dart';
import 'package:is_content_id/is_content_id.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show PostText;
import 'package:is_driver_unit_take_loop/is_driver_unit_take_loop.dart';
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show AttachedBody, TakeNonce;
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart';

/// Writes one model call's text to the logbook while the call is answering:
/// a [ModelTextPiece] for the text that arrived, a [ModelTextRetracted] when
/// it is withdrawn, each attached to the decision that allowed the call.
///
/// The pieces are a preview: the call's outcome holds the whole answer, so
/// nothing here fails the call. When the logbook doesn't take an entry, no
/// more are written. The driver can't see whether the flight director grants
/// a piece, so it waits for no grant and paces itself.
final class ModelTextStreamWriter {
  /// The text of the call that [decision] allowed on [proposed], written by
  /// the driver process [nonce] names. [log] gets why writing stopped;
  /// [wait] waits out [leastGap].
  ModelTextStreamWriter({
    required this.proposed,
    required this.decision,
    required this.nonce,
    required this._write,
    required this._log,
    this._wait = Future<void>.delayed,
  });

  /// The least time from one piece being written to the next being sent.
  static const leastGap = Duration(seconds: 1);

  final EntryId proposed;
  final EntryId decision;
  final TakeNonce nonce;
  final WritesEntry _write;
  final void Function(String line) _log;
  final Future<void> Function(Duration gap) _wait;

  /// The text that arrived and is in no piece yet.
  String _unwritten = '';

  /// Whether a retraction is due before any more text. True from the start:
  /// a process can't tell whether an earlier one left text for this call.
  bool _retractionDue = true;

  /// Whether a piece was sent since the last retraction.
  bool _pieceSent = false;

  int _seq = 0;
  bool _resting = false;
  bool _opened = false;
  bool _ended = false;
  Future<void>? _writing;

  /// Writes the retraction every run of a call starts with.
  void open() {
    _opened = true;
    _next();
  }

  /// Takes [text], the reply's next part.
  void add(String text) {
    if (_ended) return;
    _unwritten += text;
    _next();
  }

  /// Withdraws all the text so far.
  void retract() {
    if (_ended) return;
    _unwritten = '';
    _retractionDue = _retractionDue || _pieceSent;
    _next();
  }

  /// Writes no more, and completes once the entry being written has its
  /// answer: the logbook takes none after the call's outcome. Text in no
  /// piece yet is dropped, since the outcome holds it.
  Future<void> close() async {
    _ended = true;
    await _writing;
  }

  /// Starts writing the next entry, when there is one and nothing holds it.
  void _next() {
    if (!_opened || _ended || _writing != null) return;
    final ModelTextStreamEntry entry;
    if (_retractionDue) {
      _retractionDue = false;
      _pieceSent = false;
      entry = ModelTextRetracted.of(
        proposed: proposed,
        decision: decision,
        nonce: nonce,
        seq: _seq,
      )!; // _seq is never negative
    } else {
      if (_resting) return;
      final piece = _takePiece();
      if (piece == null) return;
      _pieceSent = true;
      entry = piece;
    }
    _seq++;
    _writing = _send(entry).whenComplete(() {
      _writing = null;
      _next();
    });
  }

  /// The unwritten text as a piece, or null when there is none to write.
  /// Blank text ([PostText]) stays unwritten and leads the next piece: it
  /// can't be posted, and the flight director grants no text after a piece
  /// it refuses. So does the first half of a character split between two
  /// parts, until its second half arrives.
  ModelTextPiece? _takePiece() {
    final text = _unwritten;
    final split =
        text.isNotEmpty && (text.codeUnitAt(text.length - 1) & 0xFC00) == 0xD800
        ? text.length - 1
        : text.length;
    final whole = replaceNonInterchangeCharacters(text.substring(0, split));
    if (PostText.parse(whole) == null) return null;
    _unwritten = text.substring(split);
    return ModelTextPiece.of(
      proposed: proposed,
      decision: decision,
      nonce: nonce,
      seq: _seq,
      text: whole,
    )!; // not blank, and the retraction before it took seq 0
  }

  Future<void> _send(ModelTextStreamEntry entry) async {
    final body = AttachedBody(
      ObjectId.parse(decision.hex)!, // both are a sha256 in hex
      utf8.encode(jsonEncode(entry.toJson())),
    ).encode();
    try {
      final result = await _write(switch (entry) {
        ModelTextPiece() => ModelTextPiece.kind,
        ModelTextRetracted() => ModelTextRetracted.kind,
      }, body);
      switch (result) {
        case Written() || AlreadyRecorded():
          break;
        case WriteRefused(:final why):
          return _stop(entry, 'refused $why');
        case NotTip(:final tip):
          return _stop(entry, 'refused not-tip ${tip.hex}');
        case WriteFailed(:final why) || Unanswered(:final why):
          return _stop(entry, why);
      }
    } on Object catch (e) {
      return _stop(entry, '$e');
    }
    if (entry is ModelTextPiece) {
      _resting = true;
      unawaited(
        _wait(leastGap).then((_) {
          _resting = false;
          _next();
        }),
      );
    }
  }

  void _stop(ModelTextStreamEntry entry, String why) {
    _ended = true;
    _log(
      'decision ${decision.hex}: no more of its text is streamed, since the '
      'logbook did not take entry ${entry.seq}: $why',
    );
  }
}
