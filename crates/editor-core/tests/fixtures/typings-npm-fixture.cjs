const fs = require('node:fs');
const path = require('node:path');

const args = process.argv.slice(2);
const packages = args.filter((arg) => arg.startsWith('@types/'));
const scenario = process.env.ALULA_ATA_SCENARIO;
const failure = { offline: 'ENOTCACHED', denied: 'EACCES' }[scenario];
fs.appendFileSync(
  process.env.ALULA_ATA_CALLS,
  JSON.stringify({ args, cwd: process.cwd(), pid: process.pid, failure }) + '\n',
);
if (!args.includes('--ignore-scripts')) {
  throw new Error('The native installer must disable package scripts');
}

if (scenario === 'close') {
  setInterval(() => {}, 1000);
  return;
}
if (failure) {
  process.stderr.write(failure + '\n');
  process.exitCode = 1;
  return;
}

const writeJson = (path, value) => fs.writeFileSync(path, JSON.stringify(value));
const names = ['alula-example', 'alula-extra'];
const versions = { latest: '1.0.0', 'ts6.0': '1.0.0' };
const registry = 'node_modules/types-registry';
fs.mkdirSync(registry, { recursive: true });
writeJson(registry + '/index.json', {
  entries: Object.fromEntries(names.map((name) => [name, versions])),
});
if (packages.length === 0) return;

// Wait for the test to subscribe before sending a successful install event.
const barrier = path.join(process.env.ALULA_ATA_FIXTURE, 'allow-install');
const until = Date.now() + 5000;
const signal = new Int32Array(new SharedArrayBuffer(4));
while (!fs.existsSync(barrier) && Date.now() < until) {
  Atomics.wait(signal, 0, 0, 15);
}
if (!fs.existsSync(barrier)) throw new Error('Native subscription did not start');

const devDependencies = {};
const lockPackages = {};
for (const requested of packages) {
  const dependency = requested.replace(/@ts\d+(\.\d+)?$/, '');
  const name = dependency.slice('@types/'.length);
  if (!names.includes(name)) throw new Error('Unexpected type package ' + name);
  const path = 'node_modules/' + dependency;
  fs.mkdirSync(path, { recursive: true });
  writeJson(path + '/package.json', { name: dependency, version: '1.0.0', types: 'index.d.ts' });
  fs.writeFileSync(path + '/index.d.ts',
    `declare module "${name}" { export const answer: "acquired-${name}"; }\n` +
    (name === "alula-extra" ? 'declare const TYPE_ACQ_EXTRA: "acquired-alula-extra";\n' : ""));
  devDependencies[dependency] = '1.0.0';
  lockPackages[path] = { version: '1.0.0' };
}
writeJson('package.json', { devDependencies });
writeJson('package-lock.json', { packages: lockPackages });
