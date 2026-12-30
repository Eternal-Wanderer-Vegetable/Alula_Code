/// Rust 核心（alula_core）的 dart:ffi 原始绑定与动态库加载。
///
/// ABI 定义见 crates/editor-core/src/ffi.rs；
/// 语义封装（JSON 解析、版本管理）在 alula_core.dart，UI 不要直接使用本文件。
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

part 'alula_tsserver_ffi.dart';
part 'alula_terminal_ffi.dart';

/// 按平台返回动态库文件名。
String alulaLibName() {
  if (Platform.isWindows) return 'alula_core.dll';
  if (Platform.isMacOS) return 'libalula_core.dylib';
  return 'libalula_core.so';
}

/// 在若干候选路径中加载核心库：
/// 1. 环境变量 ALULA_CORE_PATH（显式指定，优先）
/// 2. exe 同目录（Windows 构建安装步骤会把 DLL 放在这里）
/// 3. app/native/（scripts/build_core 脚本的产物位置，flutter test 场景）
/// 4. target/{release,debug}/（直接使用 cargo 产物，方便开发调试）
DynamicLibrary loadAlulaCore() {
  final name = alulaLibName();
  final env = Platform.environment['ALULA_CORE_PATH'];
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final candidates = [
    if (env != null && env.isNotEmpty) env,
    '$exeDir/$name',
    'native/$name',
    '../target/release/$name',
    '../target/debug/$name',
  ];
  Object? lastError;
  for (final path in candidates) {
    try {
      return DynamicLibrary.open(path);
    } catch (e) {
      lastError = e;
    }
  }
  throw StateError(
    '无法加载 Alula 核心（$name）。请先在仓库根目录运行 scripts/build_core 构建并拷贝。\n'
    '最后错误：$lastError',
  );
}

typedef LspDiagnosticsChangedNative = Void Function();

/// C 导出函数的原始绑定。
class AlulaFfi {
  final DynamicLibrary lib;
  late final typescript = AlulaTsServerFfi(lib, _takeJson);

  late final int Function() abiVersion = lib
      .lookupFunction<Uint32 Function(), int Function()>('alula_abi_version');

  late final Pointer<Utf8> Function(Pointer<Utf8>) _mergeProjectJson =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>('alula_merge_project_json');

  late final Pointer<Utf8> Function(Pointer<Utf8>)
      _mergeCombinationCandidateJson = lib.lookupFunction<
          Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>(
    'alula_merge_combination_candidate_json',
  );

  late final Pointer<Utf8> Function(Pointer<Utf8>) _textTransformCase =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>(
    'alula_text_transform_case',
  );

  late final Pointer<Utf8> Function(Pointer<Utf8>) _textTransformTitleCase =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>(
    'alula_text_transform_title_case',
  );

  late final Pointer<Utf8> Function(Pointer<Utf8>) _textTransformCamelCase =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>(
    'alula_text_transform_camel_case',
  );

  late final Pointer<Utf8> Function(Pointer<Utf8>) _textTransformSnakeCase =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>(
    'alula_text_transform_snake_case',
  );

  late final Pointer<Utf8> Function(Pointer<Utf8>) _textTransformPascalCase =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>(
    'alula_text_transform_pascal_case',
  );

  late final Pointer<Utf8> Function(Pointer<Utf8>) _textAdjustNumber =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>(
    'alula_text_adjust_number',
  );

