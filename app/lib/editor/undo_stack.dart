/// 撤销/重做栈（docs/09 feat-010 / docs/03 Phase 1「撤销重做 UI 化」）。
///
/// 设计要点：
/// - **纯 Dart、文本快照制**：不依赖 TextField 内建 UndoHistory（它锁死编辑器
///   组件选型，且在测试环境会死锁）；撤销 = 把快照写回 controller，经既有
///   「diff → FFI → Rust」通路同步，一致性天然成立。
/// - **连续打字合并**：调用方按时间窗判断 continuation，合并期不压新栈帧
///   （一次撤销回退整段输入而非单字符）。
/// - **低内存纪律**（docs/04）：条数与总字符双上限，超限淘汰最旧。
///   快照是全文本——上限保证最坏内存 ≈ maxTotalChars。
library;

import '../bridge/alula_core.dart' show TextOp;

class UndoEntry {
  UndoEntry({
    required this.text,
    required this.caret,
    int? redoCaret,
    this.encoding,
    this.bom,
    this.lineEnding,
    this.transactionId,
    List<int>? linkedDocumentIds,
  })  : forwardBatches = null,
        inverseBatches = null,
        redoCaret = redoCaret ?? caret,
        linkedDocumentIds = _freezeLinkedDocumentIds(linkedDocumentIds),
        sequence = _nextUndoSequence++ {
    _validateLinkedTransaction(
      transactionId,
      linkedDocumentIds,
      isOperation: false,
    );
  }

  UndoEntry.operations({
    required List<TextOp> forward,
    required List<TextOp> inverse,
    required this.caret,
    required this.redoCaret,
    this.encoding,
    this.bom,
    this.lineEnding,
    this.transactionId,
    this.redoEncoding,
    this.redoBom,
    this.redoLineEnding,
    List<int>? linkedDocumentIds,
  })  : text = '',
        forwardBatches = [List<TextOp>.unmodifiable(forward)],
        inverseBatches = [List<TextOp>.unmodifiable(inverse)],
        linkedDocumentIds = _freezeLinkedDocumentIds(linkedDocumentIds),
        sequence = _nextUndoSequence++ {
    _validateLinkedTransaction(
      transactionId,
      linkedDocumentIds,
      isOperation: true,
    );
  }

  /// 该步骤的「变更前」全文（undo 目标态）。
  final String text;

  /// 变更前的光标位（UTF-16 偏移）。
  final int caret;

  /// 变更后的光标位 for operation-based redo.
  int redoCaret;

  /// 文档文件格式状态；普通编辑历史也携带这些值，以便与格式转换组合撤销。
  final String? encoding;
  final bool? bom;
  final String? lineEnding;

  String? redoEncoding;
  bool? redoBom;
  String? redoLineEnding;

  /// Shared identity for edits originating from one multi-document operation.
  final String? transactionId;

  /// Documents whose history frame must move and be evicted as one transaction.
  /// Null preserves the existing per-document undo semantics.
  final List<int>? linkedDocumentIds;

  bool get isLinkedWorkspaceTransaction => linkedDocumentIds != null;

  /// Present for operation history. Each batch uses coordinates relative to the
  /// document state immediately before that batch, so a coalesced edit remains
  /// replayable without materializing either whole-document snapshot.
  final List<List<TextOp>>? forwardBatches;
  final List<List<TextOp>>? inverseBatches;

  bool get isOperation => forwardBatches != null;

  /// Retained UTF-16 payload. Deleted text is held as insert payload in the
  /// inverse batch, so counting insert strings covers both directions.
  int get retainedChars {
    final forward = forwardBatches;
    final inverse = inverseBatches;
    if (forward == null || inverse == null) return text.length;
    return _insertedChars(forward) + _insertedChars(inverse);
  }

  static int _insertedChars(List<List<TextOp>> batches) => batches.fold<int>(
        0,
        (sum, batch) =>
            sum +
            batch.fold<int>(
              0,
              (batchSum, op) => batchSum + (op.text?.length ?? 0),
            ),
      );

