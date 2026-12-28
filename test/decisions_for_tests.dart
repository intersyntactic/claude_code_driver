import 'dart:convert';
import 'dart:typed_data';

import 'package:is_action_vocabulary/is_action_vocabulary.dart';
import 'package:is_agent_loop_entries/is_agent_loop_entries.dart';
import 'package:is_claude_code_driver/is_claude_code_driver.dart'
    show claudeCodeDriver;
import 'package:is_content_id/is_content_id.dart';
import 'package:is_driver_vocabulary/is_driver_vocabulary.dart'
    show FileDriver, ModelDriver;
import 'package:is_flight_director_entries/is_flight_director_entries.dart';
import 'package:is_flight_rules/is_flight_rules.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show DriverName;
import 'package:is_node_vocabulary/is_node_vocabulary.dart';
import 'package:is_trajectory_os_user_vocabulary/is_trajectory_os_user_vocabulary.dart'
    show Agency, FileDriverUser, NumberedSuit;
import 'package:test/test.dart';

/// A model driver other than the one this program serves.
final chatGptDriver = ModelDriver.declared(
  DriverName.parse('chat-gpt-driver')!,
)!;

final _suit = NumberedSuit.of(Agency.parse('test')!, 1)!;

/// The flight director's decision on a proposal of [action] on [trajectory],
/// built with the flight director's own factories: the proposal stored after
/// [previous], then answered. A model call is allowed as [granted] to
/// [modelDriver], its request and pieces being [entries] as the logbook
/// stores them, and a read to the suit's file driver; either is denied with
/// [refused] when given. An allowed model call's text may go out live when
/// [streams] says so. `proposed` is the proposal's entry id.
({Uint8List body, EntryId proposed}) decided(
  Action<Object> action, {
  required TrajectoryId trajectory,
  List<Uint8List> entries = const [],
  CallSettingsGranted? granted,
  ModelDriver? modelDriver,
  bool streams = false,
  DenialReason? refused,
  ObjectId? previous,
}) {
  final stored = utf8.encode(
    '${ActionProposedByAgentLoop.kind}\n${previous?.hex ?? '-'}\n'
    '${proposalBody(action)}',
  );
  final validUntil = DateTime.utc(2099);
  final Decision decision = switch ((action, refused)) {
    (_, final reason?) => Deny.of(action, reason, const []),
    (AskTheModelAction(requestEntry: final call), null) => AllowedModelCall.of(
      switch (ModelRequestAsRead.of(call, entries)) {
        final ModelRequestAsRead read => read,
        ModelRequestReadNotAsNamed(:final why) => fail(
          'the flight director would deny the call: $why',
        ),
      },
      granted ?? (throw ArgumentError('a granted call needs its settings')),
      driver: modelDriver ?? claudeCodeDriver,
      streams: streams,
      validUntil: validUntil,
      reliedOn: const [],
    ),
    (ReadAction(:final path), null) => AllowedRead.of(
      path,
      by: null,
      driver: FileDriver(FileDriverUser.of(_suit)),
      validUntil: validUntil,
      reliedOn: const [],
    ),
    _ => throw ArgumentError('not in these tests: $action'),
  };
  return (
    body: FlightDirectorDecisionOnAction.answering(
      stored,
      trajectory: trajectory,
      place: ProposedForTheModelCall.at(0),
      decision: decision,
    ).toEntryBody(),
    proposed: EntryId.parse(ObjectId.of(stored).hex)!, // same digest
  );
}

/// A model call of [request] decided as [decided] decides it.
({Uint8List body, EntryId proposed}) decidedModelCall(
  EntryId request, {
  required TrajectoryId trajectory,
  List<Uint8List> entries = const [],
  CallSettingsGranted? granted,
  ModelDriver? modelDriver,
  bool streams = false,
  DenialReason? refused,
  ObjectId? previous,
}) => decided(
  AskTheModelAction(ModelRequestEntryId(request: request)),
  trajectory: trajectory,
  entries: entries,
  granted: granted,
  modelDriver: modelDriver,
  streams: streams,
  refused: refused,
  previous: previous,
);

/// [action] as the body of the proposal entry a loop writes.
String proposalBody(Action<Object> action) =>
    action.proposal(at: ProposedForTheModelCall.at(0));
