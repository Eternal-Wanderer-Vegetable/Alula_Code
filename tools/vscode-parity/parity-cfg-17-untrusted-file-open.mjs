import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const root = process.argv[2];
assert.ok(root, 'Pass the built Code OSS reference checkout');
const reference = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', root, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), reference);

const {
  WORKSPACE_TRUST_UNTRUSTED_FILES: setting,
  WorkspaceTrustManagementService,
  WorkspaceTrustRequestService,
} = await import(pathToFileURL(path.resolve(
  root, 'out/vs/workbench/services/workspaces/common/workspaceTrust.js',
)).href);
const { WorkspaceTrustUriResponse: response } = await import(pathToFileURL(path.resolve(
  root, 'out/vs/platform/workspace/common/workspaceTrust.js',
)).href);

let passed = 0;
function check(name, actual, expected) {
  assert.deepEqual(actual, expected, name);
  console.log('PASS parity-cfg-17-' + name);
  passed++;
}

let user = 'prompt';
let workspaceTrusted = true;
let accepted = { first: false, second: false };
let workspace = 'first';
const grants = new Set(['inside', 'trustedOutside']);
const service = new WorkspaceTrustRequestService({
  getValue: (key) => {
    assert.equal(key, setting);
    return user;
  },
  updateValue: (key, value) => {
    assert.equal(key, setting);
    user = value;
  },
}, {
  isWorkspaceTrusted: () => workspaceTrusted,
  getUriTrustInfo: async (uri) => ({ uri, trusted: grants.has(uri) }),
  get acceptsOutOfWorkspaceFiles() {
    return accepted[workspace];
  },
  set acceptsOutOfWorkspaceFiles(value) {
    accepted[workspace] = value;
  },
});

let prompts = 0;
let signal;
service.onDidInitiateOpenFilesTrustRequest(() => {
  prompts++;
  signal();
});

async function prompt(resources, action, remember = false) {
  const ready = new Promise((resolve) => { signal = resolve; });
  const opening = service.requestOpenFilesTrust(resources);
  await Promise.race([ready, opening.then(() => assert.fail('Expected a prompt'))]);
  await service.completeOpenFilesTrustRequest(action, remember);
  return opening;
}

check('trusted-resources', await service.requestOpenFilesTrust(['inside', 'trustedOutside']), response.Open);
check('cancel', await prompt(['outside'], response.Cancel, true), response.Cancel);
check('cancel-clears-answers', [user, accepted.first], ['prompt', false]);
check('open-once', await prompt(['outside'], response.Open), response.Open);
check('workspace-acceptance', [user, accepted.first], ['prompt', true]);
check('open-again', await service.requestOpenFilesTrust(['unknown']), response.Open);
workspace = 'second';
check('new-window-once', await prompt(['inside', 'outside'], response.OpenInNewWindow), response.OpenInNewWindow);
check('new-window-leaves-policy', [user, accepted.second], ['prompt', false]);
check('remember-new-window', await prompt(['outside'], response.OpenInNewWindow, true), response.OpenInNewWindow);
check('user-new-window-overrides-acceptance', [user, await service.requestOpenFilesTrust(['outside'])], ['newWindow', response.OpenInNewWindow]);
workspaceTrusted = false;
check('restricted-window-keeps-files', await service.requestOpenFilesTrust(['outside']), response.Open);
workspaceTrusted = true;
user = 'prompt';
check('remember-open', await prompt(['outside'], response.Open, true), response.Open);
check('remembered-open-is-user-policy', [user, await service.requestOpenFilesTrust(['outside'])], ['open', response.Open]);
check('prompt-count', prompts, 5);

const calculate = WorkspaceTrustManagementService.prototype.calculateWorkspaceTrust;
const empty = {
  workspaceTrustEnablementService: { isWorkspaceTrustEnabled: () => true },
  _canonicalUrisResolved: true,
  environmentService: {},
  _storedTrustState: {},
  isEmptyWorkspace: () => true,
  configurationService: { getValue: () => true },
  getUrisTrust: (uris) => uris.every((uri) => grants.has(uri)),
};
check('empty-window-default', calculate.call({ ...empty, _canonicalStartupFiles: [] }), true);
check('trusted-file-window', calculate.call({ ...empty, _canonicalStartupFiles: ['trustedOutside'] }), true);
check('restricted-file-batch-window', calculate.call({ ...empty, _canonicalStartupFiles: ['inside', 'outside'] }), false);
check('restricted-file-window-restored', calculate.call({
  ...empty, _canonicalStartupFiles: [], _storedTrustState: { isEmptyWorkspaceTrusted: false },
}), false);
console.log(passed + ' pinned Code OSS checks passed');
