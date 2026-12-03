import fs from 'node:fs';

import { YOUTUBE_CHANNEL_ID_REGEX, sendJson } from '../security.mjs';

const PROMO_KEYWORDS = ['trailer', 'teaser', 'pv', 'official', 'announcement', '#shorts', 'promo', 'preview'];
const ALLOWED_FORMATS = new Set(['webtoon', 'manhwa', 'manhua', 'manga', 'comic']);

function extractSeriesTitle(rawTitle) {
  let cleaned = rawTitle.replace(/[\(\[\{][^\)\]\}]*[\)\]\}]/g, ' ');
  cleaned = cleaned.replace(
    /(\||-|–|—|:)?\s*(official\s*)?(trailer|teaser|pv|promo|preview|announcement|#shorts|webtoon|manga|manhwa|comics?).*$/i,
    ' ',
  );
  cleaned = cleaned.replace(/#\w+/g, ' ').replace(/["“”‘’]/g, '').replace(/\s+/g, ' ').trim();
  return cleaned || rawTitle.trim();
}

const NAMED_XML_ENTITIES = {
  amp: '&',
  lt: '<',
  gt: '>',
  quot: '"',
  apos: "'",
};

export function decodeXmlEntities(text) {
  return String(text || '').replace(
    /&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos);/gi,
    (full, token) => {
      const lower = token.toLowerCase();
      if (NAMED_XML_ENTITIES[lower]) return NAMED_XML_ENTITIES[lower];
      if (lower.startsWith('#x')) {
        const cp = Number.parseInt(lower.slice(2), 16);
        return Number.isFinite(cp) && cp > 0 && cp <= 0x10ffff ? String.fromCodePoint(cp) : full;
      }
      if (lower.startsWith('#')) {
        const cp = Number.parseInt(lower.slice(1), 10);
        return Number.isFinite(cp) && cp > 0 && cp <= 0x10ffff ? String.fromCodePoint(cp) : full;
      }
      return full;
    },
  );
}

function parseAtomEntries(xmlText, channel, preferredFormat) {
  const entries = [];
  const entryRegex = /<entry>([\s\S]*?)<\/entry>/gi;
  let match;
  while ((match = entryRegex.exec(xmlText)) !== null) {
    const block = match[1];
    const videoId = (/<yt:videoId>([^<]+)<\/yt:videoId>/i.exec(block)?.[1] || '').trim();
    const rawTitle = decodeXmlEntities(/<title>([^<]+)<\/title>/i.exec(block)?.[1] || '').trim();
    const publishedAt = (/<published>([^<]+)<\/published>/i.exec(block)?.[1] || '').trim();

    if (!videoId || !rawTitle) continue;
    const lower = rawTitle.toLowerCase();
    if (!PROMO_KEYWORDS.some((kw) => lower.includes(kw))) continue;

    entries.push({
      videoId,
      rawTitle,
      seriesTitle: extractSeriesTitle(rawTitle),
      channelName: channel.name,
      format: preferredFormat,
      thumbnailUrl: `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`,
      publishedAt: publishedAt || new Date().toISOString(),
    });
  }
  return entries;
}

/**
 * Allowlisted Zero-Quota Clips Atom RSS Aggregator (Section 7.2).
 * Only fetches curated official YouTube channel IDs from `clips_channels.json` (zero SSRF).
 */
export function createClipsRoutes({ config, fetchImpl = fetch, cacheTtlMs = 30 * 60 * 1000 }) {
  let channels = [];
  try {
    const raw = JSON.parse(fs.readFileSync(config.clipsChannelsPath, 'utf8'));
    channels = (raw.channels || []).filter(
      (c) => typeof c.channelId === 'string' && YOUTUBE_CHANNEL_ID_REGEX.test(c.channelId),
    );
  } catch {
    channels = [];
  }

  const cache = new Map();

  return {
    listChannels(req, res) {
      return sendJson(res, 200, { count: channels.length, channels });
    },

    async feed(req, res, url) {
      const rawFormats = (url.searchParams.get('formats') || 'webtoon,manhwa,manhua,manga,comic')
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .filter((s) => ALLOWED_FORMATS.has(s));

      const activeFormats = rawFormats.length > 0 ? new Set(rawFormats) : ALLOWED_FORMATS;
      const cacheKey = [...activeFormats].sort().join(',');
      const now = Date.now();

      const hit = cache.get(cacheKey);
      if (hit && hit.expiresAt > now) {
        return sendJson(res, 200, { cached: true, clips: hit.clips });
      }

      const selectedChannels = channels.filter((ch) =>
        (ch.formats || []).some((fmt) => activeFormats.has(fmt)),
      );

      const rawClips = [];
      await Promise.all(
        selectedChannels.slice(0, 8).map(async (channel) => {
          try {
            const rssUrl = `https://www.youtube.com/feeds/videos.xml?channel_id=${encodeURIComponent(
              channel.channelId,
            )}`;
            const resp = await fetchImpl(rssUrl);
            if (!resp.ok) return;
            const xml = await resp.text();
            const fmt = (channel.formats || []).find((f) => activeFormats.has(f)) || 'manga';
            rawClips.push(...parseAtomEntries(xml, channel, fmt));
          } catch {
            // Skip individual channel failures gracefully.
          }
        }),
      );

      const seenVideoIds = new Set();
      const clips = [];
      for (const clip of rawClips) {
        if (seenVideoIds.has(clip.videoId)) continue;
        seenVideoIds.add(clip.videoId);
        clips.push(clip);
      }

      clips.sort((a, b) => {
        const ta = Date.parse(a.publishedAt);
        const tb = Date.parse(b.publishedAt);
        return (Number.isFinite(tb) ? tb : 0) - (Number.isFinite(ta) ? ta : 0);
      });

      if (cache.size >= 64) {
        for (const [k, v] of cache) {
          if (v.expiresAt <= now) cache.delete(k);
        }
        if (cache.size >= 64) cache.clear();
      }
      cache.set(cacheKey, { clips, expiresAt: now + cacheTtlMs });
      return sendJson(res, 200, { cached: false, clips });
    },
  };
}
