import 'dart:convert';

import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/system_wide_keybindings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('alula/system_wide_keybindings');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const shared = 0x777;
  const auxiliaryOnly = 0x778;
  const laterOnly = 0x779;

  KeybindingSet load(List<Map<String, Object>> rules) => KeybindingSet.load(
        userJson: jsonEncode(rules),
        platform: TargetPlatform.windows,
      );

  Map<String, Object> binding(String command, {String args = 'main'}) => {
        'key': 'ctrl+alt+shift+f8',
        'command': command,
        'args': args,
        'systemWide': true,
      };

  Future<void> settle() => Future<void>.delayed(Duration.zero);
  Future<void> trigger(int accelerator) => messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('trigger', accelerator)),
        (_) {},
      );

  test('parity-cfg-12: a native press chooses one live owning window',
      () async {
    final nativeWrites = <Set<int>>[];
    final invocations = <(String, Object?)>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'sync');
      final keys = (call.arguments as List).cast<int>();
      expect(keys.toSet(), hasLength(keys.length));
      nativeWrites.add(keys.toSet());
      return <int>[];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final service = DesktopSystemWideKeybindings(
      acceleratorFor: windowsSystemWideAccelerator,
      onInvoke: (rule) => invocations.add(('main', rule.arguments)),
      onWarning: (message) => fail(message),
      onAuxiliaryInvoke: (id, code) => invocations.add((id, code)),
    );
    addTearDown(service.dispose);
    service.update(load([binding('main.command')]));
    await settle();
    service.addAuxiliaryWindow('z-first');
    service.addAuxiliaryWindow('a-second');
    service.updateAuxiliaryWindow('a-second', {
      shared: 'second shared',
      laterOnly: 'second only',
    });
    service.updateAuxiliaryWindow('z-first', {
      shared: 'first shared',
      auxiliaryOnly: 'first only',
    });
    await settle();
    expect(nativeWrites.last, {shared, auxiliaryOnly, laterOnly});
    final writesAfterRegistration = nativeWrites.length;
    service.setWindowFocused('z-first', true);
    await trigger(shared);
    service.setWindowFocused('a-second', true);
    service.setWindowFocused('z-first', false); // A late blur of the old owner.
    await trigger(shared);
    await trigger(auxiliaryOnly); // The focused window does not own this key.
    service.setWindowFocused('a-second', false);
    service.update(load([binding('main.command', args: 'fresh')]));
    await trigger(shared);
    expect(invocations, [
      ('z-first', shared),
      ('a-second', shared),
      ('z-first', auxiliaryOnly),
      ('main', 'fresh'),
    ]);
    expect(nativeWrites, hasLength(writesAfterRegistration));

    service.update(load([]));
    await settle();
    expect(nativeWrites, hasLength(writesAfterRegistration));
    await trigger(shared);
    expect(invocations.last, ('z-first', shared));
    service.updateAuxiliaryWindow('z-first', {});
    await settle();
    expect(nativeWrites.last, {shared, laterOnly});
    await trigger(shared);
    expect(invocations.last, ('a-second', shared));
    service.removeAuxiliaryWindow('a-second');
    await settle();
    service.updateAuxiliaryWindow('a-second', {shared: 'late update'});
    expect(nativeWrites.last, isEmpty);
    final delivered = invocations.length;
    await trigger(shared);
    expect(invocations, hasLength(delivered));
  });

  test('parity-cfg-12: conflicts are reported to owners and retry on publish',
      () async {
    var conflict = true;
    var writes = 0;
    final warnings = <(String, String)>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      writes++;
      final keys = call.arguments as List;
      return [if (conflict && keys.contains(auxiliaryOnly)) auxiliaryOnly];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final service = DesktopSystemWideKeybindings(
      acceleratorFor: windowsSystemWideAccelerator,
      onInvoke: (_) {},
      onWarning: (message) => warnings.add(('main', message)),
      onAuxiliaryWarning: (id, message) => warnings.add((id, message)),
    );
    addTearDown(service.dispose);
    service.update(load([binding('main.command')]));
    service.addAuxiliaryWindow('aux');
    service.updateAuxiliaryWindow('aux', {auxiliaryOnly: 'Aux F9'});
    await settle();
    expect(warnings.single.$1, 'aux');
    expect(warnings.single.$2, contains('Aux F9'));
    service.updateAuxiliaryWindow('aux', {auxiliaryOnly: 'Aux F9'});
    await settle();
    expect(warnings, hasLength(1));
    conflict = false;
    service.updateAuxiliaryWindow('aux', {auxiliaryOnly: 'Aux F9'});
    await settle();
    final afterRetry = writes;
    service.updateAuxiliaryWindow('aux', {auxiliaryOnly: 'Aux F9'});
    await settle();
    expect(writes, afterRetry);
  });

  test('parity-cfg-12: window capability filtering follows first-rule priority',
      () {
    final keys = load([binding('main.command'), binding('aux.command')]);
    final bindings = selectSystemWideKeybindings(
      keys,
      (chord) => windowsSystemWideAccelerator(chord, keys),
      accepts: (rule) => rule.commandId == 'aux.command',
    );
    expect(bindings, isEmpty);
  });
}
