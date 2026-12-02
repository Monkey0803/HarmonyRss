/* Local-only RSS/HTML fixture for real ArkWeb TOC and sharing acceptance. Stop with Ctrl+C. */
const http = require('node:http');
const base = 'http://10.0.2.2:18797';
const paragraph = '<p>本地阅读验收段落。This deterministic article verifies real Reader extraction and table of contents navigation, without external resources. </p>';
function page(id) {
  const chapters = id === 'a' ? 40 : 2;
  return '<!doctype html><html><head><meta charset="utf-8"><title>TODO acceptance ' + id.toUpperCase() + '</title></head><body>' +
    '<nav>Navigation outside the article</nav><article><h1>TODO acceptance ' + id.toUpperCase() + '</h1>' +
    paragraph.repeat(8) + '<h2> </h2><h2>Quote &quot;hello&quot; · C:\\folder · 中文🙂</h2>' + paragraph.repeat(3) +
    '<pre><code>const greeting = "hello";\nconsole.log(greeting);</code></pre>' +
    '<table><tr><th>Item</th><th>Value</th></tr><tr><td>QA</td><td>42</td></tr></table>' +
    Array.from({ length: chapters }, (_,i) => '<h2>QA Chapter ' + (i+1) + '</h2>' + paragraph.repeat(5)).join('') +
    '<p>END-OF-QA-TODO-' + id.toUpperCase() + '</p></article><footer>Outside footer</footer></body></html>';
}
http.createServer((req,res) => {
  console.log(Date.now(), req.method, req.url);
  if (req.url === '/feed.xml') {
    res.setHeader('Content-Type','application/rss+xml; charset=utf-8');
    res.end('<?xml version="1.0" encoding="UTF-8"?><rss version="2.0"><channel><title>TODO acceptance feed</title><link>' + base + '</link><description>Isolated QA</description>' +
      ['a','b'].map((id,i) => '<item><guid>' + base+'/'+id+'</guid><title>TODO acceptance ' + id.toUpperCase() + '</title><link>' + base+'/'+id+'</link><description>Local deterministic Reader and sharing acceptance.</description><pubDate>' + new Date(1796200000000-i*60000).toUTCString() + '</pubDate></item>').join('') + '</channel></rss>'); return;
  }
  if (req.url === '/a' || req.url === '/b') { res.setHeader('Content-Type','text/html; charset=utf-8'); res.end(page(req.url.slice(1))); return; }
  res.writeHead(404);res.end('not found');
}).listen(18797,'127.0.0.1',()=>console.log('reading acceptance fixture ready'));
