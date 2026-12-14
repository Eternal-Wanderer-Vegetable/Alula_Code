import 'language_provider_registry.dart';
import 'workspace_edit.dart';

typedef FormattingSelection = ({int start, int end});

/// One immutable formatting input. Selection offsets use UTF-16 code units.
class LanguageFormattingRequest {
  const LanguageFormattingRequest({
    required this.resource,
    required this.documentId,
    required this.version,
    required this.text,
    required this.selections,
    required this.options,
    required this.cancelSignal,
  });

  final Uri resource;
  final int documentId;
  final int version;
  final String text;

  /// Null requests whole-document formatting.
  final List<FormattingSelection>? selections;
  final Map<String, Object> options;
  final Future<void> cancelSignal;
}

/// A formatter can participate in the workbench's resource and language
/// selection, with a stable identifier suitable for editor.defaultFormatter.
class LanguageFormatter {
  const LanguageFormatter({
    required this.id,
    required this.label,
    required this.selectors,
    required this.format,
    this.supportsDocument = true,
    this.supportsSelection = false,
    this.requiresTrust = false,
  });

  final String id;
  final String label;
  final List<LanguageDocumentSelector> selectors;
  final bool supportsDocument;
  final bool supportsSelection;
  final bool requiresTrust;
  final Future<List<WorkspaceTextEdit>?> Function(LanguageFormattingRequest)
      format;
}
