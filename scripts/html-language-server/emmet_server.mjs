import { fileURLToPath } from 'node:url';
import { createConnection } from 'vscode-languageserver/node';
import { executeEmmet } from './emmet_engine.mjs';

if (process.argv[2] === '--verify') {
  const result = await executeEmmet({
    mode: 'expand', source: 'ul>li*2', language: 'html', selections: [{ start: 7, end: 7 }],
  });
  if (!result[0]?.template.includes('<li>')) throw new Error('Emmet abbreviation bundle is incomplete');
  process.exit(0);
}

if (process.platform === 'win32') process.chdir(fileURLToPath(new URL('.', import.meta.url)));

const connection = createConnection(process.stdin, process.stdout);
connection.onInitialize(() => ({ capabilities: { positionEncoding: 'utf-16' } }));
let pending = Promise.resolve();
connection.onRequest('alula/emmetAbbreviation', (request, token) => {
  // The pinned helper stores custom snippets globally within this process.
  const result = pending.then(async () => {
    if (token.isCancellationRequested) return [];
    if (request.mode !== 'updateImageSize') return executeEmmet(request);
    const controller = new AbortController();
    const subscription = token.onCancellationRequested(() => controller.abort());
    try {
      return await executeEmmet(request, controller.signal);
    } finally {
      subscription.dispose();
    }
  });
  pending = result.catch(() => {});
  return result;
});
connection.listen();
