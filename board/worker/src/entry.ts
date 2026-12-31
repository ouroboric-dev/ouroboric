// Worker entrypoint for wrangler: the handler from index.ts plus the
// Durable Object class the Container binding points at. Kept separate
// so the Node test suite can import index.ts without pulling in the
// Cloudflare runtime modules container.ts uses.
export { default } from './index.ts';
export { BoardBridge } from './container.ts';
