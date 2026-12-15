import { afterEach, describe, expect, it, vi } from 'vitest';
import { DriveStore } from '../src/drive.ts';

const json = (body: unknown) => new Response(JSON.stringify(body), { headers: { 'content-type': 'application/json' } });

describe('DriveStore', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('calls the global fetch unbound, as Workers requires', async () => {
    // Like Workers, fail if fetch runs with any `this` but the global object.
    const calls: string[] = [];
    const strictFetch = function (this: unknown, input: RequestInfo | URL): Promise<Response> {
      if (this !== undefined && this !== globalThis) throw new TypeError('Illegal invocation');
      const url = String(input);
      calls.push(url);
      if (url.includes('mimeType')) return Promise.resolve(json({ files: [{ id: 'folder' }] }));
      if (url.includes('in+parents') || url.includes('in%20parents')) {
        return Promise.resolve(
          json({
            files: [
              { id: 'e', name: 'events.json', version: '1' },
              { id: 'f', name: 'families.json', version: '1' },
              { id: 's', name: 'sessions.json', version: '1' },
            ],
          })
        );
      }
      return Promise.resolve(json([]));
    };
    vi.stubGlobal('fetch', strictFetch);

    const loaded = await new DriveStore('token').load();
    expect(loaded.data).toEqual({ events: [], families: [], sessions: [], history: {} });
    expect(calls.length).toBeGreaterThan(0);
  });
});
