# A static server with byte ranges
import http.server,os,re
class H(http.server.BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(self,*a): pass
    def do_GET(self):
        if 'result?' in self.path: print('ZZ result',self.headers.get('User-Agent'),__import__('urllib.parse').parse.unquote(self.path),flush=True)
        p=self.path.split('?')[0].lstrip('/')
        if not os.path.isfile(p): self.send_response(404); self.send_header('Content-Length','0'); self.end_headers(); return
        d=open(p,'rb').read(); n=len(d); m=re.match(r'bytes=(\d+)-(\d*)',self.headers.get('Range',''))
        t={'html':'text/html','m3u8':'application/vnd.apple.mpegurl','mp4':'audio/mp4'}.get(p.rsplit('.',1)[-1],'application/octet-stream')
        if m: a=int(m[1]); b=min(int(m[2] or n-1),n-1); self.send_response(206); self.send_header('Content-Range',f'bytes {a}-{b}/{n}'); d=d[a:b+1]
        else: self.send_response(200)
        self.send_header('Accept-Ranges','bytes'); self.send_header('Content-Type',t); self.send_header('Content-Length',str(len(d))); self.end_headers(); self.wfile.write(d)
http.server.ThreadingHTTPServer(('127.0.0.1',8124),H).serve_forever()
