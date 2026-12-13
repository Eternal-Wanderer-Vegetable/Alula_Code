import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workbench/editor_suggest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const apple = SuggestCandidate(
    label: 'apple',
    insertText: 'apple()',
    source: 'LSP',
    sortText: '02',
    kind: 3,
    preselect: true,
  );
  const snippet = SuggestCandidate(
    label: 'apple',
    insertText: 'apple body',
    source: '用户片段',
    sortText: '03',
    kind: 15,
    isSnippet: true,
  );
  const apricot = SuggestCandidate(
    label: 'apricot',
    insertText: 'apricot',
    source: 'LSP',
    sortText: '01',
    kind: 3,
  );
  const displayed = SuggestCandidate(
    label: 'displayed name',
    insertText: 'value',
    source: 'LSP',
    filterText: 'remoteList',
    kind: 5,
  );
  const remote = SuggestCandidate(
    label: 'remote',
    insertText: 'remote',
    source: 'LSP',
    kind: 2,
  );
  const candidates = [apple, snippet, apricot, displayed, remote];

  test('sort keys, score, duplicate labels and preselection stay independent',
      () {
    final defaults = SuggestOptions.fromConfiguration((_) => null);
    final ranked =
        rankSuggestions(candidates, 'ap', defaults, selectInitial: true);
    expect(ranked.items, [apricot, apple, snippet]);
    expect(ranked.selected, 1);
    expect(ranked.items[1].insertText, 'apple()');
    expect(ranked.items[2].source, '用户片段');
    expect(
        rankSuggestions(candidates, 'app', defaults, selectInitial: true).items,
        [apple, snippet]);
    expect(
        rankSuggestions(candidates, 'rL', defaults, selectInitial: true).items,
        [displayed]);
    expect(
        rankSuggestions(candidates, 'ap', defaults, selectInitial: false)
            .selected,
        -1);
  });

  test('preselection cannot outrank a more relevant match', () {
    final options = SuggestOptions.fromConfiguration((_) => null);
    const lower = SuggestCandidate(
      label: 'alphaProduct',
      insertText: 'alphaProduct',
      source: 'LSP',
      preselect: true,
      kind: 3,
    );
    final rows =
        rankSuggestions([lower, apricot], 'ap', options, selectInitial: true);
    expect(rows.items, [apricot, lower]);
    expect(rows.selected, 0);
  });

  test('settings suppress quick sources and empty lists have no selection', () {
    final settings = <String, Object?>{
      'editor.quickSuggestions': {'other': 'off', 'strings': 'on'},
      'editor.suggestOnTriggerCharacters': false,
      'editor.suggest.showMethods': false,
      'editor.snippetSuggestions': 'none',
      'editor.suggest.selectionMode': 'whenTriggerCharacter',
    };
    final options = SuggestOptions.fromConfiguration((key) => settings[key]);
    expect(options.quickFor(SuggestTextContext.other), false);
    expect(options.quickFor(SuggestTextContext.strings), true);
    expect(options.triggerCharacters, false);
    expect(
        options.selectsOn(CompletionTriggerKind.invoked, manual: true), true);
    expect(
        options.selectsOn(CompletionTriggerKind.invoked, manual: false), false);
    expect(options.selectsOn(CompletionTriggerKind.character, manual: false),
        true);
    expect(rankSuggestions(candidates, '', options, selectInitial: true).items,
        [apricot, apple, displayed]);
    final empty =
        rankSuggestions(candidates, 'zzzz', options, selectInitial: true);
    expect(empty.items, isEmpty);
    expect(empty.selected, -1);
  });

  test('prefix extraction keeps UTF-16 offsets across emoji and newlines', () {
    const text = '\ufeff😀\r\n方法_app';
    expect(suggestionPrefix(text, text.length),
        (start: '\ufeff😀\r\n'.length, prefix: '方法_app'));
    expect(suggestionPrefix('first.', 6), (start: 6, prefix: ''));
  });
}
