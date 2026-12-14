// Cloudflare Worker entry: OAuth 2.1 authorization server for Claude, with
// Google as the sign-in, in front of a stateless MCP endpoint at /mcp.
//
// KV holds only what the OAuth provider needs: client registrations, grants and
// tokens, and short-lived sign-in transactions. A tool call reads one token
// record; writes happen at sign-in and about once an hour of use, when the
// Google access token is refreshed.
import OAuthProvider, { GrantType, type OAuthHelpers } from '@cloudflare/workers-oauth-provider';
import { PUBLIC_URL, GOOGLE_REDIRECT_PATH } from './config.ts';
import { handleAuthorize, handleCallback } from './consent.ts';
import { type GoogleProps, refresh, secondsLeft } from './google.ts';
import { handleMcp } from './mcp.ts';

export interface Env {
  OAUTH_KV: KVNamespace;
  OAUTH_PROVIDER: OAuthHelpers;
  /** Zone for "today", e.g. America/Los_Angeles. */
  TIME_ZONE: string;
  /** Web OAuth client from the app's own Google Cloud project (drive.file is per project). */
  GOOGLE_CLIENT_ID: string;
  /** Secret: `wrangler secret put GOOGLE_CLIENT_SECRET`. */
  GOOGLE_CLIENT_SECRET: string;
  /** Secret: the one Google account allowed to connect, `wrangler secret put ALLOWED_GOOGLE_EMAIL`. */
  ALLOWED_GOOGLE_EMAIL: string;
}

const MCP_RESOURCE = `${PUBLIC_URL}/mcp`;

const defaultHandler = {
  async fetch(request: Request, env: Env): Promise<Response> {
    const { pathname } = new URL(request.url);
    if (pathname === '/authorize') return handleAuthorize(request, env);
    if (pathname === GOOGLE_REDIRECT_PATH) return handleCallback(request, env);
    if (pathname === '/healthz') return new Response('ok', { headers: { 'content-type': 'text/plain' } });
    return new Response('Not found', { status: 404 });
  },
};

const apiHandler = {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    return handleMcp(request, env, ctx.props as GoogleProps);
  },
};

export default new OAuthProvider<Env>({
  apiRoute: '/mcp',
  apiHandler,
  defaultHandler,
  authorizeEndpoint: '/authorize',
  tokenEndpoint: '/token',
  clientRegistrationEndpoint: '/register',
  resourceMetadata: { resource: MCP_RESOURCE, resource_name: 'attd attendance' },
  scopesSupported: ['attendance'],
  // Each access token lives as long as the Google token inside it (see below).
  refreshTokenTTL: 30 * 24 * 60 * 60,
  clientRegistrationTTL: 90 * 24 * 60 * 60,
  tokenExchangeCallback: async ({ grantType, props, env }) => {
    if (grantType === GrantType.AUTHORIZATION_CODE) {
      return { accessTokenTTL: secondsLeft(props as GoogleProps) };
    }
    if (grantType === GrantType.REFRESH_TOKEN) {
      const next = await refresh(env, props as GoogleProps);
      return { newProps: next, accessTokenTTL: secondsLeft(next) };
    }
  },
});
