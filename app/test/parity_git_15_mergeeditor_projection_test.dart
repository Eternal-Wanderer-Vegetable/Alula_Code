import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/merge_marker_projection.dart';
import 'package:alula_app/editor/merge_result_session.dart';
import 'package:alula_app/editor/undo_stack.dart';
import 'package:flutter_test/flutter_test.dart';

const _prefix = '\ufeff😀\r\n';
const _middle = '中间 🌙\r\n';
const _tail = '尾行';
const _base = '$_prefix原一\r\n$_middle原二\r\n$_tail';
const _incoming = '$_prefix传入 🐳\r\n$_middle传二\r\n$_tail';
const _current = '$_prefix现一\r\n$_middle现二\r\n$_tail';
const _first = '<<<<<<< HEAD\r\n现一\r\n'
    '||||||| abc1234\r\n原一\r\n'
    '=======\r\n传入 🐳\r\n>>>>>>> topic\r\n';
const _second = '<<<<<<< HEAD\r\n现二\r\n=======\r\n传二\r\n>>>>>>> topic\r\n';
const _raw = '$_prefix$_first$_middle$_second$_tail';

void main() {
  late final AlulaCore core;
  String? skip;
  try {
    core = AlulaCore.load();
  } catch (error) {
    skip = 'alula_core is unavailable; build it first ($error)';
  }

  var nextId = 676000;
  AlulaDoc openDoc(String text) {
    final doc = core.openDoc(nextId++, text);
    addTearDown(doc.close);
    return doc;
  }

  MergeResultSession openSession(
    AlulaDoc doc, {
    String base = _base,
    String input1 = _incoming,
    String input2 = _current,
  }) {
    final session = MergeResultSession.open(
      mergeApi: core.merge,
      resultDocument: doc,
      base: base,
      input1: input1,
      input2: input2,
      currentMarkerSide: AlulaMergeSide.input2,
    );
    addTearDown(session.dispose);
    return session;
  }

  void apply(
      AlulaDoc doc, MergeResultSession session, MergeResultEditPlan plan) {
    final version = doc.applyWith(plan.baseVersion, plan.operations);
    session.applyPlan(plan, appliedVersion: version);
    expect(doc.resync().content, session.projection.result);
  }

  test('Git diff3 and ordinary blocks survive a single resolution and undo',
      () {
    final doc = openDoc(_raw);
    final session = openSession(doc);
    final undo = UndoStack();
    final firstId = session.conflicts.first.id;
    final lastId = session.conflicts.last.id;

    void checkRanges(String first, int unresolved) {
      final text = doc.resync().content;
      expect(text, '$_prefix$first$_middle$_second$_tail');
      expect(session.projection.result, text);
      expect(session.unresolvedConflictCount, unresolved);
      expect(session.hasStaleConflictRanges, isFalse);
      expect(session.conflicts.map((c) => c.id), [firstId, lastId]);
      final firstRange = session.conflicts.first;
      expect(firstRange.resultStartUtf16, 5); // BOM, surrogate pair and CRLF.
      expect(firstRange.resultEndUtf16, 5 + first.length);
      final lastRange = session.conflicts.last;
      expect(lastRange.resultStartUtf16, 5 + first.length + _middle.length);
      expect(lastRange.resultEndUtf16, text.length - _tail.length);
      expect(
          text.substring(lastRange.resultStartUtf16, lastRange.resultEndUtf16),
          _second);
      expect(lastRange.resolution, isNull);
    }

    void restore(UndoEntry entry) {
      final current = doc.resync();
      doc.applyWith(current.version, [
        TextOp.delete(0, current.content.length),
        TextOp.insert(0, entry.text),
      ]);
      expect(session.reconcileCurrentResult(), isTrue);
    }

    checkRanges(_first, 2);
    expect(session.latestSavedResult, _raw);
    expect(session.isDirty, isFalse);
    undo.push(before: doc.resync().content, caret: 5, coalesce: false);
    apply(doc, session,
        session.planResolveConflict(firstId, AlulaMergeSide.input1));
    checkRanges('传入 🐳\r\n', 1);
    expect(session.resolutions, {firstId: AlulaMergeSide.input1});
    expect(session.isDirty, isTrue);

    restore(undo.undo(doc.resync().content, 5)!);
    checkRanges(_first, 2);
    expect(session.resolutions, isEmpty);
    restore(undo.redo(doc.resync().content, 5)!);
    checkRanges('传入 🐳\r\n', 1);
    expect(session.resolutions, {firstId: AlulaMergeSide.input1});

    apply(doc, session,
        session.planResolveConflict(lastId, AlulaMergeSide.input2));
    expect(doc.resync().content, '$_prefix传入 🐳\r\n$_middle现二\r\n$_tail');
    expect(session.unresolvedConflictCount, 0);
    expect(session.latestSavedResult, _raw);
  }, skip: skip);

  test('Git separator newlines do not add a final newline to either stage', () {
    const markers =
        '<<<<<<< HEAD\n当前\n||||||| base\n原\n=======\n传入 😀\n>>>>>>> topic\n';
    for (final side in [AlulaMergeSide.input1, AlulaMergeSide.input2]) {
      final doc = openDoc(markers);
      final session =
          openSession(doc, base: '原', input1: '传入 😀', input2: '当前');
      expect(session.conflicts.single.resultEndUtf16, markers.length);
      apply(doc, session, session.planAcceptAll(side));
      final expected = side == AlulaMergeSide.input1 ? '传入 😀' : '当前';
      expect(doc.resync().content, expected);
      expect(session.conflicts.single.resultEndUtf16, expected.length);
      expect(session.unresolvedConflictCount, 0);
    }
  }, skip: skip);

  test(
      'refuses stale marker sides, ancestry, block count or surrounding text without editing',
      () {
    final projected =
        core.merge.project(base: _base, input1: _incoming, input2: _current);
    expect(MergeMarkerProjection.bind(projected, _raw, AlulaMergeSide.input1),
        isNull);
    for (final changed in [
      _raw.replaceFirst('现一', '被替换'),
      _raw.replaceFirst('传二', '被替换'),
      _raw.replaceFirst('原一', '错误祖先'),
      _raw.replaceFirst('=======', '======'),
      _raw.replaceFirst(_second, ''),
      _raw.replaceFirst(_middle, '被编辑\r\n'),
      '$_raw\r\n',
    ]) {
      expect(
          MergeMarkerProjection.bind(projected, changed, AlulaMergeSide.input2),
          isNull);
      final doc = openDoc(changed);
      final before = doc.resync();
      expect(
        () => openSession(doc),
        throwsA(isA<MergeResultSessionException>().having(
          (error) => error.code,
          'code',
          MergeResultSessionErrorCode.initialResultMismatch,
        )),
      );
      expect(doc.resync().content, changed);
      expect(doc.version, before.version);
      expect(doc.isDirty, isFalse);
    }
  }, skip: skip);
}
