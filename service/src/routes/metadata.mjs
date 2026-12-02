import { sendJson } from '../security.mjs';

const ANILIST_ENDPOINT = 'https://graphql.anilist.co';
const ANILIST_QUERY = `
query ($search: String) {
  Media(search: $search, type: MANGA) {
    id
    title { romaji english native }
    coverImage { extraLarge large }
    description(asHtml: false)
    format
    genres
    synonyms
  }
}
`;

/**
 * Strictly read-only AniList GraphQL metadata fallback cache (Section 6.1).
 * Never stores user accounts, OAuth tokens, or tracking lists.
 */
export function createMetadataRoutes({ fetchImpl = fetch, cacheTtlMs = 60 * 60 * 1000 } = {}) {
  const cache = new Map();

  return {
    async searchAniList(req, res, url) {
      const q = (url.searchParams.get('q') || '').trim();
      if (q.length < 1 || q.length > 120) {
        return sendJson(res, 400, { error: 'Query parameter q must be between 1 and 120 characters.' });
      }

      const key = q.toLowerCase();
      const now = Date.now();
      const cached = cache.get(key);
      if (cached && cached.expiresAt > now) {
        return sendJson(res, 200, { cached: true, media: cached.media });
      }

      try {
        const upstream = await fetchImpl(ANILIST_ENDPOINT, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Accept: 'application/json',
          },
          body: JSON.stringify({
            query: ANILIST_QUERY,
            variables: { search: q },
          }),
        });

        if (!upstream.ok) {
          return sendJson(res, 502, { error: `AniList returned HTTP ${upstream.status}` });
        }

        const payload = await upstream.json();
        const media = payload?.data?.Media || null;
        if (cache.size > 1000) cache.clear();
        cache.set(key, { media, expiresAt: now + cacheTtlMs });

        return sendJson(res, 200, { cached: false, media });
      } catch {
        return sendJson(res, 502, { error: 'Failed to reach AniList metadata endpoint.' });
      }
    },
  };
}
