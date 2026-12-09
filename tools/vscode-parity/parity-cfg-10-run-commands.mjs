import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const reference = process.argv[2];
if (!reference) throw new Error('Pass the built Code-OSS checkout directory.');
const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), revision);
const imported = module => import(pathToFileURL(join(resolve(reference), 'out/vs', module)));
const [
  { CommandsRegistry, ICommandService }, { INotificationService }, { ILogService },
  { KeybindingResolver }, { ResolvedKeybindingItem }, { AbstractKeybindingService },
] = await Promise.all([
  imported('platform/commands/common/commands.js'),
  imported('platform/notification/common/notification.js'),
  imported('platform/log/common/log.js'),
  imported('platform/keybinding/common/keybindingResolver.js'),
  imported('platform/keybinding/common/resolvedKeybindingItem.js'),
  imported('platform/keybinding/common/abstractKeybindingService.js'),
]);
await imported('workbench/contrib/commands/common/commands.contribution.js');
const fixture = JSON.parse(readFileSync(new URL(
  '../../app/test/fixtures/parity-cfg-10-run-commands.json', import.meta.url,
), 'utf8'));
const runCommands = CommandsRegistry.getCommand('runCommands');
assert.ok(runCommands);
const keypress = {
  getLabel: () => 'F9',
  getUserSettingsLabel: () => 'f9',
  getDispatchChords: () => ['f9'],
  hasMultipleChords: () => false,
};

for (const row of fixture) {
  const calls = [];
  const notifications = [];
  let settled = false;
  const notificationService = {
    error: () => notifications.push('error'),
    warn: () => notifications.push('warning'),
  };
  const logService = { debug() {}, trace() {} };
  const commandService = {
    async executeCommand(id, ...args) {
      if (id === 'fixture.unknown') throw Error('missing command');
      if (id === 'runCommands') return runCommands.handler(accessor, ...args);
      assert.ok(settled || calls.length === 0, 'the previous command was awaited');
      calls.push([id, args]);
      if (id === 'fixture.fail') throw Error('fixture failure');
      settled = false;
      await Promise.resolve();
      settled = true;
    },
  };
  const accessor = {
    get(id) {
      if (id === ICommandService) return commandService;
      if (id === INotificationService) return notificationService;
      if (id === ILogService) return logService;
      throw Error('unexpected service ' + id);
    },
  };
  const binding = new ResolvedKeybindingItem(
    keypress, row.command, row.args, undefined, false, null, false,
  );
  const resolver = new KeybindingResolver([], [binding], () => {});
  let dispatched;
  const dispatcher = new class extends AbstractKeybindingService {
    _getResolver() { return resolver; }
    _documentHasFocus() { return true; }
  }(
    { getContext: () => ({ getValue: () => undefined }) },
    { executeCommand: (...args) => dispatched = commandService.executeCommand(...args) },
    { publicLog2() {} },
    notificationService,
    logService,
  );
  try {
    assert.equal(dispatcher._doDispatch(keypress, undefined, false), true);
    await dispatched;
    assert.deepEqual(calls, row.calls, row.label);
    assert.deepEqual(notifications, row.notification ? [row.notification] : [], row.label);
  } finally {
    dispatcher.dispose();
  }
}
process.stdout.write('parity-cfg-10: ' + fixture.length + '/' + fixture.length +
  ' parameter and sequence cases matched Code-OSS ' + revision + '\n');