  /// 跨文档的创建顺序，供共享预算从最旧的历史帧开始回收。
  final int sequence;
}

int _nextUndoSequence = 0;

List<int>? _freezeLinkedDocumentIds(List<int>? ids) {
  if (ids == null) return null;
  final unique = ids.toSet();
  if (ids.length < 2 || unique.length != ids.length) {
    throw ArgumentError.value(ids, 'linkedDocumentIds',
        'must contain at least two distinct document ids');
  }
  return List<int>.unmodifiable(ids);
}

void _validateLinkedTransaction(
  String? transactionId,
  List<int>? ids, {
  required bool isOperation,
}) {
  if (ids != null && !isOperation) {
    throw ArgumentError.value(ids, 'linkedDocumentIds',
        'linked document history requires operation-based frames');
  }
  if (ids != null && (transactionId == null || transactionId.isEmpty)) {
    throw ArgumentError.value(transactionId, 'transactionId',
        'is required for linked document history');
  }
}

/// 多文档 undo/redo 共用的内存与条数预算。
///
/// 每个文档保留独立栈；超出工作台预算时，从所有文档中回收最旧历史帧。
class UndoHistoryBudget {
  UndoHistoryBudget({this.maxTotalEntries = 100, this.maxTotalChars = 2000000});

  final int maxTotalEntries;
  final int maxTotalChars;
  final Set<UndoStack> _stacks = {};
  int _totalEntries = 0;
  int _totalChars = 0;
  bool _enforcing = false;
  int _batchDepth = 0;
  final Set<String> _removingLinkedTransactions = {};

  int get totalEntries => _totalEntries;
  int get totalChars => _totalChars;
  bool get _isBatching => _batchDepth != 0;

  void _attach(UndoStack stack) => _stacks.add(stack);

  /// Defer shared and per-stack eviction until all linked frames are inserted.
  void beginBatch() => _batchDepth++;

  void endBatch() {
    if (_batchDepth == 0) {
      throw StateError('Undo history batch is not active.');
    }
    _batchDepth--;
    if (_batchDepth == 0) {
      for (final stack in _stacks.toList(growable: false)) {
        stack._evictOldest();
      }
      _enforce();
    }
  }

  void _added(UndoEntry entry) {
    _totalEntries++;
    _totalChars += entry.retainedChars;
    if (_batchDepth == 0) _enforce();
  }

  void _removed(UndoEntry entry) {
    _totalEntries--;
    _totalChars -= entry.retainedChars;
  }

  void _resized(UndoEntry entry, int oldChars) {
    _totalChars += entry.retainedChars - oldChars;
    if (_batchDepth == 0) _enforce();
  }

  void _detach(UndoStack stack) => _stacks.remove(stack);

  void _removeLinkedTransaction(String transactionId) {
    if (!_removingLinkedTransactions.add(transactionId)) return;
    try {
      for (final stack in _stacks.toList(growable: false)) {
        stack._removeLinkedTransaction(transactionId);
      }
    } finally {
      _removingLinkedTransactions.remove(transactionId);
    }
  }

  void _enforce() {
    if (_enforcing) return;
    _enforcing = true;
    try {
      while (_totalEntries > maxTotalEntries || _totalChars > maxTotalChars) {
        UndoStack? owner;
        UndoEntry? oldest;
        for (final stack in _stacks) {
          final candidate = stack._oldestEntry;
          if (candidate != null &&
              (oldest == null || candidate.sequence < oldest.sequence)) {
            owner = stack;
            oldest = candidate;
          }
        }
        if (owner == null || oldest == null) break;
        owner._evictEntry(oldest);
      }
    } finally {
      _enforcing = false;
    }
  }
}

class UndoStack {
  UndoStack({
    this.maxEntries = 100,
    this.maxTotalChars = 2000000,
    UndoHistoryBudget? budget,
  }) : _budget = budget {
    _budget?._attach(this);
  }

  final int maxEntries;
  final int maxTotalChars;
  final UndoHistoryBudget? _budget;

