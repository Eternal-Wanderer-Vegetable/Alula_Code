import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/merge_result_session.dart';
import 'package:alula_app/editor/undo_stack.dart';
import 'package:flutter_test/flutter_test.dart';

const _prefix = '\ufeff😀\r\n';
const _middle = '相同 🌙\r\n';
const _base = '$_prefix原一\r\n$_middle原二';
const _first = '<<<<<<< HEAD\r\n现一\r\n'
    '||||||| base\r\n原一\r\n=======\r\n传一 🍊\r\n>>>>>>> topic\r\n';
const _second = '<<<<<<< HEAD\n现二\n=======\n传二\n>>>>>>> topic\n';
const _raw = '$_prefix$_first$_middle$_second';
const _partial = '$_prefix传一 🍊\r\n$_middle$_second';
const _manual = '$_prefix传一 🍊\r\n$_middle手动完成 🐳';

void main() {
  late final AlulaCore core;
  String? skip;
  try {
    core = AlulaCore.load();
  } catch (error) {
    skip = 'alula_core is unavailable; build it first ($error)';
  }

  var nextId = 677000;
  late AlulaDoc doc;
  late MergeResultSession session;
  void open({bool markers = true}) {
    doc = core.openDoc(nextId++, markers ? _raw : _base);
    addTearDown(doc.close);
    session = MergeResultSession.open(
      mergeApi: core.merge,
      resultDocument: doc,
      base: _base,
      input1: '$_prefix传一 🍊\r\n$_middle传二',
      input2: '$_prefix现一\r\n$_middle现二',
      currentMarkerSide: markers ? AlulaMergeSide.input2 : null,
    );
    addTearDown(session.dispose);
    expect(session.conflictCount, 2);
  }

  void acceptFirst() {
    final plan = session.planResolveConflict(
      session.conflicts.first.id,
      AlulaMergeSide.input1,
    );
    final version = doc.applyWith(plan.baseVersion, plan.operations);
    session.applyPlan(plan, appliedVersion: version);
    expect(session.unresolvedConflictCount, 1);
  }

  bool replace(String text, {bool history = false}) {
    final before = doc.resync();
    doc.applyWith(before.version, [
      TextOp.delete(0, before.content.length),
      TextOp.insert(0, text),
    ]);
    return session.reconcileCurrentResult(allowKnownProjectionRestore: history);
  }

  void expectStale(int count) {
    expect(session.unresolvedConflictCount, count);
    final prompt = session.closePrompt;
    expect(prompt.unresolvedConflictCount, count);
    expect(
        prompt.saveLabel,
        count == 0
            ? MergeResultSaveLabel.save
            : MergeResultSaveLabel.saveWithConflicts);
    expect(session.hasStaleConflictRanges, isTrue);
    expect(
        () => session.planAcceptAll(AlulaMergeSide.input2),
        throwsA(isA<MergeResultSessionException>().having(
          (e) => e.code,
          'code',
          MergeResultSessionErrorCode.staleResult,
        )));
  }

  test('manual completion preserves an accepted side through undo and redo',
      () async {
    open();
    acceptFirst();
    final id = session.conflicts.first.id;
    expect(doc.resync().content, _partial);
    final undo = UndoStack()
      ..push(before: _partial, caret: _prefix.length, coalesce: false);
    expect(replace(_manual), isFalse);
    expectStale(0);

    expect(replace(undo.undo(_manual, 0)!.text, history: true), isTrue);
    expect(session.hasStaleConflictRanges, isFalse);
    expect(session.resolutions, {id: AlulaMergeSide.input1});
    expect(session.closePrompt.unresolvedConflictCount, 1);
    expect(replace(undo.redo(_partial, 0)!.text, history: true), isFalse);
    expectStale(0);

    final events = <String>[];
    final outcome = await session.finishAccept(
      confirmedWithConflicts: false,
      save: () async {
        expect(doc.resync().content, _manual);
        events.add('save');
        return true;
      },
      closeResultDocument: () async {
        events.add('close');
      },
    );
    expect(outcome, MergeResultCloseOutcome.closed);
    expect(events, ['save', 'close']);
    expect(session.isDisposed, isTrue);
  }, skip: skip);

  test(
      'one edited block leaves its sibling pending and a bulk edit cannot silently finish',
      () async {
    open();
    expect(replace(_raw.replaceFirst(_first, '手工 🥬\r\n')), isFalse);
    expectStale(1);
    expect(replace(_raw, history: true), isTrue);
    expect(session.unresolvedConflictCount, 2);

    const bulk = '$_prefix手工一\r\n$_middle手工二';
    expect(replace(bulk), isFalse);
    expectStale(2);
    final outcome = await session.finishAccept(
      confirmedWithConflicts: false,
      save: () async => fail('unexpected save'),
      closeResultDocument: () async => fail('unexpected close'),
    );
    expect(outcome, MergeResultCloseOutcome.cancelled);
    expect(doc.resync().content, bulk);
    expect(session.isDisposed, isFalse);
  }, skip: skip);

  test(
      'partial markers or edits outside the last block still require confirmation',
      () {
    open();
    acceptFirst();
    for (final marker in [
      '<<<<<<< HEAD',
      '||||||| base',
      '=======',
      '>>>>>>> topic'
    ]) {
      expect(replace('$_manual\r\n$marker'), isFalse);
      expectStale(1);
    }
    expect(replace(_manual.replaceFirst(_middle, '改动其他行\r\n')), isFalse);
    expectStale(1);
    expect(replace(_manual), isFalse);
    expectStale(0);
  }, skip: skip);

  test('ordinary P04 projections retain conservative manual edit handling', () {
    open(markers: false);
    acceptFirst();
    expect(replace(_manual), isFalse);
    expectStale(2);
  }, skip: skip);
}
