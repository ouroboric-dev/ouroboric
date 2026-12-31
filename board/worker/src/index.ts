// Board Worker: verifies Cloudflare Access assertions on write routes and
// proxies /api/* to the board Container. Read routes are public and cached
// for a short TTL; write routes require a valid assertion and pass the
// verified identity's public name (from BOARD_ACTORS) to the Container as
// the bd actor (X-Beads-Actor). The email itself is never forwarded.
// No dependencies: signature verification uses the WebCrypto API.

export interface AccessClaims {
  email?: string;
  sub?: string;
  aud?: string | string[];
  exp?: number;
  iat?: number;
  iss?: string;
  [key: string]: unknown;
}

// Minimal shape of the Durable Object binding the bridge Container
// class is bound under (see container.ts). Kept structural so the
// handler stays free of Cloudflare runtime types in tests.
export interface ContainerStub {
  fetch(request: Request): Promise<Response>;
}

export interface ContainerBinding {
  idFromName(name: string): unknown;
  get(id: unknown): ContainerStub;
}

export interface WorkerEnv {
  TEAM_DOMAIN?: string;
  AUDIENCE?: string;
  BOARD_BRIDGE?: ContainerBinding;
  // Secrets forwarded to the Container at start (see container.ts).
  BOARD_REMOTE?: string;
  DOLT_CRED_JWK?: string;
  BOARD_CACHE_TTL?: string;
  // JSON object mapping a verified identity's email to the public name
  // recorded as the bd actor, e.g. {"founder@example.test": "founder"}.
  // Identities without an entry are refused on write routes.
  BOARD_ACTORS?: string;
}

