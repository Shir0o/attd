// MCP over Streamable HTTP, stateless: one server and transport per request.
import { WebStandardStreamableHTTPServerTransport } from '@modelcontextprotocol/sdk/server/webStandardStreamableHttp.js';
import { DriveStore } from '../src/drive.ts';
import { createMcpServer } from '../src/tools.ts';
import type { GoogleProps } from './google.ts';
import type { Env } from './index.ts';

export async function handleMcp(request: Request, env: Env, props: GoogleProps): Promise<Response> {
  // A stateless server has no stream to offer on GET; 405 stops clients
  // reconnecting in a loop (MCP spec, Streamable HTTP).
  if (request.method !== 'POST') {
    return new Response('Method Not Allowed', { status: 405, headers: { allow: 'POST' } });
  }
  const store = new DriveStore(props.accessToken);
  const server = createMcpServer(store, { timeZone: env.TIME_ZONE || 'America/Los_Angeles' });
  const transport = new WebStandardStreamableHTTPServerTransport({
    sessionIdGenerator: undefined,
    enableJsonResponse: true,
  });
  await server.connect(transport);
  try {
    return await transport.handleRequest(request);
  } finally {
    void server.close();
  }
}
