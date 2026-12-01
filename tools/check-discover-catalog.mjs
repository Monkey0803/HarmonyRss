import { readFileSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';

const document = JSON.parse(readFileSync(resolve('catalog/feeds.json'), 'utf8'));
if (document.version !== 1 || !Array.isArray(document.feeds) || document.feeds.length < 30) {
  throw new Error('Invalid catalog version or feed list');
}
const categories = new Set(['tech', 'design', 'business', 'science', 'indie', 'cn']);
const keys = new Set();
for (const feed of document.feeds) {
  if (typeof feed.title !== 'string' || !feed.title.trim() || feed.title.length > 100 ||
    typeof feed.feedUrl !== 'string' || typeof feed.siteUrl !== 'string' ||
    !feed.feedUrl.startsWith('https://') || !feed.siteUrl.startsWith('https://') ||
    !categories.has(feed.category) || !Array.isArray(feed.tags) || feed.tags.length > 12 ||
    feed.tags.some(tag => typeof tag !== 'string' || !tag.trim()) ||
    typeof feed.popularity !== 'number' || feed.popularity < 0 || feed.popularity > 100) {
    throw new Error(`Invalid catalog item: ${feed.title}`);
  }
  const url = new URL(feed.feedUrl);
  const key = `${url.host.replace(/^www\./, '').toLowerCase()}${url.pathname.replace(/\/+$/, '')}${url.search}`;
  if (keys.has(key)) throw new Error(`Duplicate feed: ${feed.feedUrl}`);
  keys.add(key);
}
const builtin = readFileSync(resolve('entry/src/main/ets/model/Discover.ets'), 'utf8');
const builtinUrls = [...builtin.matchAll(/new DiscoverFeed\('[^']*',\s*'([^']+)'/g)].map(match => match[1]);
const onlineUrls = new Set(document.feeds.map(feed => feed.feedUrl));
for (const feed of document.feeds) {
  if (!builtinUrls.includes(feed.feedUrl)) throw new Error(`Missing built-in fallback: ${feed.feedUrl}`);
}
for (const url of builtinUrls) {
  if (!onlineUrls.has(url)) throw new Error(`Missing online catalog entry: ${url}`);
}
if (process.argv.includes('--network')) {
  const results = [];
  for (let index = 0; index < document.feeds.length; index += 2) {
    const batch = await Promise.all(document.feeds.slice(index, index + 2).map(async feed => {
      const started = Date.now();
      const result = { title: feed.title, feedUrl: feed.feedUrl, checkedAt: new Date().toISOString(),
        status: 0, finalUrl: '', documentType: '', outcome: '', durationMs: 0 };
      try {
        const response = await fetch(feed.feedUrl, {
          headers: { Accept: 'application/rss+xml, application/atom+xml, application/feed+json, */*',
            'User-Agent': 'HarmonyRss/1.0 (HarmonyOS)' },
          signal: AbortSignal.timeout(12000),
        });
        result.status = response.status;
        result.finalUrl = response.url;
        const body = await response.text();
        const head = body.slice(0, 8192).trim();
        if (head.startsWith('{')) {
          try {
            const json = JSON.parse(body);
            if (typeof json.version === 'string' && json.version.startsWith('https://jsonfeed.org/version/') &&
              Array.isArray(json.items)) result.documentType = 'json';
          } catch { /* Report invalid content below. */ }
        } else {
          const root = head.match(/^(?:\s|<\?[\s\S]*?\?>|<!--[\s\S]*?-->|<!DOCTYPE\s+(?:[^>"'\[]|"[^"]*"|'[^']*'|\[[\s\S]*?\])*>)*<(rss|feed|rdf:rdf)(?=[\s/>])/i);
          result.documentType = root ? root[1].toLowerCase() : '';
        }
        result.outcome = response.status !== 200 ? `HTTP ${response.status}` : !body.length ? 'empty response' :
          result.documentType ? 'feed document detected' : 'invalid feed document';
      } catch (error) {
        result.outcome = error.name === 'TimeoutError' ? 'timeout' : `network error: ${error.message}`;
      }
      result.durationMs = Date.now() - started;
      console.log(`${result.title}: ${result.outcome}`);
      return result;
    }));
    results.push(...batch);
  }
  const reportIndex = process.argv.indexOf('--report');
  if (reportIndex >= 0) {
    const reportPath = process.argv[reportIndex + 1];
    if (!reportPath || reportPath.startsWith('--')) throw new Error('--report requires a file path');
    writeFileSync(resolve(reportPath), JSON.stringify({ checkedAt: new Date().toISOString(),
      note: 'Desktop network check; XML signatures do not replace device parser verification.', results }, null, 2) + '\n');
  }
  const failures = results.filter(result => result.outcome !== 'feed document detected');
  if (failures.length) {
    console.error(`${failures.length} of ${results.length} feeds failed this network check`);
    process.exitCode = 1;
  }
}
console.log(`Catalog valid: ${document.feeds.length} feeds`);