  final List<UndoEntry> _undo = [];
  final List<UndoEntry> _redo = [];

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// 用户编辑产生的新变更。
  ///
  /// [before] 是变更前全文；[coalesce] 为 true 表示与上一步属同一串输入
  /// （调用方按时间窗判断），此时不压新帧——撤销时直接回到更早的快照。
  /// 新变更永远作废整个 redo 栈。
  void push({
    required String before,
    required int caret,
    required bool coalesce,
    String? encoding,
    bool? bom,
    String? lineEnding,
    String? transactionId,
    List<int>? linkedDocumentIds,
  }) {
    if (coalesce && _undo.isNotEmpty) return;
    _clearRedo();
    final entry = UndoEntry(
      text: before,
      caret: caret,
      encoding: encoding,
      bom: bom,
      lineEnding: lineEnding,
      transactionId: transactionId,
      linkedDocumentIds: linkedDocumentIds,
    );
    _undo.add(entry);
    _budget?._added(entry);
    _evictOldest();
  }

  /// Adds an operation-based history frame without retaining whole documents.
  /// Coalesced frames replay batches in order for redo and reverse order for
  /// undo, preserving each batch's original document-coordinate basis.
  void pushOperations({
    required List<TextOp> forward,
    required List<TextOp> inverse,
    required int caret,
    int? redoCaret,
    required bool coalesce,
    String? encoding,
    bool? bom,
    String? lineEnding,
    String? transactionId,
    List<int>? linkedDocumentIds,
  }) {
    if (forward.isEmpty &&
        inverse.isEmpty &&
        encoding == null &&
        bom == null &&
        lineEnding == null) {
      return;
    }
    if (coalesce &&
        linkedDocumentIds == null &&
        _undo.isNotEmpty &&
        _undo.last.isOperation &&
        !_undo.last.isLinkedWorkspaceTransaction) {
      final entry = _undo.last;
      final forwardBatches = entry.forwardBatches!;
      final inverseBatches = entry.inverseBatches!;
      final oldChars = entry.retainedChars;
      forwardBatches.add(List<TextOp>.unmodifiable(forward));
      inverseBatches.insert(0, List<TextOp>.unmodifiable(inverse));
      entry.redoCaret = redoCaret ?? caret;
      _budget?._resized(entry, oldChars);
      _evictOldest();
      return;
    }
    _clearRedo();
    final entry = UndoEntry.operations(
      forward: forward,
      inverse: inverse,
      caret: caret,
      redoCaret: redoCaret ?? caret,
      encoding: encoding,
      bom: bom,
      lineEnding: lineEnding,
      transactionId: transactionId,
      linkedDocumentIds: linkedDocumentIds,
    );
    _undo.add(entry);
    _budget?._added(entry);
    _evictOldest();
  }

  /// Moves an operation frame to redo and returns its inverse batches.
  /// Legacy snapshot frames remain available through [undo].
  UndoEntry? peekOperationUndo() =>
      _undo.isNotEmpty && _undo.last.isOperation ? _undo.last : null;

  UndoEntry? takeOperationUndo() {
    if (_undo.isEmpty || !_undo.last.isOperation) return null;
    final entry = _undo.removeLast();
    _redo.add(entry);
    return entry;
  }

  /// Moves an operation frame to undo and returns its forward batches.
  UndoEntry? peekOperationRedo() =>
      _redo.isNotEmpty && _redo.last.isOperation ? _redo.last : null;

  UndoEntry? takeOperationRedo() {
    if (_redo.isEmpty || !_redo.last.isOperation) return null;
    final entry = _redo.removeLast();
    _undo.add(entry);
    return entry;
  }

