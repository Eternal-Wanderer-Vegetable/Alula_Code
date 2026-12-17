// Yield before computing a synchronous answer so a queued close, edit or
// cancellation cannot make us look up a position in a different snapshot.
import { setImmediate as yieldToRequests } from 'node:timers/promises';
import { LSPErrorCodes, ResponseError } from 'vscode-languageserver/node';

export function onDocument(documents, fallback, provide) {
  return async (params, token) => {
    const doc = documents.get(params.textDocument.uri);
    if (!doc) return fallback;
    const version = doc.version;
    await yieldToRequests();
    if (token.isCancellationRequested) return new ResponseError(LSPErrorCodes.RequestCancelled, 'Request cancelled');
    if (documents.get(doc.uri) !== doc || doc.version !== version) return fallback;
    const result = await provide(doc, params);
    if (token.isCancellationRequested) return new ResponseError(LSPErrorCodes.RequestCancelled, 'Request cancelled');
    return documents.get(doc.uri) === doc && doc.version === version ? result : fallback;
  };
}
