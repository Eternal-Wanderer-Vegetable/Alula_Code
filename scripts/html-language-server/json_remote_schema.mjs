import { setGlobalProxyFromEnv } from 'node:http';
import { parse } from 'jsonc-parser';
import { createSchemaCache, maximumSchemaBytes } from './json_schema_cache.mjs';

const maximumSchemaUris = 128;
const maximumConcurrentDownloads = 16;
const maximumRedirects = 5;
const redirectStatuses = new Set([301, 302, 303, 307, 308]);
const schemaStoreHosts = new Set(['json.schemastore.org', 'www.schemastore.org']);
const schemaStoreFreshness = 48 * 60 * 60 * 1000;

function httpUrl(value, base) {
  if (typeof value !== 'string' || value.length > 4096) return undefined;
  try {
    const url = new URL(value, base);
    if ((url.protocol === 'http:' || url.protocol === 'https:') &&
      !url.username && !url.password && url.href.length <= 4096) return url;
  } catch {
    return undefined;
  }
}

function schemaUrl(value, base) {
  const url = httpUrl(value, base);
  if (url) url.hash = '';
  return url;
}

function schemaError(code, message) {
  return Object.assign(new Error(message), { code });
}

function isTrusted(url, domains) {
  if (/^(.+\.)?localhost$/i.test(url.hostname) ||
    url.hostname === '127.0.0.1' || url.hostname === '[::1]') return true;
  for (const [pattern, trusted] of domains) {
    if (pattern === '*') return trusted;
    const match = httpUrl(pattern);
    if (!match || url.protocol !== match.protocol) continue;
    const authority = match.host.toLowerCase();
    const target = url.host.toLowerCase();
    const domain = authority.startsWith('*.') ? authority.slice(2) : undefined;
    if (target !== authority && (!domain || target !== domain && !target.endsWith('.' + domain))) {
      continue;
    }
    const prefix = match.pathname.endsWith('/') ? match.pathname : match.pathname + '/';
    if (url.pathname === match.pathname || url.pathname.startsWith(prefix)) return trusted;
  }
  return false;
}

async function readSchema(response) {
  const chunks = [];
  let length = 0;
  for await (const chunk of response.body ?? []) {
    length += chunk.length;
    if (length > maximumSchemaBytes) throw schemaError(5, 'Remote JSON schema exceeds 1 MiB');
    chunks.push(chunk);
  }
  const text = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true })
    .decode(Buffer.concat(chunks, length));
  const errors = [];
  const schema = parse(text.replace(/^\uFEFF/, ''), errors);
  if (errors.length) throw schemaError(5, 'Invalid remote JSON schema at offset ' + errors[0].offset);
  if (typeof schema !== 'boolean' && (!schema || typeof schema !== 'object' || Array.isArray(schema))) {
    throw schemaError(5, 'Remote JSON schema must be a JSON object or boolean');
  }
  return text;
}

