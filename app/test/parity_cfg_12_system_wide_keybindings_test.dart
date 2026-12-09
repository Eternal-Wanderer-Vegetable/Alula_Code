import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/system_wide_keybindings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_native_extensions/raw_keyboard_layout.dart';

class _GermanLayout extends Fake implements KeyboardLayout {
  @override
  LogicalKeyboardKey? getLogicalKeyForPhysicalKey(PhysicalKeyboardKey key,
          {bool shift = false, bool alt = false, bool meta = false}) =>
      key == PhysicalKeyboardKey.keyY ? LogicalKeyboardKey.keyZ : null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('alula/system_wide_keybindings');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final fixture = jsonDecode(
      File('test/fixtures/parity-cfg-12-system-wide.json')
          .readAsStringSync()) as Map;
  KeybindingSet load(Object? rules) => KeybindingSet.load(
      userJson: jsonEncode(rules), platform: TargetPlatform.windows);

  test('parity-cfg-12: Windows accelerators use first eligible user rule', () {
    final keys = load(fixture['user']);
    final selected = selectSystemWideKeybindings(
        keys, (chord) => windowsSystemWideAccelerator(chord, keys));
    expect(selected.keys, [0x777, 0x779]); // Ctrl+Alt+Shift + F8 or F10.
    expect([
      for (final rule in selected.values)
        {
          'command': rule.binding.commandId,
          'args': rule.binding.arguments,
          'hasWhen': rule.binding.when != null,
        },
    ], fixture['expected']);
    expect(windowsSystemWideAccelerator(parseChord('win+f8')!, keys), 0x877);
    expect(
        windowsSystemWideAccelerator(parseChord('[ShiftLeft]')!, keys), isNull);
    keys.keyboardLayout = _GermanLayout();
    expect(
        windowsSystemWideAccelerator(parseChord('ctrl+[KeyY]')!, keys), 0x25a);
    final local = keys.bindingForChord(
      parseChord('ctrl+alt+shift+f8')!,
      matchesWhen: (_) => true,
    );
    expect(local?.commandId, 'fixture.duplicate');
  });

  test('parity-cfg-12: Linux consumes the shared eligibility fixture', () {
    final keys = KeybindingSet.load(
        userJson: jsonEncode(fixture['user']), platform: TargetPlatform.linux);
    final selected = selectSystemWideKeybindings(
        keys, (chord) => linuxSystemWideAccelerator(chord, keys));
    expect(selected.keys, [0xffc57, 0xffc77]);
    expect([
      for (final rule in selected.values)
        {
          'command': rule.binding.commandId,
          'args': rule.binding.arguments,
          'hasWhen': rule.binding.when != null,
        },
    ], fixture['expected']);
    keys.keyboardLayout = _GermanLayout();
    expect(linuxSystemWideAccelerator(parseChord('ctrl+[KeyY]')!, keys), 0x7a2);
    expect(
        linuxSystemWideAccelerator(parseChord('[ShiftLeft]')!, keys), isNull);
  });

  test('parity-cfg-12: macOS uses Carbon virtual codes and the active layout',
      () {
    final keys = KeybindingSet.load(
        userJson: jsonEncode(fixture['user']), platform: TargetPlatform.macOS);
    final selected = selectSystemWideKeybindings(
        keys, (chord) => macOSSystemWideAccelerator(chord, keys));
    expect(selected.keys, [0x764, 0x76d]);
    expect(selected.values.first.binding.arguments,
        (fixture['expected'] as List).first['args']);
    expect(macOSSystemWideAccelerator(parseChord('cmd+alt+a')!, keys), 0x900);
    expect(macOSSystemWideAccelerator(parseChord('cmd+alt+z')!, keys), 0x906);
    keys.keyboardLayout = _GermanLayout();
    expect(macOSSystemWideAccelerator(parseChord('cmd+alt+z')!, keys), 0x910);
    expect(
        macOSSystemWideAccelerator(parseChord('cmd+alt+[KeyY]')!, keys), 0x910);
    expect(
        macOSSystemWideAccelerator(parseChord('[ShiftLeft]')!, keys), isNull);
  });

  test('parity-cfg-12: fresh dispatch, deduplicated warnings and release',
      () async {
    final writes = <List<Object?>>[];
    final warnings = <String>[];
    final invoked = <KeybindingBinding>[];
    var occupied = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'sync');
      final keys = call.arguments as List<Object?>;
      writes.add(keys);
      return [if (occupied && keys.contains(0x779)) 0x779];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final service = DesktopSystemWideKeybindings(
      acceleratorFor: windowsSystemWideAccelerator,
      onInvoke: invoked.add,
      onWarning: warnings.add,
    );
    Future<void> settle() => Future<void>.delayed(Duration.zero);
    Future<void> trigger(int accelerator) => messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('trigger', accelerator)),
        (_) {});

    service.update(load(fixture['user']));
    await settle();
    await trigger(0x777);
    expect(
        invoked.single.arguments, (fixture['expected'] as List).first['args']);
    expect(warnings, hasLength(2));
    expect(warnings.first, contains('忽略 When'));
    expect(warnings.last, contains('已被系统或其他应用占用'));

    service.update(load(fixture['user']));
    await settle();
    expect(warnings, hasLength(2));
    expect(writes, hasLength(2)); // A failed shortcut is eligible for retry.
    occupied = false;
    service.update(load(fixture['user']));
    await settle();
    service.update(load(fixture['user']));
    await settle();
    expect(writes, hasLength(3));

    final updated = (fixture['user'] as List).map((entry) {
      if (entry['command'] == 'fixture.first') {
        return {...entry as Map, 'args': 'updated'};
      }
      return entry;
    }).toList();
    service.update(load(updated));
    await trigger(0x777);
    expect(invoked.last.arguments, 'updated');
    expect(writes, hasLength(3)); // Updating arguments doesn't retake the key.
    service.update(load([]));
    await settle();
    await trigger(0x777);
    expect(invoked, hasLength(2));
    expect(writes.last, isEmpty);
    service.update(load(updated));
    await settle();
    service.dispose();
    await settle();
    expect(writes.last, isEmpty);
    await trigger(0x777);
    expect(invoked, hasLength(2));
  });

  test('parity-cfg-12: a stale registration failure cannot restore a rule',
      () async {
    final oldResult = Completer<List<int>>();
    final warnings = <String>[];
    final invoked = <KeybindingBinding>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      return (call.arguments as List).isEmpty ? <int>[] : oldResult.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final service = DesktopSystemWideKeybindings(
      acceleratorFor: windowsSystemWideAccelerator,
      onInvoke: invoked.add,
      onWarning: warnings.add,
    );
    addTearDown(service.dispose);
    service.update(load([
      {'key': 'ctrl+f8', 'command': 'fixture.one', 'systemWide': true},
    ]));
    service.update(load([]));
    oldResult.complete([0x277]);
    await Future<void>.delayed(Duration.zero);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('trigger', 0x277)),
      (_) {},
    );
    expect(invoked, isEmpty);
    expect(warnings, isEmpty);
  });
}
