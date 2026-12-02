/* Isolated emulator QA server: localhost only, no accounts or external requests. */
const http = require('node:http');
const base = 'http://10.0.2.2:18796';
let badReady = false; let failB = true;
function feed(letter) { return `<?xml version="1.0"?><rss version="2.0"><channel><title>Optimization Feed ${letter}</title><link>${base}/</link><description>QA</description>${[1,2,3].map(i=>`<item><guid>${base}/article-${encodeURIComponent(letter)}-${i}</guid><title>Optimization Article ${letter} ${i}</title><link>${base}/article-${encodeURIComponent(letter)}-${i}</link><description>Offline test summary ${letter} ${i}</description></item>`).join('')}</channel></rss>`; }
const server = http.createServer((req,res) => {
  console.log(Date.now(), req.method, req.url);
  if (req.url === '/recover-b') { failB = false; res.end('ok'); return; }
  if (req.url === '/feed-b' && failB) { res.writeHead(503); res.end('temporary failure'); return; }
  if (req.url === '/ready') { badReady = true; res.end('ready'); return; }
  if (req.url.startsWith('/bad') && !badReady) { res.writeHead(503); res.end('temporary failure'); return; }
  if (req.url.startsWith('/site')) { res.setHeader('Content-Type','text/html'); res.end(`<html><head><title>Multiple feeds</title><link rel="alternate" type="application/rss+xml" title="Feed A" href="${base}/feed-c"><link rel="alternate" type="application/rss+xml" title="Feed B" href="${base}/feed-d"></head><body>QA</body></html>`); return; }
  if (req.url.startsWith('/feed-') || req.url.startsWith('/bad')) { res.setHeader('Content-Type','application/rss+xml'); res.end(feed(req.url === '/feed-d' ? 'Long German candidate D with a descriptive subscription title' : (req.url === '/feed-c' ? 'C' : (req.url.startsWith('/bad') ? 'Recovered' : 'B')))); return; }
  if (req.url.startsWith('/article-')) { setTimeout(()=>{res.setHeader('Content-Type','text/html');res.end('<html><head><title>Offline test</title></head><body><article><h1>Offline test</h1>'+('<p>Readable offline acceptance content, with paragraphs and no external requests.</p>'.repeat(80))+'</article></body></html>');},8000);return; }
  res.writeHead(404);res.end('not found');
});
server.listen(18796, '127.0.0.1',()=>console.log('fixture ready'));
