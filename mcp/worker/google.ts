// Google sign-in for the connector: the owner signs in with the Google account
// the app syncs to, and the connector keeps that account's Drive tokens in the
// grant (encrypted by the OAuth provider). Any other Google account is refused.
import { OAuthError } from '@cloudflare/workers-oauth-provider';
import { GOOGLE_REDIRECT_PATH, PUBLIC_URL } from './config.ts';
import type { Env } from './index.ts';

export const GOOGLE_SCOPES = ['openid', 'email', 'https://www.googleapis.com/auth/drive.file'];

/** What the grant carries to the MCP handler. */
export interface GoogleProps {
  accessToken: string;
  /** Epoch milliseconds. */
  expiresAt: number;
  refreshToken: string;
}

interface TokenResponse {
  access_token?: string;
  expires_in?: number;
  refresh_token?: string;
  scope?: string;
  error?: string;
}

/** Refresh this long before Google's own expiry. */
const MARGIN_SECONDS = 120;

export function googleAuthorizeUrl(env: Env, state: string, codeChallenge: string): string {
  const params = new URLSearchParams({
    client_id: env.GOOGLE_CLIENT_ID,
    redirect_uri: `${PUBLIC_URL}${GOOGLE_REDIRECT_PATH}`,
    response_type: 'code',
    scope: GOOGLE_SCOPES.join(' '),
    access_type: 'offline',
    prompt: 'consent',
    include_granted_scopes: 'false',
    state,
    code_challenge: codeChallenge,
    code_challenge_method: 'S256',
  });
  return `https://accounts.google.com/o/oauth2/v2/auth?${params}`;
}

/** Exchanges the callback's code, then checks it is the owner's account with Drive access. */
export async function exchangeCode(env: Env, code: string, verifier: string): Promise<GoogleProps> {
  const tokens = await tokenRequest(env, {
    grant_type: 'authorization_code',
    code,
    code_verifier: verifier,
    redirect_uri: `${PUBLIC_URL}${GOOGLE_REDIRECT_PATH}`,
  });
  if (!tokens.access_token || !tokens.refresh_token) {
    throw new SignInError('Google did not return the tokens the connector needs. Try connecting again.');
  }
  if (!(tokens.scope ?? '').split(' ').includes(GOOGLE_SCOPES[2])) {
    throw new SignInError('Google Drive access was not granted, so the connector cannot read attendance.');
  }
  const info = await fetch('https://openidconnect.googleapis.com/v1/userinfo', {
    headers: { authorization: `Bearer ${tokens.access_token}` },
  });
  const user = (await info.json()) as { email?: string; email_verified?: boolean };
  const allowed = (env.ALLOWED_GOOGLE_EMAIL ?? '').trim().toLowerCase();
  if (!info.ok || !allowed || user.email_verified !== true || user.email?.toLowerCase() !== allowed) {
    await revoke(tokens.refresh_token);
    throw new SignInError('This Google account is not the one this connector is set up for.');
  }
  return {
    accessToken: tokens.access_token,
    expiresAt: Date.now() + ((tokens.expires_in ?? 3600) - MARGIN_SECONDS) * 1000,
    refreshToken: tokens.refresh_token,
  };
}

/** New Google access token for a refreshed grant. A revoked Google grant ends this grant too. */
export async function refresh(env: Env, props: GoogleProps): Promise<GoogleProps> {
  const tokens = await tokenRequest(env, { grant_type: 'refresh_token', refresh_token: props.refreshToken });
  if (tokens.error === 'invalid_grant') {
    throw new OAuthError('invalid_grant', { description: 'Google access was revoked; connect again.' });
  }
  if (!tokens.access_token) {
    throw new OAuthError('temporarily_unavailable', {
      description: 'Google did not refresh the sign-in.',
      statusCode: 503,
      headers: { 'Retry-After': '30' },
    });
  }
  return {
    accessToken: tokens.access_token,
    expiresAt: Date.now() + ((tokens.expires_in ?? 3600) - MARGIN_SECONDS) * 1000,
    refreshToken: tokens.refresh_token ?? props.refreshToken,
  };
}

export function secondsLeft(props: GoogleProps): number {
  return Math.max(60, Math.floor((props.expiresAt - Date.now()) / 1000));
}

async function tokenRequest(env: Env, body: Record<string, string>): Promise<TokenResponse> {
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ ...body, client_id: env.GOOGLE_CLIENT_ID, client_secret: env.GOOGLE_CLIENT_SECRET }),
  });
  return (await res.json()) as TokenResponse;
}

async function revoke(token: string): Promise<void> {
  await fetch('https://oauth2.googleapis.com/revoke', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ token }),
  }).catch(() => undefined);
}

export class SignInError extends Error {}

export async function pkcePair(): Promise<{ verifier: string; challenge: string }> {
  const verifier = base64url(crypto.getRandomValues(new Uint8Array(32)));
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier));
  return { verifier, challenge: base64url(new Uint8Array(digest)) };
}

function base64url(bytes: Uint8Array): string {
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}
