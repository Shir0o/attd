// Public origin the OAuth metadata advertises. RFC 9728 needs an absolute HTTPS
// URL and the provider reads it at module scope, before any env exists. Change
// it to the deployed origin before deploying; the placeholder keeps the Worker
// name from wrangler.toml; put your own workers.dev subdomain in.
export const PUBLIC_URL = 'https://attd-mcp.YOUR-SUBDOMAIN.workers.dev';

/** Google's callback for the sign-in. Register this exact URL on the OAuth client. */
export const GOOGLE_REDIRECT_PATH = '/callback';
