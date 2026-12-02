import { readJsonBody, sendJson } from '../security.mjs';

/**
 * GitHub OAuth code-to-token exchange proxy.
 * Keeps GITHUB_CLIENT_SECRET strictly server-side so mobile APKs never embed secrets.
 */
export function createOAuthRoutes({ config, fetchImpl = fetch }) {
  return {
    async exchangeGitHubToken(req, res) {
      if (!config.githubClientId || !config.githubClientSecret) {
        return sendJson(res, 503, {
          error: 'GitHub OAuth is not configured on this service instance.',
        });
      }

      const body = await readJsonBody(req);
      const code = typeof body.code === 'string' ? body.code.trim() : '';
      const redirectUri = typeof body.redirectUri === 'string' ? body.redirectUri.trim() : '';
      const codeVerifier = typeof body.codeVerifier === 'string' ? body.codeVerifier.trim() : undefined;

      if (!code || code.length > 512) {
        return sendJson(res, 400, { error: 'Valid authorization code is required.' });
      }
      if (!config.allowedRedirectUris.has(redirectUri)) {
        return sendJson(res, 400, { error: 'Disallowed OAuth redirectUri.' });
      }

      const payload = {
        client_id: config.githubClientId,
        client_secret: config.githubClientSecret,
        code,
        redirect_uri: redirectUri,
        ...(codeVerifier ? { code_verifier: codeVerifier } : {}),
      };

      try {
        const upstream = await fetchImpl('https://github.com/login/oauth/access_token', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Accept: 'application/json',
          },
          body: JSON.stringify(payload),
        });

        const data = await upstream.json();
        if (!upstream.ok || data.error || !data.access_token) {
          return sendJson(res, 401, {
            error: data.error_description || data.error || 'GitHub token exchange failed.',
          });
        }

        return sendJson(res, 200, {
          accessToken: data.access_token,
          tokenType: data.token_type || 'bearer',
          scope: data.scope || '',
        });
      } catch {
        return sendJson(res, 502, { error: 'Upstream GitHub OAuth service unavailable.' });
      }
    },
  };
}