function base64UrlDecodeToBytes(value: string): Uint8Array {
  const binary = atob(value.replace(/-/g, '+').replace(/_/g, '/'));
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function base64UrlDecodeToText(value: string): string {
  return new TextDecoder().decode(base64UrlDecodeToBytes(value));
}

function jwksUrl(teamDomain: string): string {
  const domain = teamDomain.endsWith('cloudflareaccess.com')
    ? teamDomain
    : `${teamDomain}.cloudflareaccess.com`;
  return `https://${domain}/cdn-cgi/access/certs`;
}

export async function verifyAccessAssertion(
  header: string,
  teamDomain: string,
  audience: string,
  fetchFn: typeof fetch = globalThis.fetch,
): Promise<AccessClaims> {
  if (!header) {
    throw new Error('missing Access assertion');
  }
  if (!teamDomain) {
    throw new Error('TEAM_DOMAIN is not configured');
  }
  if (!audience) {
    throw new Error('AUDIENCE is not configured');
  }
  const parts = header.split('.');
  if (parts.length !== 3) {
    throw new Error('malformed Access assertion');
  }
  const [encodedHeader, encodedPayload, encodedSignature] = parts;
  const headerJson: Record<string, unknown> = JSON.parse(base64UrlDecodeToText(encodedHeader));
  if (headerJson.alg !== 'RS256') {
    throw new Error('Access assertion is not RS256');
  }
  if (typeof headerJson.kid !== 'string' || !headerJson.kid) {
    throw new Error('Access assertion has no kid');
  }

  const jwksResponse = await fetchFn(jwksUrl(teamDomain), {
    headers: { accept: 'application/json' },
  });
  if (!jwksResponse.ok) {
    throw new Error('could not fetch the team JWKS');
  }
  const jwks = (await jwksResponse.json()) as { keys?: Array<Record<string, unknown>> };
  const key = jwks.keys?.find((candidate) => candidate.kid === headerJson.kid);
  if (!key) {
    throw new Error('no JWKS key matches the assertion kid');
  }

  const cryptoKey = await globalThis.crypto.subtle.importKey(
    'jwk',
    key as JsonWebKey,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['verify'],
  );
  const valid = await globalThis.crypto.subtle.verify(
    { name: 'RSASSA-PKCS1-v1_5' },
    cryptoKey,
    base64UrlDecodeToBytes(encodedSignature),
    new TextEncoder().encode(`${encodedHeader}.${encodedPayload}`),
  );
  if (!valid) {
    throw new Error('Access assertion signature is invalid');
  }

  const claims = JSON.parse(base64UrlDecodeToText(encodedPayload)) as AccessClaims;
  if (typeof claims.exp !== 'number' || claims.exp <= Math.floor(Date.now() / 1000)) {
    throw new Error('Access assertion is expired');
  }
  const audiences = Array.isArray(claims.aud) ? claims.aud : [claims.aud];
  if (!audiences.includes(audience)) {
    throw new Error('Access assertion audience does not match');
  }
  return claims;
}

// Map a verified identity to its public actor name. Returns undefined when
// the setting is missing or malformed, or when the identity has no entry;
// the caller refuses the write without calling the Container.
function publicActor(claims: AccessClaims, env: WorkerEnv): string | undefined {
  if (typeof claims.email !== 'string' || !claims.email) {
    return undefined;
  }
  if (!env.BOARD_ACTORS) {
    return undefined;
  }
  let mapping: unknown;
  try {
    mapping = JSON.parse(env.BOARD_ACTORS);
  } catch {
    return undefined;
  }
  if (typeof mapping !== 'object' || mapping === null || Array.isArray(mapping)) {
    return undefined;
  }
  const entries = mapping as Record<string, unknown>;
  for (const [key, value] of Object.entries(entries)) {
    if (key.trim().toLowerCase() === claims.email.trim().toLowerCase()) {
      if (typeof value !== 'string' || !value.trim()) {
        return undefined;
      }
      return value.trim();
    }
  }
  return undefined;
}

function isWriteRoute(method: string, pathname: string): boolean {
  return (
    (method === 'POST' && pathname === '/api/issues') ||
    (method === 'PATCH' && /^\/api\/issues\/[^/]+$/.test(pathname)) ||
    (method === 'POST' && /^\/api\/issues\/[^/]+\/close$/.test(pathname)) ||
    (method === 'POST' && /^\/api\/issues\/[^/]+\/(respond|dismiss)$/.test(pathname))
  );
}

function isReadRoute(method: string, pathname: string): boolean {
  return (
    method === 'GET' &&
    (pathname === '/api/issues' || /^\/api\/issues\/[^/]+$/.test(pathname))
  );
}

function jsonError(status: number, message: string): Response {
  return Response.json({ error: message }, { status });
}

function cacheTtl(env: WorkerEnv): number {
  const parsed = Number.parseInt(env.BOARD_CACHE_TTL ?? '30', 10);
  if (Number.isNaN(parsed) || parsed < 0) {
    return 30;
  }
  return parsed;
}

export default {
  async fetch(request: Request, env: WorkerEnv): Promise<Response> {
    const url = new URL(request.url);
    const isWrite = isWriteRoute(request.method, url.pathname);
    const isRead = isReadRoute(request.method, url.pathname);
    if (!isWrite && !isRead) {
      // Known paths with the wrong method are a 405; anything else a 404.
      if (/^\/api\/issues(\/[^/]+)?(\/(close|respond|dismiss))?$/.test(url.pathname)) {
        return jsonError(405, 'method not allowed');
      }
      return jsonError(404, 'not found');
    }

    let actor: string | undefined;
    if (isWrite) {
      const assertion = request.headers.get('Cf-Access-Jwt-Assertion');
      if (!assertion) {
        return jsonError(401, 'unauthorized');
      }
      try {
        const claims = await verifyAccessAssertion(
          assertion,
          env.TEAM_DOMAIN ?? '',
          env.AUDIENCE ?? '',
        );
        actor = publicActor(claims, env);
        if (!actor) {
          return jsonError(401, 'unauthorized');
        }
      } catch {
        return jsonError(401, 'unauthorized');
      }
    }

    if (!env.BOARD_BRIDGE) {
      return jsonError(502, 'container not configured');
    }

    // Short-TTL cache for reads, when the runtime provides one (Workers).
    const cache = (globalThis as { caches?: { default?: Cache } }).caches?.default;
    const ttl = isRead ? cacheTtl(env) : 0;
    if (isRead && cache && ttl > 0) {
      const cached = await cache.match(request);
      if (cached) {
        return cached;
      }
    }

    // Forward to the single bridge Container (container.ts), stripping
    // the /api prefix the bridge does not know. The actor header is
    // the only addition; everything else travels as sent.
    const target = new URL(url.pathname.slice('/api'.length) || '/', 'http://container');
    target.search = url.search;
    const headers = new Headers(request.headers);
    headers.delete('host');
    if (actor) {
      headers.set('x-beads-actor', actor);
    }
    let upstream: Response;
    try {
      const stub = env.BOARD_BRIDGE.get(env.BOARD_BRIDGE.idFromName('board-bridge'));
      upstream = await stub.fetch(
        new Request(target, {
          method: request.method,
          headers,
          body: ['POST', 'PATCH'].includes(request.method) ? request : undefined,
        }),
      );
    } catch {
      return jsonError(502, 'container unreachable');
    }

    const response = new Response(upstream.body, upstream);
    if (isRead && ttl > 0) {
      response.headers.set('cache-control', `public, max-age=${ttl}`);
      if (cache && response.ok) {
        await cache.put(request, response.clone());
      }
    }
    return response;
  },
};