  /// 撤销：返回要恢复的快照；栈空返回 null。
  /// [currentText]/[currentCaret] 压入 redo 栈。
  UndoEntry? undo(
    String currentText,
    int currentCaret, {
    String? encoding,
    bool? bom,
    String? lineEnding,
  }) {
    if (_undo.isEmpty) return null;
    final entry = _undo.removeLast();
    _budget?._removed(entry);
    final redoEntry = UndoEntry(
      text: currentText,
      caret: currentCaret,
      encoding: encoding,
      bom: bom,
      lineEnding: lineEnding,
      transactionId: entry.transactionId,
      linkedDocumentIds: entry.linkedDocumentIds,
    );
    _redo.add(redoEntry);
    _budget?._added(redoEntry);
    _evictOldest();
    return entry;
  }

  /// 重做：对称返回 redo 栈顶的快照；栈空返回 null。
  UndoEntry? redo(
    String currentText,
    int currentCaret, {
    String? encoding,
    bool? bom,
    String? lineEnding,
  }) {
    if (_redo.isEmpty) return null;
    final entry = _redo.removeLast();
    _budget?._removed(entry);
    final undoEntry = UndoEntry(
      text: currentText,
      caret: currentCaret,
      encoding: encoding,
      bom: bom,
      lineEnding: lineEnding,
      transactionId: entry.transactionId,
      linkedDocumentIds: entry.linkedDocumentIds,
    );
    _undo.add(undoEntry);
    _budget?._added(undoEntry);
    _evictOldest();
    return entry;
  }

  void clear() {
    final linkedIds = <String>{
      for (final entry in [..._undo, ..._redo])
        if (entry.isLinkedWorkspaceTransaction && entry.transactionId != null)
          entry.transactionId!,
    };
    for (final id in linkedIds) {
      _budget?._removeLinkedTransaction(id);
    }
    for (final entry in [..._undo, ..._redo]) {
      _removeEntryLocally(entry);
    }
    _undo.clear();
    _redo.clear();
  }

  void discardTransaction(String transactionId) {
    for (final entry in [..._undo, ..._redo]) {
      if (entry.transactionId == transactionId) _removeEntryLocally(entry);
    }
  }

  /// 关闭文档时释放栈并从工作台的共享预算中解除登记。
  void dispose() {
    clear();
    _budget?._detach(this);
  }

  UndoEntry? get _oldestEntry {
    if (_undo.isEmpty) return _redo.isEmpty ? null : _redo.first;
    if (_redo.isEmpty) return _undo.first;
    return _undo.first.sequence < _redo.first.sequence
        ? _undo.first
        : _redo.first;
  }

  void _evictEntry(UndoEntry entry) {
    final transactionId = entry.transactionId;
    if (entry.isLinkedWorkspaceTransaction &&
        transactionId != null &&
        _budget != null) {
      _budget._removeLinkedTransaction(transactionId);
      return;
    }
    _removeEntryLocally(entry);
  }

  void _removeLinkedTransaction(String transactionId) {
    for (final entry in [..._undo, ..._redo]) {
      if (entry.isLinkedWorkspaceTransaction &&
          entry.transactionId == transactionId) {
        _removeEntryLocally(entry);
      }
    }
  }

  void _removeEntryLocally(UndoEntry entry) {
    if (!_undo.remove(entry) && !_redo.remove(entry)) return;
    _budget?._removed(entry);
  }

  void _clearRedo() {
    final linkedIds = {
      for (final entry in _redo)
        if (entry.isLinkedWorkspaceTransaction && entry.transactionId != null)
          entry.transactionId!,
    };
    for (final id in linkedIds) {
      _budget?._removeLinkedTransaction(id);
    }
    for (final entry in _redo.toList(growable: false)) {
      _removeEntryLocally(entry);
    }
    _redo.clear();
  }

  /// 条数/总字符双上限同时计算 undo 与 redo 历史。
  void _evictOldest() {
    if (_budget?._isBatching ?? false) return;
    var total = _undo.fold<int>(0, (sum, entry) => sum + entry.retainedChars) +
        _redo.fold<int>(0, (sum, entry) => sum + entry.retainedChars);
    while (_undo.length + _redo.length > maxEntries || total > maxTotalChars) {
      final oldest = _oldestEntry;
      if (oldest == null) break;
      total -= oldest.retainedChars;
      _evictEntry(oldest);
    }
  }
}
