const http = require('http'), fs = require('fs'), path = require('path');
const { chromium } = require('playwright-core');
http.createServer((q, r) => { const f = q.url.split('?')[0].slice(1); if (!f) { r.writeHead(200, {'content-type': 'text/html'}); return r.end('<title>x</title>'); } const p = f === 'hls.min.js' ? 'assets/js/hls.min.js' : path.join('tool/zz/cr', f);
  if (!fs.existsSync(p)) { r.writeHead(404); return r.end(); } r.writeHead(200, {'content-type': f.endsWith('html') ? 'text/html' : 'text/javascript'}); r.end(fs.readFileSync(p)); }).listen(8123, async () => {
  const c = await chromium.launchPersistentContext(path.join(process.env.RUNNER_TEMP, 'prof'), {channel: process.argv[2], headless: false, ignoreDefaultArgs: ['--disable-component-update', '--mute-audio'], args: ['--autoplay-policy=no-user-gesture-required']});
  console.log('ZZ', c.browser()?.version());
  const p = c.pages()[0] || await c.newPage(); p.on('console', (m) => console.log('ZZ console', m.text()));
  await p.goto('http://127.0.0.1:8123/');
  for (let i = 0; i < 12; i++) { const ok = await p.evaluate(async () => { try { await navigator.requestMediaKeySystemAccess('com.widevine.alpha', [{initDataTypes: ['cenc'], audioCapabilities: [{contentType: 'audio/mp4; codecs="mp4a.40.2"'}]}]); return true; } catch (e) { return String(e); } }); console.log('ZZ widevine', ok); if (ok === true) break; await new Promise((r) => setTimeout(r, 5000)); }
  for (const s of ['https://storage.googleapis.com/shaka-demo-assets/angel-one-widevine-hls/hls.m3u8']) {
    await p.goto('http://127.0.0.1:8123/wv.html?src=' + encodeURIComponent(s));
    await p.waitForFunction(() => window.result, null, {timeout: 60000});
    console.log('ZZ', s, JSON.stringify(await p.evaluate(() => window.result)));
  }
  await c.close(); process.exit(0);
});
