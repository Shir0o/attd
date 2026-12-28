// The connect flow.
//
// GET  /authorize  shows which app is asking, with a "Continue with Google" button.
// POST /authorize  records the approval and sends the browser to Google.
// GET  /callback   checks it is the owner's Google account, then hands Claude its code.
//
// The provider binds each step to the browser with a cookie, so a link cannot
// be replayed from another browser.
import { AuthorizationError, type AuthRequest } from '@cloudflare/workers-oauth-provider';
import { SignInError, exchangeCode, googleAuthorizeUrl, pkcePair } from './google.ts';
import type { Env } from './index.ts';

export async function handleAuthorize(request: Request, env: Env): Promise<Response> {
  const helpers = env.OAUTH_PROVIDER;
  try {
    if (request.method === 'GET') {
      const authRequest = await helpers.parseAuthRequest(request);
      const consent = await helpers.beginConsent(authRequest);
      const headers = new Headers(consent.headers);
      headers.set('content-type', 'text/html; charset=utf-8');
      secureHtmlHeaders(headers);
      return new Response(page(clientName(authRequest), consent.handle), { headers });
    }
    if (request.method !== 'POST') {
      return new Response('Method not allowed', { status: 405, headers: { allow: 'GET, POST' } });
    }
    const form = await request.formData();
    const handle = String(form.get('handle') ?? '');
    const approved = await helpers.approveConsent(request, handle, { scope: ['attendance'] });
    const { verifier, challenge } = await pkcePair();
    const upstream = await helpers.beginUpstream(approved.request, {
      data: { verifier },
      headers: approved.headers,
    });
    upstream.headers.set('location', googleAuthorizeUrl(env, upstream.state, challenge));
    secureRedirectHeaders(upstream.headers);
    return new Response(null, { status: 302, headers: upstream.headers });
  } catch (error) {
    return failure(error);
  }
}

export async function handleCallback(request: Request, env: Env): Promise<Response> {
  try {
    const resumed = await env.OAUTH_PROVIDER.finishUpstream<{ verifier: string }>(request);
    const url = new URL(request.url);
    const code = url.searchParams.get('code');
    if (!code) throw new SignInError('Google sign-in was cancelled.');
    const props = await exchangeCode(env, code, resumed.data.verifier);
    const { redirectTo } = await env.OAUTH_PROVIDER.completeAuthorization({
      request: resumed.request,
      userId: 'owner',
      metadata: { connectedAt: new Date().toISOString() },
      scope: ['attendance'],
      props,
    });
    const headers = new Headers(resumed.headers);
    headers.set('location', redirectTo);
    secureRedirectHeaders(headers);
    return new Response(null, { status: 302, headers });
  } catch (error) {
    return failure(error);
  }
}

function failure(error: unknown): Response {
  if (error instanceof AuthorizationError && error.redirectTo) {
    const headers = secureRedirectHeaders(new Headers({ location: error.redirectTo }));
    return new Response(null, { status: 302, headers });
  }
  const message =
    error instanceof SignInError || error instanceof AuthorizationError
      ? error.message
      : 'Something went wrong while connecting. Try again.';
  const headers = secureHtmlHeaders(new Headers({ 'content-type': 'text/html; charset=utf-8' }));
  return new Response(shell('Could not connect', `<p>${esc(message)}</p>`), {
    status: 400,
    headers,
  });
}

function secureHtmlHeaders(headers: Headers): Headers {
  headers.set(
    'content-security-policy',
    "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'"
  );
  headers.set('x-frame-options', 'DENY');
  headers.set('x-content-type-options', 'nosniff');
  headers.set('referrer-policy', 'no-referrer');
  headers.set('cache-control', 'no-store');
  return headers;
}

function secureRedirectHeaders(headers: Headers): Headers {
  headers.set('cache-control', 'no-store');
  headers.set('referrer-policy', 'no-referrer');
  return headers;
}

function clientName(authRequest: AuthRequest): string {
  try {
    return new URL(authRequest.redirectUri).hostname;
  } catch {
    return 'An app';
  }
}

function page(client: string, handle: string): string {
  return shell(
    'Connect attd',
    `<p><strong>${esc(client)}</strong> is asking to read your attendance and to mark people, add people
     and change event rosters in attd.</p>
     <form method="post">
       <input type="hidden" name="handle" value="${esc(handle)}">
       <button type="submit">Continue with Google</button>
     </form>
     <p class="fine">Sign in with the Google account the app syncs to. Nothing here deletes people,
     events or meetings.</p>`
  );
}

function shell(title: string, body: string): string {
  return `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${esc(title)}</title>
<style>
  body { margin:0; min-height:100vh; display:grid; place-items:center; background:#f6f3ee; color:#2b2722;
         font:15px/1.6 ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif; }
  main { width:min(24rem, calc(100vw - 3rem)); padding:2rem; background:#fff; border-radius:20px; }
  h1 { font-size:1.15rem; margin:0 0 .5rem; }
  button { margin-top:.5rem; width:100%; padding:.75rem 1rem; border:0; border-radius:999px;
           background:#2b2722; color:#fff; font:600 .95rem/1 inherit; cursor:pointer; }
  .fine { color:#7a7268; font-size:.8rem; margin-top:1rem; }
</style></head>
<body><main><h1>${esc(title)}</h1>${body}</main></body></html>`;
}

function esc(value: string): string {
  return value.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
}