  // *mut c_char 返回值一律视为调用方持有，读取后必须 stringFree。
  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _docOpen =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, Pointer<Utf8>)>('alula_doc_open');

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _docSetSavepoint =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, Pointer<Utf8>)>(
    'alula_doc_set_savepoint',
  );

  late final Pointer<Utf8> Function(int) _docMarkSaved = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_doc_mark_saved',
  );

  late final Pointer<Utf8> Function(int) _docIsDirty = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_doc_is_dirty',
  );

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _docSavepointMatches =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, Pointer<Utf8>)>(
    'alula_doc_savepoint_matches',
  );

  late final Pointer<Utf8> Function(int, int, Pointer<Utf8>) _docApply =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, int, Pointer<Utf8>)>('alula_doc_apply');

  late final Pointer<Utf8> Function(Pointer<Utf8>) _workspaceEditTransaction =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>(
    'alula_workspace_edit_transaction',
  );

  late final Pointer<Utf8> Function(int) _docResync = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_doc_resync',
  );

  late final Pointer<Utf8> Function(int, int, int) _docReadRange =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64, Uint64),
          Pointer<Utf8> Function(int, int, int)>('alula_doc_read_range');

  late final Pointer<Utf8> Function(int, int) _docLineOffset =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64),
          Pointer<Utf8> Function(int, int)>('alula_doc_line_offset');

  late final Pointer<Utf8> Function(int, int, int, int, int, int)
      _docColumnSelections = lib.lookupFunction<
          Pointer<Utf8> Function(
              Uint64, Uint64, Uint64, Uint64, Uint64, Uint64),
          Pointer<Utf8> Function(int, int, int, int, int, int)>(
    'alula_doc_column_selections',
  );

  late final Pointer<Utf8> Function(int, int) _docLineBoundary =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64),
          Pointer<Utf8> Function(int, int)>('alula_doc_line_boundary');

  late final Pointer<Utf8> Function(int, int) _docLinkAt =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64),
          Pointer<Utf8> Function(int, int)>('alula_doc_link_at');

  late final Pointer<Utf8> Function(int, int, int) _docWordPartOffset =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64, Uint32),
          Pointer<Utf8> Function(int, int, int)>('alula_doc_word_part_offset');

  late final Pointer<Utf8> Function(int, Pointer<Utf8>, int)
      _docDeleteWordRanges = lib.lookupFunction<
          Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Uint32),
          Pointer<Utf8> Function(int, Pointer<Utf8>, int)>(
    'alula_doc_delete_word_ranges',
  );

  late final Pointer<Utf8> Function(int, Pointer<Utf8>, int)
      _docDeleteLineRanges = lib.lookupFunction<
          Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Uint32),
          Pointer<Utf8> Function(int, Pointer<Utf8>, int)>(
    'alula_doc_delete_line_ranges',
  );

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _docTransposeRanges =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, Pointer<Utf8>)>(
    'alula_doc_transpose_ranges',
  );

  late final Pointer<Utf8> Function(Pointer<Utf8>) _docToggleLineComment =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>(
    'alula_doc_toggle_line_comment',
  );
  late final Pointer<Utf8> Function(Pointer<Utf8>) _inspectEditing =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>(
    'alula_doc_inspect_editing',
  );
  late final Pointer<Utf8> Function(Pointer<Utf8>) _planConfiguredLines =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>(
    'alula_plan_configured_lines',
  );
  late final Pointer<Utf8> Function(Pointer<Utf8>) _docToggleBlockComment =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>(
    'alula_doc_toggle_block_comment',
  );
  late final Pointer<Utf8> Function(int) _docTrimTrailingWhitespace =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64),
          Pointer<Utf8> Function(int)>('alula_doc_trim_trailing_whitespace');

  late final Pointer<Utf8> Function(int, int, int) _docConvertIndentation =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint8, Uint64),
          Pointer<Utf8> Function(int, int, int)>(
    'alula_doc_convert_indentation',
  );

  late final Pointer<Utf8> Function(int, Pointer<Utf8>)
      _docOvertypePasteRanges = lib.lookupFunction<
          Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, Pointer<Utf8>)>(
    'alula_doc_overtype_paste_ranges',
  );

  late final Pointer<Utf8> Function(int, int) _docPosition = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Uint64),
      Pointer<Utf8> Function(int, int)>('alula_doc_position');

  late final Pointer<Utf8> Function(int, int, int) _docPositionOffset =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64, Uint64),
          Pointer<Utf8> Function(int, int, int)>('alula_doc_position_offset');

  late final Pointer<Utf8> Function(int, int, int, int, int, int)
      _docReadLines =
      lib
          .lookupFunction<
              Pointer<Utf8> Function(
                  Uint64, Uint64, Uint64, Uint64, Uint64, Uint64),
              Pointer<Utf8> Function(int, int, int, int, int, int)>(
    'alula_doc_read_lines',
  );

  late final Pointer<Utf8> Function(int) _docMinimapSample = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_doc_minimap_sample',
  );

  late final Pointer<Utf8> Function(int) _docRetainView = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_doc_retain_view',
  );

  late final Pointer<Utf8> Function(int) _docClose = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_doc_close',
  );

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _docSetUri =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, Pointer<Utf8>)>('alula_doc_set_uri');

  late final Pointer<Utf8> Function(int, Pointer<Utf8>, Pointer<Utf8>)
      _lspStart = lib.lookupFunction<
          Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Pointer<Utf8>),
          Pointer<Utf8> Function(
              int, Pointer<Utf8>, Pointer<Utf8>)>('alula_lsp_start');

  late final Pointer<Utf8> Function(int) _lspStop =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64),
          Pointer<Utf8> Function(int)>('alula_lsp_stop');

  late final Pointer<Utf8> Function(Pointer<Utf8>) _lspShutdownWorkspace =
      lib.lookupFunction<
          Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(
              Pointer<Utf8>)>('alula_lsp_shutdown_workspace');

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _lspAttachRunning =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, Pointer<Utf8>)>('alula_lsp_attach_running');

  late final Pointer<Utf8> Function(Pointer<Utf8>) _lspWorkspaceStatus =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>('alula_lsp_workspace_status');

  late final Pointer<Utf8> Function() _resourceStatus =
      lib.lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
          'alula_resource_status');

  late final Pointer<Utf8> Function() _processSnapshot =
      lib.lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
          'alula_process_snapshot');

  late final Pointer<Utf8> Function(
    int,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
  ) _processRegister = lib.lookupFunction<
      Pointer<Utf8> Function(
          Uint32, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>)>(
    'alula_process_register',
  );

  late final Pointer<Utf8> Function(int) _processUnregister =
      lib.lookupFunction<Pointer<Utf8> Function(Uint32),
          Pointer<Utf8> Function(int)>(
    'alula_process_unregister',
  );

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _lspDidOpen =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, Pointer<Utf8>)>('alula_lsp_did_open');

  late final Pointer<Utf8> Function(int) _lspDidClose = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64),
      Pointer<Utf8> Function(int)>('alula_lsp_did_close');

  late final Pointer<Utf8> Function(int) _diagnostics = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_diagnostics',
  );

  late final Pointer<Utf8> Function(int, Pointer<Utf8>)
      _lspNextUnopenedDiagnostic = lib.lookupFunction<
          Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, Pointer<Utf8>)>(
    'alula_lsp_next_unopened_diagnostic',
  );

  late final Pointer<Utf8> Function(int, Pointer<Utf8>)
      _lspUnopenedDiagnosticsPage = lib.lookupFunction<
          Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, Pointer<Utf8>)>(
    'alula_lsp_unopened_diagnostics_page',
  );

  late final Pointer<Void> Function(
          int, Pointer<NativeFunction<LspDiagnosticsChangedNative>>)
      lspDiagnosticsSubscribe = lib.lookupFunction<
          Pointer<Void> Function(
              Uint64, Pointer<NativeFunction<LspDiagnosticsChangedNative>>),
          Pointer<Void> Function(
              int, Pointer<NativeFunction<LspDiagnosticsChangedNative>>)>(
    'alula_lsp_diagnostics_subscribe',
  );

  late final void Function(Pointer<Void>) lspDiagnosticsResume =
      lib.lookupFunction<Void Function(Pointer<Void>),
          void Function(Pointer<Void>)>('alula_lsp_diagnostics_resume');

  late final void Function(Pointer<Void>) lspDiagnosticsUnsubscribe =
      lib.lookupFunction<Void Function(Pointer<Void>),
          void Function(Pointer<Void>)>('alula_lsp_diagnostics_unsubscribe');

  late final Pointer<Utf8> Function(int, int, int) _completion =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64, Uint64),
          Pointer<Utf8> Function(int, int, int)>('alula_completion');

  late final Pointer<Utf8> Function(int, int, int) _completionStart =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64, Uint64),
          Pointer<Utf8> Function(int, int, int)>('alula_completion_start');

  late final Pointer<Utf8> Function(int, int, int, int, Pointer<Utf8>)
      _completionStartContext = lib.lookupFunction<
          Pointer<Utf8> Function(Uint64, Uint64, Uint64, Uint8, Pointer<Utf8>),
          Pointer<Utf8> Function(
              int, int, int, int, Pointer<Utf8>)>('alula_completion_start_context');

  late final Pointer<Utf8> Function(int, int, int, Pointer<Utf8>)
      _completionCommandStart = lib.lookupFunction<
          Pointer<Utf8> Function(Uint64, Uint64, Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, int, int, Pointer<Utf8>)>(
    'alula_completion_command_start',
  );

  late final Pointer<Utf8> Function(int, int, int, Pointer<Utf8>)
      _completionResolveStart = lib.lookupFunction<
          Pointer<Utf8> Function(Uint64, Uint64, Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, int, int, Pointer<Utf8>)>(
    'alula_completion_resolve_start',
  );

  late final Pointer<Utf8> Function(int) _completionTriggers = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64),
      Pointer<Utf8> Function(int)>('alula_completion_triggers');

  late final Pointer<Utf8> Function(int) _completionPoll = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_completion_poll',
  );

  late final Pointer<Utf8> Function(int) _completionCancel = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_completion_cancel',
  );

  late final Pointer<Utf8> Function(int) _signatureHelpProvider =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64),
          Pointer<Utf8> Function(int)>('alula_signature_help_provider');

  late final Pointer<Utf8> Function(int, int, int, Pointer<Utf8>)
      _signatureHelpStart = lib.lookupFunction<
          Pointer<Utf8> Function(Uint64, Uint64, Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, int, int, Pointer<Utf8>)>(
        'alula_signature_help_start',
      );

  late final Pointer<Utf8> Function(int) _signatureHelpPoll =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64),
          Pointer<Utf8> Function(int)>('alula_signature_help_poll');

  late final Pointer<Utf8> Function(int) _signatureHelpCancel =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64),
          Pointer<Utf8> Function(int)>('alula_signature_help_cancel');

  late final _selectionRangesStart = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Uint64),
      Pointer<Utf8> Function(int, Pointer<Utf8>, int)>('alula_selection_ranges_start');
  late final _selectionRangesPoll = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64),
      Pointer<Utf8> Function(int)>('alula_selection_ranges_poll');
  late final _selectionRangesCancel = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64),
      Pointer<Utf8> Function(int)>('alula_selection_ranges_cancel');

  late final _foldingRangesStart = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Uint64, Uint64),
      Pointer<Utf8> Function(int, int, int)>('alula_folding_ranges_start');
  late final _foldingRangesPoll = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64),
      Pointer<Utf8> Function(int)>('alula_folding_ranges_poll');
  late final _foldingRangesCancel = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64),
      Pointer<Utf8> Function(int)>('alula_folding_ranges_cancel');

  late final _documentHighlightsStart = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Uint64, Uint64),
      Pointer<Utf8> Function(int, int, int)>('alula_document_highlights_start');
  late final _documentHighlightsPoll = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64),
      Pointer<Utf8> Function(int)>('alula_document_highlights_poll');
  late final _documentHighlightsCancel = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64),
      Pointer<Utf8> Function(int)>('alula_document_highlights_cancel');

  late final Pointer<Utf8> Function(int, int, int) _hoverStart =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64, Uint64),
          Pointer<Utf8> Function(int, int, int)>('alula_hover_start');

  late final Pointer<Utf8> Function(int) _hoverPoll = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_hover_poll',
  );

  late final Pointer<Utf8> Function(int) _hoverCancel = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_hover_cancel',
  );

  late final Pointer<Utf8> Function(int, int, int) _definitionStart =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64, Uint64),
          Pointer<Utf8> Function(int, int, int)>('alula_definition_start');

  late final Pointer<Utf8> Function(int, int, int, int) _symbolLocationStart =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64, Uint8, Uint64),
          Pointer<Utf8> Function(int, int, int, int)>(
    'alula_symbol_location_start',
  );

  late final Pointer<Utf8> Function(int) _definitionPoll = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_definition_poll',
  );

  late final Pointer<Utf8> Function(int) _definitionCancel = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_definition_cancel',
  );

  late final int Function(int, int) hierarchyHasProvider = lib
      .lookupFunction<Uint8 Function(Uint64, Uint8), int Function(int, int)>(
        'alula_hierarchy_has_provider',
      );

  late final Pointer<Utf8> Function(int, int, int, int) _hierarchyPrepareStart =
      lib.lookupFunction<
        Pointer<Utf8> Function(Uint64, Uint64, Uint8, Uint64),
        Pointer<Utf8> Function(int, int, int, int)
      >('alula_hierarchy_prepare_start');

  late final Pointer<Utf8> Function(int, int, int, Pointer<Utf8>, int)
  _hierarchyExpandStart = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Uint64, Uint8, Pointer<Utf8>, Uint64),
        Pointer<Utf8> Function(int, int, int, Pointer<Utf8>, int)
      >('alula_hierarchy_expand_start');

  late final Pointer<Utf8> Function(int) _hierarchyPoll = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64),
        Pointer<Utf8> Function(int)
      >('alula_hierarchy_poll');

  late final Pointer<Utf8> Function(int) _hierarchyCancel = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64),
        Pointer<Utf8> Function(int)
      >('alula_hierarchy_cancel');

  late final Pointer<Utf8> Function(int, int, int, int) _referencesStart =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64, Uint8, Uint64),
          Pointer<Utf8> Function(int, int, int, int)>('alula_references_start');

  late final _markdownFileReferencesStart = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Uint64),
      Pointer<Utf8> Function(int, int)>('alula_markdown_file_references_start');

  late final Pointer<Utf8> Function(int) _referencesPoll = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_references_poll',
  );

  late final Pointer<Utf8> Function(int) _referencesCancel = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64),
      Pointer<Utf8> Function(int)>('alula_references_cancel');


  late final Pointer<Utf8> Function(int) _formattingTriggers =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64),
          Pointer<Utf8> Function(int)>('alula_formatting_triggers');

  late final int Function(int) formattingProvider = lib
      .lookupFunction<Uint8 Function(Uint64), int Function(int)>(
        'alula_formatting_provider',
      );

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _formattingStart = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
        Pointer<Utf8> Function(int, Pointer<Utf8>)
      >('alula_formatting_start');

  late final Pointer<Utf8> Function(int) _formattingPoll = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64),
        Pointer<Utf8> Function(int)
      >('alula_formatting_poll');

  late final Pointer<Utf8> Function(int) _formattingCancel = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64),
        Pointer<Utf8> Function(int)
      >('alula_formatting_cancel');

  late final Pointer<Utf8> Function(int) _codeLensStatus = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64),
        Pointer<Utf8> Function(int)
      >('alula_code_lens_status');

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _codeLensStart = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
        Pointer<Utf8> Function(int, Pointer<Utf8>)
      >('alula_code_lens_start');

  late final Pointer<Utf8> Function(int, int) _codeLensPoll = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Uint8),
        Pointer<Utf8> Function(int, int)
      >('alula_code_lens_poll');

  late final Pointer<Utf8> Function(int, int) _codeLensCancel = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Uint8),
        Pointer<Utf8> Function(int, int)
      >('alula_code_lens_cancel');

  late final Pointer<Utf8> Function(int) _inlayHintStatus = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64),
        Pointer<Utf8> Function(int)
      >('alula_inlay_hint_status');

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _inlayHintStart = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
        Pointer<Utf8> Function(int, Pointer<Utf8>)
      >('alula_inlay_hint_start');

  late final Pointer<Utf8> Function(int, int) _inlayHintPoll = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Uint8),
        Pointer<Utf8> Function(int, int)
      >('alula_inlay_hint_poll');

  late final Pointer<Utf8> Function(int, int) _inlayHintCancel = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Uint8),
        Pointer<Utf8> Function(int, int)
      >('alula_inlay_hint_cancel');

  late final _documentColorGeneration = lib
      .lookupFunction<Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
        'alula_document_color_generation',
      );

  late final _defaultDocumentColors = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Uint64),
        Pointer<Utf8> Function(int, int)
      >('alula_default_document_colors');

  late final _documentColorStart = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
        Pointer<Utf8> Function(int, Pointer<Utf8>)
      >('alula_document_color_start');

  late final _documentColorPoll = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Uint8),
        Pointer<Utf8> Function(int, int)
      >('alula_document_color_poll');

  late final _documentColorCancel = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Uint8),
        Pointer<Utf8> Function(int, int)
      >('alula_document_color_cancel');

  late final int Function(int) codeActionHasProvider = lib
      .lookupFunction<Uint8 Function(Uint64), int Function(int)>(
        'alula_code_action_has_provider',
      );

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _codeActionStart = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
        Pointer<Utf8> Function(int, Pointer<Utf8>)
      >('alula_code_action_start');

  late final Pointer<Utf8> Function(int, int) _codeActionPoll = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Uint8),
        Pointer<Utf8> Function(int, int)
      >('alula_code_action_poll');

  late final Pointer<Utf8> Function(int, int) _codeActionCancel = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Uint8),
        Pointer<Utf8> Function(int, int)
      >('alula_code_action_cancel');

  late final int Function(int) renameHasProvider =
      lib.lookupFunction<Uint8 Function(Uint64), int Function(int)>(
        'alula_rename_has_provider',
      );

  late final Pointer<Utf8> Function(int, int, int) _renamePrepareStart =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64, Uint64),
          Pointer<Utf8> Function(int, int, int)>('alula_rename_prepare_start');

  late final Pointer<Utf8> Function(int, int, Pointer<Utf8>, int)
      _renameApplyStart = lib.lookupFunction<
        Pointer<Utf8> Function(Uint64, Uint64, Pointer<Utf8>, Uint64),
        Pointer<Utf8> Function(int, int, Pointer<Utf8>, int)
      >('alula_rename_apply_start');

  late final Pointer<Utf8> Function(int, int) _renamePoll =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint8),
          Pointer<Utf8> Function(int, int)>('alula_rename_poll');

  late final Pointer<Utf8> Function(int, int) _renameCancel =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint8),
          Pointer<Utf8> Function(int, int)>('alula_rename_cancel');

  late final Pointer<Utf8> Function(int, Pointer<Utf8>, int)
      _workspaceSymbolsStart = lib.lookupFunction<
          Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Uint64),
          Pointer<Utf8> Function(
              int, Pointer<Utf8>, int)>('alula_workspace_symbols_start');

  late final Pointer<Utf8> Function(int, int, Pointer<Utf8>, int)
      _workspaceSymbolResolveStart = lib.lookupFunction<
          Pointer<Utf8> Function(Uint64, Uint64, Pointer<Utf8>, Uint64),
          Pointer<Utf8> Function(int, int, Pointer<Utf8>, int)>(
        'alula_workspace_symbol_resolve_start',
      );

  late final Pointer<Utf8> Function(int) _workspaceSymbolsPoll =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64),
          Pointer<Utf8> Function(int)>('alula_workspace_symbols_poll');

  late final Pointer<Utf8> Function(int) _workspaceSymbolsCancel =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64),
          Pointer<Utf8> Function(int)>('alula_workspace_symbols_cancel');

  late final Pointer<Utf8> Function(int, int) _documentSymbolsStart =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64),
          Pointer<Utf8> Function(int, int)>('alula_document_symbols_start');

  late final Pointer<Utf8> Function(int) _documentSymbolsPoll =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64),
          Pointer<Utf8> Function(int)>('alula_document_symbols_poll');

  late final Pointer<Utf8> Function(int) _documentSymbolsCancel =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64),
          Pointer<Utf8> Function(int)>('alula_document_symbols_cancel');

  late final Pointer<Utf8> Function(int) _semanticTokensStatus = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64),
        Pointer<Utf8> Function(int)
      >('alula_semantic_tokens_status');

  late final Pointer<Utf8> Function(int, int, int, int, int)
  _semanticTokensViewStart = lib
      .lookupFunction<
        Pointer<Utf8> Function(Uint64, Uint64, Uint64, Uint8, Uint64),
        Pointer<Utf8> Function(int, int, int, int, int)
      >('alula_semantic_tokens_view_start');

  late final void Function(int) clearSemanticTokens = lib
      .lookupFunction<Void Function(Uint64), void Function(int)>(
        'alula_semantic_tokens_clear',
      );

  late final Pointer<Utf8> Function(int, int) _semanticTokensStart =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint64),
          Pointer<Utf8> Function(int, int)>('alula_semantic_tokens_start');

  late final Pointer<Utf8> Function(int) _semanticTokensPoll =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64),
          Pointer<Utf8> Function(int)>('alula_semantic_tokens_poll');

  late final Pointer<Utf8> Function(int) _semanticTokensCancel =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64),
          Pointer<Utf8> Function(int)>('alula_semantic_tokens_cancel');

  late final Pointer<Utf8> Function(int) _syntax = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_syntax',
  );

  late final Pointer<Utf8> Function(int) _symbols = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_symbols',
  );

  late final Pointer<Utf8> Function(Pointer<Utf8>) _wsStat =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>('alula_ws_stat');

  late final Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>, bool)
      _wsCreateEntry = lib.lookupFunction<
          Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>, Bool),
          Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>, bool)>(
    'alula_ws_create_entry',
  );

  late final Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>)
      _wsRenameEntry = lib.lookupFunction<
          Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>)>(
    'alula_ws_rename_entry',
  );

  late final Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>) _wsMoveEntry =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>)>(
    'alula_ws_move_entry',
  );

  late final Pointer<Utf8> Function(Pointer<Utf8>) _wsResourceEditBegin =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>('alula_ws_resource_edit_begin');

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _wsResourceEditStep =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
          Pointer<Utf8> Function(int, Pointer<Utf8>)>('alula_ws_resource_edit_step');

  late final Pointer<Utf8> Function(int, int) _wsResourceEditAction =
      lib.lookupFunction<Pointer<Utf8> Function(Uint64, Uint8),
          Pointer<Utf8> Function(int, int)>('alula_ws_resource_edit_action');

  late final Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>) _wsCopyEntry =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>)>(
    'alula_ws_copy_entry',
  );

  late final Pointer<Utf8> Function(Pointer<Utf8>) _wsDeleteOperation =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>('alula_ws_delete_operation');

  late final Pointer<Utf8> Function(Pointer<Utf8>) _wsListDir =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>('alula_ws_list_dir');

  late final Pointer<Utf8> Function(Pointer<Utf8>) _wsReadFile =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>('alula_ws_read_file');

  late final Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>)
      _wsReadFileDocument = lib.lookupFunction<
          Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>)>(
    'alula_ws_read_file_document',
  );

  late final Pointer<Utf8> Function(
          Pointer<Utf8>, Pointer<Utf8>, Pointer<Uint8>, int)
      _docRestoreSnapshot = lib.lookupFunction<
          Pointer<Utf8> Function(
              Pointer<Utf8>, Pointer<Utf8>, Pointer<Uint8>, Size),
          Pointer<Utf8> Function(
              Pointer<Utf8>, Pointer<Utf8>, Pointer<Uint8>, int)>(
    'alula_doc_restore_snapshot',
  );

  late final Pointer<Utf8> Function(int, Pointer<Utf8>, int) _docSaveFile =
      lib.lookupFunction<
          Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Uint64),
          Pointer<Utf8> Function(
              int, Pointer<Utf8>, int)>('alula_doc_save_file');

  late final Pointer<Utf8> Function(
    int,
    Pointer<Utf8>,
    int,
    Pointer<Utf8>,
    int,
    Pointer<Utf8>,
  ) _docSaveFileWithOptions = lib.lookupFunction<
      Pointer<Utf8> Function(
          Uint64, Pointer<Utf8>, Uint64, Pointer<Utf8>, Uint8, Pointer<Utf8>),
      Pointer<Utf8> Function(
          int, Pointer<Utf8>, int, Pointer<Utf8>, int, Pointer<Utf8>)>(
    'alula_doc_save_file_with_options',
  );

  late final Pointer<Utf8> Function(int) _lspDidSave = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64), Pointer<Utf8> Function(int)>(
    'alula_lsp_did_save',
  );

  late final void Function(Pointer<Utf8>) _stringFree = lib.lookupFunction<
      Void Function(Pointer<Utf8>), void Function(Pointer<Utf8>)>(
    'alula_string_free',
  );

  late final _phpLint = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>)>('alula_php_lint');

  String phpLintJson(int owner, String request) {
    final input = request.toNativeUtf8();
    try {
      return _takeJson(_phpLint(owner, input));
    } finally {
      malloc.free(input);
    }
  }

  late final _emmetWorkspace = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>, Pointer<Utf8>)>(
    'alula_lsp_emmet_workspace',
  );

  late final _emmetAbbreviation = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>)>('alula_lsp_emmet_abbreviation');

  String emmetWorkspaceJson(int id, String root, String request) =>
      _scopedWorkspaceJson(_emmetWorkspace, id, root, request);

  String emmetAbbreviationJson(int id, String request) {
    final input = request.toNativeUtf8();
    try {
      return _takeJson(_emmetAbbreviation(id, input));
    } finally {
      malloc.free(input);
    }
  }

  AlulaFfi(this.lib);

  /// 读取返回的 JSON 字符串并立即释放 Rust 侧内存。
  String _takeJson(Pointer<Utf8> ptr) {
    assert(ptr != nullptr);
    final s = ptr.toDartString();
    _stringFree(ptr);
    return s;
  }

  late final Pointer<Utf8> Function(Pointer<Utf8>) _gitProbe =
      lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)>('alula_git_probe');

  String gitProbe(String requestJson) {
    final request = requestJson.toNativeUtf8();
    try {
      return _takeJson(_gitProbe(request));
    } finally {
      malloc.free(request);
    }
  }

  String mergeProjectJson(String requestJson) {
    final request = requestJson.toNativeUtf8();
    try {
      return _takeJson(_mergeProjectJson(request));
    } finally {
      malloc.free(request);
    }
  }

  String mergeCombinationCandidateJson(String requestJson) {
    final request = requestJson.toNativeUtf8();
    try {
      return _takeJson(_mergeCombinationCandidateJson(request));
    } finally {
      malloc.free(request);
    }
  }

  String textTransformCaseJson(String requestJson) {
    final p = requestJson.toNativeUtf8();
    try {
      return _takeJson(_textTransformCase(p));
    } finally {
      malloc.free(p);
    }
  }

  String textTransformTitleCaseJson(String requestJson) {
    final p = requestJson.toNativeUtf8();
    try {
      return _takeJson(_textTransformTitleCase(p));
    } finally {
      malloc.free(p);
    }
  }

  String textTransformCamelCaseJson(String requestJson) {
    final p = requestJson.toNativeUtf8();
    try {
      return _takeJson(_textTransformCamelCase(p));
    } finally {
      malloc.free(p);
    }
  }

  String textTransformSnakeCaseJson(String requestJson) {
    final p = requestJson.toNativeUtf8();
    try {
      return _takeJson(_textTransformSnakeCase(p));
    } finally {
      malloc.free(p);
    }
  }

  String textTransformPascalCaseJson(String requestJson) {
    final p = requestJson.toNativeUtf8();
    try {
      return _takeJson(_textTransformPascalCase(p));
    } finally {
      malloc.free(p);
    }
  }

  String textAdjustNumberJson(String requestJson) {
    final p = requestJson.toNativeUtf8();
    try {
      return _takeJson(_textAdjustNumber(p));
    } finally {
      malloc.free(p);
    }
  }

  String docOpenJson(int id, String content) {
    final p = content.toNativeUtf8();
    try {
      return _takeJson(_docOpen(id, p));
    } finally {
      malloc.free(p);
    }
  }

  String docSetSavepointJson(int id, String content) {
    final p = content.toNativeUtf8();
    try {
      return _takeJson(_docSetSavepoint(id, p));
    } finally {
      malloc.free(p);
    }
  }

  String docMarkSavedJson(int id) => _takeJson(_docMarkSaved(id));

  String docIsDirtyJson(int id) => _takeJson(_docIsDirty(id));

  String docSavepointMatchesJson(int id, String content) {
    final p = content.toNativeUtf8();
    try {
      return _takeJson(_docSavepointMatches(id, p));
    } finally {
      malloc.free(p);
    }
  }

  String docApplyJson(int id, int baseVersion, String opsJson) {
    final p = opsJson.toNativeUtf8();
    try {
      return _takeJson(_docApply(id, baseVersion, p));
    } finally {
      malloc.free(p);
    }
  }

  String workspaceEditTransactionJson(String editsJson) {
    final p = editsJson.toNativeUtf8();
    try {
      return _takeJson(_workspaceEditTransaction(p));
    } finally {
      malloc.free(p);
    }
  }

  String docResyncJson(int id) => _takeJson(_docResync(id));

  String docReadRangeJson(int id, int startUtf16, int maxLenUtf16) =>
      _takeJson(_docReadRange(id, startUtf16, maxLenUtf16));

  String docLineOffsetJson(int id, int line) =>
      _takeJson(_docLineOffset(id, line));

  String docColumnSelectionsJson(
    int id,
    int anchorLine,
    int anchorColumnUtf16,
    int activeLine,
    int activeColumnUtf16,
    int maxSelections,
  ) =>
      _takeJson(_docColumnSelections(
        id,
        anchorLine,
        anchorColumnUtf16,
        activeLine,
        activeColumnUtf16,
        maxSelections,
      ));

  String docLineBoundaryJson(int id, int offsetUtf16) =>
      _takeJson(_docLineBoundary(id, offsetUtf16));

  String docLinkAtJson(int id, int offsetUtf16) =>
      _takeJson(_docLinkAt(id, offsetUtf16));

  String docWordPartOffsetJson(int id, int offsetUtf16, int direction) =>
      _takeJson(_docWordPartOffset(id, offsetUtf16, direction));

  String docDeleteWordRangesJson(
    int id,
    List<int> offsetsUtf16,
    int direction,
  ) {
    final offsets = jsonEncode(offsetsUtf16).toNativeUtf8();
    try {
      return _takeJson(_docDeleteWordRanges(id, offsets, direction));
    } finally {
      malloc.free(offsets);
    }
  }

  String docDeleteLineRangesJson(
    int id,
    List<List<int>> selectionsUtf16,
    int direction,
  ) {
    final selections = jsonEncode(selectionsUtf16).toNativeUtf8();
    try {
      return _takeJson(_docDeleteLineRanges(id, selections, direction));
    } finally {
      malloc.free(selections);
    }
  }

  String docTransposeRangesJson(int id, List<int> offsetsUtf16) {
    final offsets = jsonEncode(offsetsUtf16).toNativeUtf8();
    try {
      return _takeJson(_docTransposeRanges(id, offsets));
    } finally {
      malloc.free(offsets);
    }
  }

  String docToggleLineCommentJson(
    int id,
    List<List<int>> selectionsUtf16,
    String lineComment, {
    bool? noIndent,
  }) {
    final request = jsonEncode({
      'id': id,
      'selections': selectionsUtf16,
      'lineComment': lineComment,
      if (noIndent != null) 'noIndent': noIndent,
    }).toNativeUtf8();
    try {
      return _takeJson(_docToggleLineComment(request));
    } finally {
      malloc.free(request);
    }
  }

  String docInspectEditingJson(Map<String, Object?> arguments) {
    final request = jsonEncode(arguments).toNativeUtf8();
    try {
      return _takeJson(_inspectEditing(request));
    } finally {
      malloc.free(request);
    }
  }

  String configuredLinePlanJson(Map<String, Object?> arguments) {
    final request = jsonEncode(arguments).toNativeUtf8();
    try {
      return _takeJson(_planConfiguredLines(request));
    } finally {
      malloc.free(request);
    }
  }

  String docToggleBlockCommentJson(
    int id,
    List<List<int>> selectionsUtf16,
    String startToken,
    String endToken, {
    required bool insertSpace,
  }) {
    final request = jsonEncode({
      'id': id,
      'selections': selectionsUtf16,
      'startToken': startToken,
      'endToken': endToken,
      'insertSpace': insertSpace,
    }).toNativeUtf8();
    try {
      return _takeJson(_docToggleBlockComment(request));
    } finally {
      malloc.free(request);
    }
  }

  String docTrimTrailingWhitespaceJson(int id) =>
      _takeJson(_docTrimTrailingWhitespace(id));

  String docConvertIndentationJson(
    int id, {
    required bool insertSpaces,
    required int tabSize,
  }) =>
      _takeJson(_docConvertIndentation(id, insertSpaces ? 1 : 0, tabSize));

  String docOvertypePasteRangesJson(
    int id,
    List<List<int>> selectionsUtf16,
  ) {
    final selections = jsonEncode(selectionsUtf16).toNativeUtf8();
    try {
      return _takeJson(_docOvertypePasteRanges(id, selections));
    } finally {
      malloc.free(selections);
    }
  }

  String docPositionJson(int id, int offsetUtf16) =>
      _takeJson(_docPosition(id, offsetUtf16));

  String docPositionOffsetJson(int id, int line, int character) =>
      _takeJson(_docPositionOffset(id, line, character));

  String docReadLinesJson(
    int id,
    int firstLine,
    int maxLines,
    int horizontalStartUtf16,
    int maxLineUtf16,
    int maxTotalUtf16,
  ) =>
      _takeJson(_docReadLines(
        id,
        firstLine,
        maxLines,
        horizontalStartUtf16,
        maxLineUtf16,
        maxTotalUtf16,
      ));

  String docMinimapSampleJson(int id) => _takeJson(_docMinimapSample(id));

  String docRetainViewJson(int id) => _takeJson(_docRetainView(id));

  String docCloseJson(int id) => _takeJson(_docClose(id));

  String docSetUriJson(int id, String uri) {
    final p = uri.toNativeUtf8();
    try {
      return _takeJson(_docSetUri(id, p));
    } finally {
      malloc.free(p);
    }
  }

  late final _htmlWorkspace = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>, Pointer<Utf8>)>(
      'alula_lsp_html_workspace');
  late final _htmlConfigure = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>)>('alula_lsp_html_configure');
  late final _stylesheetWorkspace = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>, Pointer<Utf8>)>(
      'alula_lsp_stylesheet_workspace');
  late final _stylesheetConfigure = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>)>(
      'alula_lsp_stylesheet_configure');
  late final _jsonWorkspace = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>, Pointer<Utf8>)>(
      'alula_lsp_json_workspace');
  late final _markdownWorkspace = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>, Pointer<Utf8>)>(
      'alula_lsp_markdown_workspace');
  late final _jsonConfigure = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>)>('alula_lsp_json_configure');
  late final _markdownConfigure = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>)>(
      'alula_lsp_markdown_configure');
  late final _phpWorkspace = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>, Pointer<Utf8>)>(
      'alula_lsp_php_workspace');
  late final _phpConfigure = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>),
      Pointer<Utf8> Function(int, Pointer<Utf8>)>('alula_lsp_php_configure');
  late final _documentLinks = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Uint64),
      Pointer<Utf8> Function(int, int)>('alula_lsp_document_links');

  late final _htmlEditing = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Uint64, UintPtr, Uint8),
      Pointer<Utf8> Function(int, int, int, int)>('alula_lsp_html_editing');

  String htmlEditingJson(int id, int version, int offset, int operation) =>
      _takeJson(_htmlEditing(id, version, offset, operation));

  String htmlWorkspaceJson(int id, String root, String request) =>
      _scopedWorkspaceJson(_htmlWorkspace, id, root, request);

  String stylesheetWorkspaceJson(int id, String root, String request) =>
      _scopedWorkspaceJson(_stylesheetWorkspace, id, root, request);

  String jsonWorkspaceJson(int id, String root, String request) =>
      _scopedWorkspaceJson(_jsonWorkspace, id, root, request);

  String markdownWorkspaceJson(int id, String root, String request) =>
      _scopedWorkspaceJson(_markdownWorkspace, id, root, request);

  String phpWorkspaceJson(int id, String root, String request) =>
      _scopedWorkspaceJson(_phpWorkspace, id, root, request);

  String _scopedWorkspaceJson(
    Pointer<Utf8> Function(int, Pointer<Utf8>, Pointer<Utf8>) call,
    int id,
    String root,
    String request,
  ) {
    final rootPointer = root.toNativeUtf8();
    final requestPointer = request.toNativeUtf8();
    try {
      return _takeJson(call(id, rootPointer, requestPointer));
    } finally {
      malloc.free(rootPointer);
      malloc.free(requestPointer);
    }
  }

  String htmlConfigureJson(int id, String settings) =>
      _scopedConfigureJson(_htmlConfigure, id, settings);

  String stylesheetConfigureJson(int id, String settings) =>
      _scopedConfigureJson(_stylesheetConfigure, id, settings);

  String jsonConfigureJson(int id, String settings) =>
      _scopedConfigureJson(_jsonConfigure, id, settings);

  String markdownConfigureJson(int id, String settings) =>
      _scopedConfigureJson(_markdownConfigure, id, settings);

  String phpConfigureJson(int id, String settings) =>
      _scopedConfigureJson(_phpConfigure, id, settings);

  String _scopedConfigureJson(
    Pointer<Utf8> Function(int, Pointer<Utf8>) call,
    int id,
    String settings,
  ) {
    final pointer = settings.toNativeUtf8();
    try {
      return _takeJson(call(id, pointer));
    } finally {
      malloc.free(pointer);
    }
  }

  String documentLinksJson(int id, int version) =>
      _takeJson(_documentLinks(id, version));

  String lspStartJson(int id, String workspaceRoot, String cmdJson) {
    final r = workspaceRoot.toNativeUtf8();
    final c = cmdJson.toNativeUtf8();
    try {
      return _takeJson(_lspStart(id, r, c));
    } finally {
      malloc.free(r);
      malloc.free(c);
    }
  }

  String lspStopJson(int id) => _takeJson(_lspStop(id));

  String lspShutdownWorkspaceJson(String workspaceRoot) {
    final root = workspaceRoot.toNativeUtf8();
    try {
      return _takeJson(_lspShutdownWorkspace(root));
    } finally {
      malloc.free(root);
    }
  }

  String lspAttachRunningJson(int id, String workspaceRoot) {
    final root = workspaceRoot.toNativeUtf8();
    try {
      return _takeJson(_lspAttachRunning(id, root));
    } finally {
      malloc.free(root);
    }
  }

  String lspWorkspaceStatusJson(String workspaceRoot) {
    final root = workspaceRoot.toNativeUtf8();
    try {
      return _takeJson(_lspWorkspaceStatus(root));
    } finally {
      malloc.free(root);
    }
  }

  String resourceStatusJson() => _takeJson(_resourceStatus());

  String processSnapshotJson() => _takeJson(_processSnapshot());

  String processRegisterJson(
      int pid, String kind, String label, String? workspace) {
    final nativeKind = kind.toNativeUtf8();
    final nativeLabel = label.toNativeUtf8();
    final nativeWorkspace = workspace?.toNativeUtf8();
    try {
      return _takeJson(_processRegister(
        pid,
        nativeKind,
        nativeLabel,
        nativeWorkspace ?? nullptr,
      ));
    } finally {
      malloc.free(nativeKind);
      malloc.free(nativeLabel);
      if (nativeWorkspace != null) malloc.free(nativeWorkspace);
    }
  }

  String processUnregisterJson(int pid) => _takeJson(_processUnregister(pid));

  String lspDidOpenJson(int id, String languageId) {
    final p = languageId.toNativeUtf8();
    try {
      return _takeJson(_lspDidOpen(id, p));
    } finally {
      malloc.free(p);
    }
  }

  String lspDidCloseJson(int id) => _takeJson(_lspDidClose(id));

  String diagnosticsJson(int id) => _takeJson(_diagnostics(id));

  String lspNextUnopenedDiagnosticJson(int id, String query) {
    final input = query.toNativeUtf8();
    try {
      return _takeJson(_lspNextUnopenedDiagnostic(id, input));
    } finally {
      malloc.free(input);
    }
  }

  String lspUnopenedDiagnosticsPageJson(int id, String query) {
    final input = query.toNativeUtf8();
    try {
      return _takeJson(_lspUnopenedDiagnosticsPage(id, input));
    } finally {
      malloc.free(input);
    }
  }

  String completionJson(int id, int offsetUtf16, int timeoutMs) =>
      _takeJson(_completion(id, offsetUtf16, timeoutMs));

  String completionStartJson(int id, int offsetUtf16, int timeoutMs) =>
      _takeJson(_completionStart(id, offsetUtf16, timeoutMs));

  String completionStartContextJson(
    int id,
    int offsetUtf16,
    int timeoutMs,
    int triggerKind,
    String? triggerCharacter,
  ) {
    final pointer = triggerCharacter?.toNativeUtf8() ?? nullptr;
    try {
      return _takeJson(_completionStartContext(
          id, offsetUtf16, timeoutMs, triggerKind, pointer));
    } finally {
      if (pointer != nullptr) malloc.free(pointer);
    }
  }

  String completionCommandStartJson(
    int id,
    int version,
    int languageGeneration,
    String commandJson,
  ) {
    final command = commandJson.toNativeUtf8();
    try {
      return _takeJson(
        _completionCommandStart(id, version, languageGeneration, command),
      );
    } finally {
      malloc.free(command);
    }
  }

  String completionResolveStartJson(
    int id,
    int version,
    int languageGeneration,
    String itemJson,
  ) {
    final item = itemJson.toNativeUtf8();
    try {
      return _takeJson(
        _completionResolveStart(id, version, languageGeneration, item),
      );
    } finally {
      malloc.free(item);
    }
  }

  String completionTriggersJson(int id) => _takeJson(_completionTriggers(id));

  String completionPollJson(int requestId) =>
      _takeJson(_completionPoll(requestId));

  String completionCancelJson(int requestId) =>
      _takeJson(_completionCancel(requestId));

  String signatureHelpProviderJson(int id) =>
      _takeJson(_signatureHelpProvider(id));

  String signatureHelpStartJson(
    int id,
    int offsetUtf16,
    int timeoutMs,
    String context,
  ) {
    final pointer = context.toNativeUtf8();
    try {
      return _takeJson(
        _signatureHelpStart(id, offsetUtf16, timeoutMs, pointer),
      );
    } finally {
      malloc.free(pointer);
    }
  }

  String signatureHelpPollJson(int requestId) =>
      _takeJson(_signatureHelpPoll(requestId));

  String signatureHelpCancelJson(int requestId) =>
      _takeJson(_signatureHelpCancel(requestId));

  String selectionRangesStartJson(int id, String offsets, int timeoutMs) {
    final pointer = offsets.toNativeUtf8();
    try {
      return _takeJson(_selectionRangesStart(id, pointer, timeoutMs));
    } finally {
      malloc.free(pointer);
    }
  }

  String selectionRangesPollJson(int requestId) =>
      _takeJson(_selectionRangesPoll(requestId));

  String selectionRangesCancelJson(int requestId) =>
      _takeJson(_selectionRangesCancel(requestId));

  String foldingRangesStartJson(int id, int limit, int timeoutMs) =>
      _takeJson(_foldingRangesStart(id, limit, timeoutMs));

  String foldingRangesPollJson(int requestId) =>
      _takeJson(_foldingRangesPoll(requestId));

  String foldingRangesCancelJson(int requestId) =>
      _takeJson(_foldingRangesCancel(requestId));

  String documentHighlightsStartJson(int id, int offsetUtf16, int timeoutMs) =>
      _takeJson(_documentHighlightsStart(id, offsetUtf16, timeoutMs));

  String documentHighlightsPollJson(int requestId) =>
      _takeJson(_documentHighlightsPoll(requestId));

  String documentHighlightsCancelJson(int requestId) =>
      _takeJson(_documentHighlightsCancel(requestId));

  String hoverStartJson(int id, int offsetUtf16, int timeoutMs) =>
      _takeJson(_hoverStart(id, offsetUtf16, timeoutMs));

  String hoverPollJson(int requestId) => _takeJson(_hoverPoll(requestId));

  String hoverCancelJson(int requestId) => _takeJson(_hoverCancel(requestId));

  String definitionStartJson(int id, int offsetUtf16, int timeoutMs) =>
      _takeJson(_definitionStart(id, offsetUtf16, timeoutMs));

  String symbolLocationStartJson(
    int id,
    int offsetUtf16,
    int kind,
    int timeoutMs,
  ) =>
      _takeJson(_symbolLocationStart(id, offsetUtf16, kind, timeoutMs));

  String definitionPollJson(int requestId) =>
      _takeJson(_definitionPoll(requestId));

  String definitionCancelJson(int requestId) =>
      _takeJson(_definitionCancel(requestId));

  String formattingTriggersJson(int id) => _takeJson(_formattingTriggers(id));

  String formattingStartJson(int id, String request) {
    final data = request.toNativeUtf8();
    try {
      return _takeJson(_formattingStart(id, data));
    } finally {
      malloc.free(data);
    }
  }

  String formattingPollJson(int request) => _takeJson(_formattingPoll(request));

  void cancelFormatting(int request) {
    _takeJson(_formattingCancel(request));
  }

  String codeLensStatusJson(int id) => _takeJson(_codeLensStatus(id));

  String codeLensStartJson(int id, String request) {
    final data = request.toNativeUtf8();
    try {
      return _takeJson(_codeLensStart(id, data));
    } finally {
      malloc.free(data);
    }
  }

  String codeLensPollJson(int request, int operation) =>
      _takeJson(_codeLensPoll(request, operation));

  void cancelCodeLens(int request, int operation) {
    _takeJson(_codeLensCancel(request, operation));
  }

  String inlayHintStatusJson(int id) => _takeJson(_inlayHintStatus(id));

  String inlayHintStartJson(int id, String request) {
    final data = request.toNativeUtf8();
    try {
      return _takeJson(_inlayHintStart(id, data));
    } finally {
      malloc.free(data);
    }
  }

  String inlayHintPollJson(int request, int operation) =>
      _takeJson(_inlayHintPoll(request, operation));

  void cancelInlayHint(int request, int operation) {
    _takeJson(_inlayHintCancel(request, operation));
  }

  String documentColorGenerationJson(int id) =>
      _takeJson(_documentColorGeneration(id));

  String defaultDocumentColorsJson(int id, int version) =>
      _takeJson(_defaultDocumentColors(id, version));

  String documentColorStartJson(int id, String request) {
    final data = request.toNativeUtf8();
    try {
      return _takeJson(_documentColorStart(id, data));
    } finally {
      malloc.free(data);
    }
  }

  String documentColorPollJson(int request, int operation) =>
      _takeJson(_documentColorPoll(request, operation));

  void cancelDocumentColor(int request, int operation) {
    _takeJson(_documentColorCancel(request, operation));
  }

  String codeActionStartJson(int id, String request) {
    final data = request.toNativeUtf8();
    try {
      return _takeJson(_codeActionStart(id, data));
    } finally {
      malloc.free(data);
    }
  }

  String codeActionPollJson(int request, int operation) =>
      _takeJson(_codeActionPoll(request, operation));

  void cancelCodeAction(int request, int operation) {
    _takeJson(_codeActionCancel(request, operation));
  }

  String renameStartJson(int id, int offset, String? newName, int timeoutMs) {
    if (newName == null) {
      return _takeJson(_renamePrepareStart(id, offset, timeoutMs));
    }
    final name = newName.toNativeUtf8();
    try {
      return _takeJson(_renameApplyStart(id, offset, name, timeoutMs));
    } finally {
      malloc.free(name);
    }
  }

  late final _markdownMoveStart = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Uint64),
      Pointer<Utf8> Function(int, Pointer<Utf8>, int)>(
      'alula_markdown_move_start');

  String markdownMoveStartJson(int id, String request, int timeoutMs) {
    final pointer = request.toNativeUtf8();
    try {
      return _takeJson(_markdownMoveStart(id, pointer, timeoutMs));
    } finally {
      malloc.free(pointer);
    }
  }

  String renamePollJson(int request, bool prepare) =>
      _takeJson(_renamePoll(request, prepare ? 1 : 0));

  String renameCancelJson(int request, bool prepare) =>
      _takeJson(_renameCancel(request, prepare ? 1 : 0));

  String referencesStartJson(
    int id,
    int offsetUtf16,
    bool includeDeclaration,
    int timeoutMs,
  ) =>
      _takeJson(
        _referencesStart(
            id, offsetUtf16, includeDeclaration ? 1 : 0, timeoutMs),
      );

  String markdownFileReferencesStartJson(int id, int timeoutMs) =>
      _takeJson(_markdownFileReferencesStart(id, timeoutMs));

  String referencesPollJson(int requestId) =>
      _takeJson(_referencesPoll(requestId));

  String referencesCancelJson(int requestId) =>
      _takeJson(_referencesCancel(requestId));

  String hierarchyPrepareStartJson(
    int id,
    int offsetUtf16,
    int kind,
    int timeoutMs,
  ) => _takeJson(_hierarchyPrepareStart(id, offsetUtf16, kind, timeoutMs));

  String hierarchyExpandStartJson(
    int id,
    int version,
    int direction,
    String item,
    int timeoutMs,
  ) {
    final nativeItem = item.toNativeUtf8();
    try {
      return _takeJson(
        _hierarchyExpandStart(id, version, direction, nativeItem, timeoutMs),
      );
    } finally {
      malloc.free(nativeItem);
    }
  }

  String hierarchyPollJson(int requestId) =>
      _takeJson(_hierarchyPoll(requestId));

  String hierarchyCancelJson(int requestId) =>
      _takeJson(_hierarchyCancel(requestId));

  String workspaceSymbolsStartJson(int id, String query, int timeoutMs) {
    final nativeQuery = query.toNativeUtf8();
    try {
      return _takeJson(_workspaceSymbolsStart(id, nativeQuery, timeoutMs));
    } finally {
      malloc.free(nativeQuery);
    }
  }

  String workspaceSymbolResolveStartJson(
    int id,
    int generation,
    String item,
    int timeoutMs,
  ) {
    final nativeItem = item.toNativeUtf8();
    try {
      return _takeJson(
        _workspaceSymbolResolveStart(id, generation, nativeItem, timeoutMs),
      );
    } finally {
      malloc.free(nativeItem);
    }
  }

  String workspaceSymbolsPollJson(int requestId) =>
      _takeJson(_workspaceSymbolsPoll(requestId));
  String workspaceSymbolsCancelJson(int requestId) =>
      _takeJson(_workspaceSymbolsCancel(requestId));

  String documentSymbolsStartJson(int id, int timeoutMs) =>
      _takeJson(_documentSymbolsStart(id, timeoutMs));

  String documentSymbolsPollJson(int requestId) =>
      _takeJson(_documentSymbolsPoll(requestId));

  String documentSymbolsCancelJson(int requestId) =>
      _takeJson(_documentSymbolsCancel(requestId));

  String semanticTokensStatusJson(int id) => _takeJson(_semanticTokensStatus(id));

  String semanticTokensViewStartJson(int id, int start, int end, int timeoutMs) =>
      _takeJson(_semanticTokensViewStart(id, start, end, 1, timeoutMs));

  String semanticTokensStartJson(int id, int timeoutMs) =>
      _takeJson(_semanticTokensStart(id, timeoutMs));

  String semanticTokensPollJson(int requestId) =>
      _takeJson(_semanticTokensPoll(requestId));

  String semanticTokensCancelJson(int requestId) =>
      _takeJson(_semanticTokensCancel(requestId));

  String syntaxJson(int id) => _takeJson(_syntax(id));

  late final _syntaxForView = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Uint64, Pointer<Utf8>, Uint32, Uint32),
      Pointer<Utf8> Function(int, int, Pointer<Utf8>, int, int)>(
    'alula_syntax_for_view',
  );

  String syntaxForViewJson(
    int id,
    int version,
    String language,
    int start,
    int end,
  ) {
    final pointer = language.toNativeUtf8();
    try {
      return _takeJson(_syntaxForView(id, version, pointer, start, end));
    } finally {
      malloc.free(pointer);
    }
  }

  late final _syntaxLanguageAt = lib.lookupFunction<
      Pointer<Utf8> Function(Uint64, Uint64, Pointer<Utf8>, Uint64),
      Pointer<Utf8> Function(int, int, Pointer<Utf8>, int)>(
    'alula_syntax_language_at',
  );

  String syntaxLanguageAtJson(int id, int version, String language, int caret) {
    final pointer = language.toNativeUtf8();
    try {
      return _takeJson(_syntaxLanguageAt(id, version, pointer, caret));
    } finally {
      malloc.free(pointer);
    }
  }

  late final _detectLocalLanguages = lib.lookupFunction<
      Pointer<Utf8> Function(Pointer<Uint8>, Size, Pointer<Uint8>, Size),
      Pointer<Utf8> Function(Pointer<Uint8>, int, Pointer<Uint8>, int)>(
    'alula_detect_local_languages',
  );

  String detectLocalLanguagesJson(String sample, Uint8List weights) {
    final sampleBytes = utf8.encode(sample);
    final samplePointer = malloc<Uint8>(sampleBytes.length);
    final weightsPointer = malloc<Uint8>(weights.length);
    try {
      samplePointer.asTypedList(sampleBytes.length).setAll(0, sampleBytes);
      weightsPointer.asTypedList(weights.length).setAll(0, weights);
      return _takeJson(_detectLocalLanguages(
        samplePointer, sampleBytes.length, weightsPointer, weights.length,
      ));
    } finally {
      malloc.free(weightsPointer);
      malloc.free(samplePointer);
    }
  }

  String symbolsJson(int id) => _takeJson(_symbols(id));

  String wsStatJson(String path) {
    final p = path.toNativeUtf8();
    try {
      return _takeJson(_wsStat(p));
    } finally {
      malloc.free(p);
    }
  }

  String wsCreateEntryJson(String parent, String relative, bool directory) {
    final parentPointer = parent.toNativeUtf8();
    final relativePointer = relative.toNativeUtf8();
    try {
      return _takeJson(
          _wsCreateEntry(parentPointer, relativePointer, directory));
    } finally {
      malloc.free(relativePointer);
      malloc.free(parentPointer);
    }
  }

  String wsRenameEntryJson(String source, String name) {
    final sourcePointer = source.toNativeUtf8();
    final namePointer = name.toNativeUtf8();
    try {
      return _takeJson(_wsRenameEntry(sourcePointer, namePointer));
    } finally {
      malloc.free(namePointer);
      malloc.free(sourcePointer);
    }
  }

  String wsResourceEditBeginJson(String roots) {
    final pointer = roots.toNativeUtf8();
    try {
      return _takeJson(_wsResourceEditBegin(pointer));
    } finally {
      malloc.free(pointer);
    }
  }

  String wsResourceEditStepJson(int id, String operation) {
    final pointer = operation.toNativeUtf8();
    try {
      return _takeJson(_wsResourceEditStep(id, pointer));
    } finally {
      malloc.free(pointer);
    }
  }

  String wsResourceEditActionJson(int id, int action) =>
      _takeJson(_wsResourceEditAction(id, action));

  String wsMoveEntryJson(String source, String destination) {
    final sourcePointer = source.toNativeUtf8();
    final destinationPointer = destination.toNativeUtf8();
    try {
      return _takeJson(_wsMoveEntry(sourcePointer, destinationPointer));
    } finally {
      malloc.free(destinationPointer);
      malloc.free(sourcePointer);
    }
  }

  String wsCopyEntryJson(String source, String parent) {
    final sourcePointer = source.toNativeUtf8();
    final parentPointer = parent.toNativeUtf8();
    try {
      return _takeJson(_wsCopyEntry(sourcePointer, parentPointer));
    } finally {
      malloc.free(parentPointer);
      malloc.free(sourcePointer);
    }
  }

  String wsDeleteOperationJson(String request) {
    final pointer = request.toNativeUtf8();
    try {
      return _takeJson(_wsDeleteOperation(pointer));
    } finally {
      malloc.free(pointer);
    }
  }

  String wsListDirJson(String path) {
    final p = path.toNativeUtf8();
    try {
      return _takeJson(_wsListDir(p));
    } finally {
      malloc.free(p);
    }
  }

  String wsReadFileJson(String path) {
    final p = path.toNativeUtf8();
    try {
      return _takeJson(_wsReadFile(p));
    } finally {
      malloc.free(p);
    }
  }

  String wsReadFileDocumentJson(String path, String? encodingOverride) {
    final p = path.toNativeUtf8();
    final encoding = encodingOverride?.toNativeUtf8();
    try {
      return _takeJson(
        _wsReadFileDocument(
          p,
          encoding ?? Pointer<Utf8>.fromAddress(0),
        ),
      );
    } finally {
      malloc.free(p);
      if (encoding != null) malloc.free(encoding);
    }
  }

  String docRestoreSnapshotJson(
      String path, String snapshot, Uint8List? expected) {
    final target = path.toNativeUtf8();
    final source = snapshot.toNativeUtf8();
    final buffer = expected == null
        ? nullptr.cast<Uint8>()
        : malloc<Uint8>(expected.isEmpty ? 1 : expected.length);
    try {
      if (expected != null) {
        buffer.asTypedList(expected.length).setAll(0, expected);
      }
      return _takeJson(
          _docRestoreSnapshot(target, source, buffer, expected?.length ?? 0));
    } finally {
      if (expected != null) malloc.free(buffer);
      malloc.free(source);
      malloc.free(target);
    }
  }

  String docSaveFileJson(int id, String path, int baseVersion) {
    final p = path.toNativeUtf8();
    try {
      return _takeJson(_docSaveFile(id, p, baseVersion));
    } finally {
      malloc.free(p);
    }
  }

  String docSaveFileWithOptionsJson(
    int id,
    String path,
    int baseVersion,
    String encodingId,
    bool bom,
    String lineEndingId,
  ) {
    final p = path.toNativeUtf8();
    final encoding = encodingId.toNativeUtf8();
    final lineEnding = lineEndingId.toNativeUtf8();
    try {
      return _takeJson(
        _docSaveFileWithOptions(
          id,
          p,
          baseVersion,
          encoding,
          bom ? 1 : 0,
          lineEnding,
        ),
      );
    } finally {
      malloc.free(p);
      malloc.free(encoding);
      malloc.free(lineEnding);
    }
  }

  String lspDidSaveJson(int id) => _takeJson(_lspDidSave(id));
}
