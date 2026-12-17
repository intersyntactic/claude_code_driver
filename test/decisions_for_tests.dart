import 'dart:convert';
import 'dart:typed_data';

import 'package:is_action_vocabulary/is_action_vocabulary.dart';
import 'package:is_agent_loop_entries/is_agent_loop_entries.dart';
import 'package:is_claude_code_driver/is_claude_code_driver.dart'
    show claudeCodeDriver;
import 'package:is_content_id/is_content_id.dart';
import 'package:is_driver_unit_take_loop/is_driver_unit_take_loop.dart'
    show ModelDriver;
import 'package:is_flight_director_entries/is_flight_director_entries.dart';
import 'package:is_flight_rules/is_flight_rules.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show DriverName;
import 'package:is_node_vocabulary/is_node_vocabulary.dart';
import 'package:is_pool_user_vocabulary/is_pool_user_vocabulary.dart' show Suit;
import 'package:test/test.dart';

/// A model driver other than the one this program serves.
final chatGptDriver = ModelDriver.named(DriverName.parse('chat-gpt-driver')!)!;

final _suit = Suit.parse('suit-1')!;

/// The flight director's decision on a proposal of [action] on [trajectory],
/// made as the flight director makes it: the proposal read from the bytes the
/// logbook stores, after [previous], then decided. A model call goes out as
/// [granted] to [modelDriver], its request and pieces being [entries] as the
/// logbook stores them, or is refused with [refused] when given; a read is
/// allowed, and anything else refused. `proposed` is the proposal's entry id.
({Uint8List body, EntryId proposed}) decided(
  Action<Object> action, {
  required TrajectoryId trajectory,
  List<Uint8List> entries = const [],
  CallSettingsGranted? granted,
  ModelDriver? modelDriver,
  DenialReason? refused,
  ObjectId? previous,
}) {
  final stored = utf8.encode(
    '${ActionProposedByAgentLoop.kind}\n${previous?.hex ?? '-'}\n'
    '${proposalBody(action)}',
  );
  final proposal = switch (ProposalToDecide.read(stored, (
    id: trajectory,
    suit: _suit,
    post: null,
  ))) {
    final ProposalToDecide p => p,
    NotAProposalToDecide(:final why) => fail('not a proposal: $why'),
  };
  const notHere = Refuse(RefusedByRules('not in these tests'));
  final decision = proposal.decided(
    validUntil: DateTime.utc(2099),
    blocked: {},
    modelDriverOf: (_) => modelDriver ?? claudeCodeDriver,
    onRead: (_) => const GrantRead(by: null),
    onWrite: (_) => notHere,
    onRun: (_) => notHere,
    onWebRequests: (_) => notHere,
    onFetch: (_) => notHere,
    onModelCall: (_) => switch (refused) {
      final reason? => Refuse(reason),
      null => GrantModelCall(
        granted ?? (throw ArgumentError('a granted call needs its settings')),
        entries: EntriesReadFromTrajectory(trajectory, entries),
      ),
    },
    onPost: (_) => notHere,
  );
  // A model call whose entries aren't as its request names them is denied,
  // which would pass for a refusal the test asked for.
  if (decision.decision case Deny(:final why)
      when refused == null && action is AskTheModelAction) {
    fail('the flight director denied the call: $why');
  }
  return (body: decision.toEntryBody(), proposed: proposal.id);
}

/// A model call of [request] decided as [decided] decides it.
({Uint8List body, EntryId proposed}) decidedModelCall(
  EntryId request, {
  required TrajectoryId trajectory,
  List<Uint8List> entries = const [],
  CallSettingsGranted? granted,
  ModelDriver? modelDriver,
  DenialReason? refused,
  ObjectId? previous,
}) => decided(
  AskTheModelAction(ModelRequestEntryId(request: request)),
  trajectory: trajectory,
  entries: entries,
  granted: granted,
  modelDriver: modelDriver,
  refused: refused,
  previous: previous,
);

/// [action] as the body of the proposal entry a loop writes.
String proposalBody(Action<Object> action) =>
    action.proposal(at: ProposedForTheModelCall.at(0));