export function createRemoteSchemas(settings, schemas, invalidate, {
  request = fetch, timeoutMs = 5000, configureProxy = setGlobalProxyFromEnv,
} = {}) {
  const enabled = settings?.enabled === true;
  const trustedWorkspace = settings?.trusted === true;
  const rules = settings?.domains;
  const domains = rules && typeof rules === 'object' && !Array.isArray(rules)
    ? Object.entries(rules).filter(([pattern, value]) =>
      pattern.length <= 4096 && typeof value === 'boolean').slice(0, 128)
    : [];
  const explicit = new Set(schemas.filter(({ schema }) => schema === undefined)
    .map(({ uri }) => schemaUrl(uri)?.href).filter(Boolean));
  const cache = createSchemaCache(
    enabled && trustedWorkspace && typeof settings.cacheDirectory === 'string'
      ? settings.cacheDirectory : undefined,
    invalidate,
  );
  const controller = new AbortController();
  const resolved = new Map();
  const inFlight = new Map();
  const queued = [];
  let active = 0;
  let rotationRequired = false;
  let restoreProxy;

  function authorize(url) {
    if (!enabled) throw schemaError(4, 'JSON schema downloading is disabled');
    if (!trustedWorkspace) throw schemaError(1, 'Workspace trust is required to download JSON schemas');
    if (!url) throw schemaError(5, 'Invalid HTTP or HTTPS schema URL');
    if (!explicit.has(url.href) && !isTrusted(url, domains)) {
      throw schemaError(2, 'Remote JSON schema is not from a trusted domain: ' + url.host);
    }
  }

  async function download(original) {
    const timeout = AbortSignal.timeout(timeoutMs);
    const signal = AbortSignal.any([controller.signal, timeout]);
    try {
      signal.throwIfAborted();
      if (!restoreProxy) {
        const env = settings.proxySupport === 'off' ? {} : { ...process.env };
        if (settings.proxySupport !== 'off' && typeof settings.proxy === 'string' && settings.proxy) {
          env.HTTP_PROXY = env.http_proxy = settings.proxy;
          env.HTTPS_PROXY = env.https_proxy = settings.proxy;
        }
        // The desktop extension host never forwards local schema paths to a proxy.
        // Preserve existing exclusions, including the all-hosts wildcard.
        if (settings.proxySupport !== 'off') {
          const bypass = env.no_proxy || env.NO_PROXY || '';
          env.NO_PROXY = env.no_proxy = bypass.trim() === '*' ? '*' :
            [bypass, 'localhost', '127.0.0.1', '[::1]'].filter(Boolean).join(',');
        }
        restoreProxy = configureProxy(env);
      }
      const epoch = await cache.generation();
      const cached = await cache.read(original.href, epoch);
      const cachedUrl = schemaUrl(cached?.finalUri);
      let url = original;
      if (cachedUrl && schemaStoreHosts.has(original.hostname) &&
        Date.now() >= cached.updatedAt && Date.now() - cached.updatedAt < schemaStoreFreshness) {
        authorize(cachedUrl);
        return cached;
      }
      for (let redirects = 0; ; redirects++) {
        authorize(url);
        signal.throwIfAborted();
        const previous = cachedUrl?.href === url.href ? cached : undefined;
        const headers = previous ? { 'If-None-Match': previous.etag } : {};
        const response = await request(url, { headers, redirect: 'manual', signal });
        if (redirectStatuses.has(response.status)) {
          await response.body?.cancel();
          if (redirects >= maximumRedirects) throw schemaError(5, 'Too many JSON schema redirects');
          url = schemaUrl(response.headers.get('location'), url);
          continue;
        }
        let entry;
        if (response.status === 304 && previous) {
          entry = previous;
        } else {
          if (!response.ok) {
            await response.body?.cancel();
            throw schemaError(5, 'Remote JSON schema returned HTTP ' + response.status);
          }
          const etag = response.headers.get('etag');
          entry = { body: await readSchema(response), etag: etag?.length <= 1024 ? etag : null, finalUri: url.href };
        }
        signal.throwIfAborted();
        await cache.write(original.href, epoch, entry);
        return entry;
      }
    } catch (error) {
      if (timeout.aborted) throw schemaError(5, 'Remote JSON schema request timed out');
      if (controller.signal.aborted) throw schemaError(5, 'Remote JSON schema request was cancelled');
      if (typeof error.code === 'number') throw error;
      throw schemaError(5, 'Failed to download or parse remote JSON schema: ' + error.message);
    }
  }

  function queueDownload(url) {
    return new Promise((resolve, reject) => {
      const start = () => {
        active++;
        void download(url).then(resolve, reject).finally(() => {
          active--;
          queued.shift()?.();
        });
      };
      if (active < maximumConcurrentDownloads) start();
      else queued.push(start);
    });
  }

  return {
    async getContent(uri) {
      const url = schemaUrl(uri);
      authorize(url);
      controller.signal.throwIfAborted();
      let pending = inFlight.get(url.href);
      if (!pending) {
        if (!resolved.has(url.href) && resolved.size + inFlight.size >= maximumSchemaUris) {
          rotationRequired = true;
          throw schemaError(5, 'Too many remote JSON schemas in this workspace');
        }
        pending = queueDownload(url).then(entry => {
          controller.signal.throwIfAborted();
          resolved.set(url.href, entry.finalUri);
          return entry.body;
        }).finally(() => inFlight.delete(url.href));
        inFlight.set(url.href, pending);
      }
      return pending;
    },
    resolveRelativePath(reference, source) {
      const url = schemaUrl(source);
      return url ? httpUrl(reference, resolved.get(url.href) ?? url)?.href : undefined;
    },
    get refreshNeeded() {
      return rotationRequired || resolved.size >= maximumSchemaUris;
    },
    resetResolved() {
      resolved.clear();
      rotationRequired = false;
    },
    close() {
      if (controller.signal.aborted) return;
      controller.abort();
      cache.close();
      resolved.clear();
      inFlight.clear();
      restoreProxy?.();
    },
  };
}
