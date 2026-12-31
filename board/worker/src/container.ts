// The board bridge as a Cloudflare Container, bound as BOARD_BRIDGE
// (see board/wrangler.toml.example). The container starts on a fresh
// disk every time, which is fine: the DoltHub database is the source
// of truth. On start the bridge seeds its ~/.dolt credential from
// DOLT_CRED_JWK and runs `bd init --remote <BOARD_REMOTE>` against
// the existing database, then pulls before every request and pushes
// after every write. No volume, no host mount, no persistence to lose.
//
// Runtime-only module: it imports cloudflare:workers, so it is kept
// out of index.ts, whose handler the Node test suite exercises.

import { DurableObject } from 'cloudflare:workers';

interface BoardEnv {
  BOARD_REMOTE: string;
  DOLT_CRED_JWK: string;
}

const INACTIVITY_TIMEOUT_MS = 10 * 60 * 1000;

export class BoardBridge extends DurableObject<BoardEnv> {
  private starting: Promise<void> | undefined;

  async fetch(request: Request): Promise<Response> {
    this.starting ??= this.startAndWaitForPort().finally(() => {
      this.starting = undefined;
    });
    await this.starting;

    const url = new URL(request.url);
    url.protocol = 'http:';
    url.host = 'container';
    const forwarded = new Request(url, request);
    forwarded.headers.delete('host');
    return this.ctx.container.getTcpPort(8080).fetch(forwarded);
  }

  private async startAndWaitForPort(): Promise<void> {
    const container = this.ctx.container;
    if (!container.running) {
      container.start({
        image: container.images.base,
        instance: 'basic',
        enableInternet: true,
        env: {
          HOME: '/tmp',
          BEADS_DIR: '/data/.beads',
          PORT: '8080',
          BD_NON_INTERACTIVE: '1',
          BOARD_REMOTE: this.env.BOARD_REMOTE,
          DOLT_CRED_JWK: this.env.DOLT_CRED_JWK,
        },
      });
    }
    await container.setInactivityTimeout(INACTIVITY_TIMEOUT_MS);

    const port = container.getTcpPort(8080);
    let lastError: unknown;
    for (let attempt = 0; attempt < 100; attempt++) {
      try {
        const response = await port.fetch('http://container/health', {
          signal: AbortSignal.timeout(1000),
        });
        await response.body?.cancel();
        if (response.ok) {
          return;
        }
        throw new Error(`Health check returned ${response.status}`);
      } catch (error) {
        lastError = error;
        await new Promise((resolve) => setTimeout(resolve, 200));
      }
    }
    throw new Error('Container did not become ready on port 8080', { cause: lastError });
  }
}
