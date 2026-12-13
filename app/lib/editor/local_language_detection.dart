import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../bridge/alula_core.dart';
import 'bundled_language_associations.dart';

const languageDetectionSampleUtf16 = 10000;
const _minimumSampleUtf16 = 20;
const _pinnedModel = 'assets/language_detection/group1-shard1of1.bin';

typedef LanguageDetectionTarget = ({
  Object document,
  int version,
  String? path,
});
typedef LanguageDetector = Future<String?> Function(
  String sample,
  bool Function() isCurrent,
);

Future<String?> detectEditorLanguage(
  String sample,
  bool Function() isCurrent, {
  AssetBundle? assets,
}) async {
  if (sample.length < _minimumSampleUtf16 ||
      sample.trim().isEmpty ||
      !isCurrent()) {
    return null;
  }
  final ByteData shard;
  try {
    shard = await (assets ?? rootBundle).load(_pinnedModel);
  } on FlutterError {
    return null;
  }
  if (!isCurrent()) return null;
  final candidates = await detectLocalLanguageCandidates(
    sample,
    shard.buffer.asUint8List(shard.offsetInBytes, shard.lengthInBytes),
  );
  if (!isCurrent()) return null;
  final associations = BundledLanguageAssociations.instance;
  for (final candidate in candidates) {
    final language = associations.ids.contains(candidate)
        ? candidate
        : associations.byPath('file.$candidate');
    if (language != null) return language;
  }
  return null;
}

/// Debounce the active editor and bound native work to one inference per window.
/// Invalidating a request cancels its timer and prevents stale results from
/// reaching the workbench, even if native evaluation is already under way.
class LocalLanguageDetection {
  LocalLanguageDetection({LanguageDetector detector = detectEditorLanguage})
      : _detector = detector;

  static const delay = Duration(milliseconds: 600);
  final LanguageDetector _detector;
  (LanguageDetectionTarget, Duration)? _request;
  Timer? _timer;
  Future<void> Function()? _ready;
  int _generation = 0;
  bool _running = false;

  void update(
    LanguageDetectionTarget? target, {
    required String? Function() readSample,
    required void Function(String) apply,
    Duration debounce = delay,
    void Function()? onNoResult,
  }) {
    final request = target == null ? null : (target, debounce);
    if (_request == request) return;
    _request = request;
    final generation = ++_generation;
    _timer?.cancel();
    _timer = null;
    _ready = null;
    if (target == null) return;
    void enqueue() {
      _timer = null;
      _ready = () async {
        bool isCurrent() => _generation == generation;
        if (!isCurrent()) return;
        final sample = readSample();
        final language =
            sample == null ? null : await _detector(sample, isCurrent);
        if (!isCurrent()) return;
        if (language == null) {
          onNoResult?.call();
        } else {
          apply(language);
        }
      };
      _startReadyRequest();
    }

    if (debounce == Duration.zero) {
      enqueue();
    } else {
      _timer = Timer(debounce, enqueue);
    }
  }

  void _startReadyRequest() {
    final run = _ready;
    if (_running || run == null) return;
    _ready = null;
    _running = true;
    unawaited(
      run().whenComplete(() {
        _running = false;
        _startReadyRequest();
      }),
    );
  }

  void cancel() {
    _generation++;
    _request = null;
    _ready = null;
    _timer?.cancel();
    _timer = null;
  }
}
