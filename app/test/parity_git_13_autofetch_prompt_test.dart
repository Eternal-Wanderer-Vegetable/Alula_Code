import 'dart:io';

import 'package:alula_app/git/git_autofetch_prompt.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late NotificationCenter center;
  late GitAutoFetchPrompt prompt;
  late String settings;
  late File marker;
  late int enabled;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('alula-autofetch-');
    settings = p.join(temp.path, '个人配置 😀', 'settings.json');
    marker = File(p.join(p.dirname(settings), 'git-autofetch-informed'));
    center = NotificationCenter();
    prompt = GitAutoFetchPrompt(center);
    enabled = 0;
  });

  tearDown(() async {
    prompt.dispose();
    center.dispose();
    await temp.delete(recursive: true);
  });

  Future<void> enable() async {
    enabled++;
  }

  Future<void> offer(String root, {bool on = false}) =>
      prompt.offer(root, settings, enabled: on, enable: enable);

  Future<void> choose(String key) {
    final item = center.items.single;
    return center.runPrimaryAction(
        item, item.actions.singleWhere((a) => a.key == 'git-autofetch-$key'));
  }

  test('one prompt across roots, defer until reopened, then enable once',
      () async {
    await offer('enabled', on: true);
    await offer('enabled');
    expect(center.isEmpty, isTrue);
    await Future.wait([offer('a'), offer('b')]);
    final item = center.items.single;
    expect(item.sourceId, 'git.autoFetch');
    expect(item.message, contains('git fetch'));
    expect(item.actions.map((a) => a.label), ['是', '否', '稍后询问']);
    await choose('later');
    expect(await marker.exists(), isFalse);
    await offer('a');
    await offer('b');
    expect(center.isEmpty, isTrue);
    prompt.retain(['b']);
    await offer('a');
    final yes = center.items.single.actions.first;
    await choose('yes');
    await yes.run();
    expect(enabled, 1);
    expect(await marker.length(), 0);
    expect(center.isEmpty, isTrue);
    prompt.dispose();
    prompt = GitAutoFetchPrompt(center);
    await offer('other');
    expect(center.isEmpty, isTrue);
  });

  test('no records a profile decision and never overwrites an existing file',
      () async {
    await offer('a');
    await choose('no');
    expect(await marker.length(), 0);
    expect(enabled, 0);
    prompt.dispose();
    await marker.delete();
    prompt = GitAutoFetchPrompt(center);
    await offer('a');
    // Another window creates the marker while this prompt is visible.
    await marker.writeAsString('existing');
    await choose('no');
    expect(await marker.readAsString(), 'existing');
    await offer('b');
    expect(center.isEmpty, isTrue);
  });

  test('dismissing the notification records no, hiding its toast does not',
      () async {
    await offer('a');
    final item = center.items.single;
    center.dismissToast(item.id);
    expect(center.items.single, same(item));
    expect(await marker.exists(), isFalse);
    center.dismiss(item.id);
    await offer('b');
    expect(center.isEmpty, isTrue);
    for (var i = 0; i < 100 && !await marker.exists(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(await marker.length(), 0);
    expect(enabled, 0);
  });

  test('closed and disposed owners cannot apply a late decision', () async {
    final pending = offer('a');
    prompt.retain(const []);
    await pending;
    expect(center.isEmpty, isTrue);
    await offer('a');
    final stale = center.items.single.actions.first;
    prompt.retain(const []);
    final later = offer('b');
    prompt.retain(const []);
    await stale.run();
    await later;
    expect(center.isEmpty, isTrue);
    await offer('b');
    final disposed = center.items.single.actions.first;
    prompt.dispose();
    await disposed.run();
    await offer('c');
    expect(center.isEmpty, isTrue);
    expect(enabled, 0);
    expect(await marker.exists(), isFalse);
  });

  test('parallel owners do not duplicate an offer in a shared center',
      () async {
    final other = GitAutoFetchPrompt(center);
    try {
      await Future.wait([
        offer('one'),
        other.offer('two', settings, enabled: false, enable: enable),
      ]);
      expect(center.items, hasLength(1));
      await choose('later');
      expect(center.isEmpty, isTrue);
      expect(await marker.exists(), isFalse);
    } finally {
      other.dispose();
    }
  });

  test('an unavailable profile does not lose the in-memory decision', () async {
    await offer('a');
    await File(p.dirname(settings)).writeAsString('occupied');
    await choose('yes');
    expect(enabled, 1);
    expect(await File(p.dirname(settings)).readAsString(), 'occupied');
    await offer('b');
    expect(center.isEmpty, isTrue);
  });
}
