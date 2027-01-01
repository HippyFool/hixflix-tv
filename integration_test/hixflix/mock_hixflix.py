"""Pretend HixFlix for the emulator check: two made-up live channels, one HLS and one MPEG-TS. Nothing real is contacted."""
import http.server, json, os, subprocess, tempfile, time
from urllib.parse import urlsplit, parse_qs

HLS = tempfile.mkdtemp()
SRC = ["ffmpeg", "-loglevel", "error", "-re", "-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=25", "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000",
       "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", "-g", "50", "-c:a", "aac"]
subprocess.Popen(SRC + ["-f", "hls", "-hls_time", "4", "-hls_list_size", "6", "-hls_flags", "delete_segments", f"{HLS}/live.m3u8"])


class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        print(self.command, self.path.split("?")[0], *a[1:2], flush=True)

    def send(self, code, body, kind="application/json", **headers):
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        for k, v in headers.items():
            self.send_header(k.replace("_", "-"), v)
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        self.send(200, b'{"name":"Test"}', Set_Cookie="hixflix_sid=test; Path=/; HttpOnly")

    def do_GET(self):
        u = urlsplit(self.path)
        if u.path == "/api/sport/channels":
            at = lambda m: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + m * 60))
            shows = [{"title": "Cricket", "sub": "Test pattern v Colour bars", "start": at(-40), "stop": at(50)}, {"title": "News", "sub": "", "start": at(50), "stop": at(80)}]
            return self.send(200, json.dumps({"channels": [{"id": "hls", "name": "Test HLS", "type": "hls", "logo": None, "programs": shows},
                                                           {"id": "ts", "name": "Test TS", "type": "mpegts", "logo": None, "programs": shows}]}).encode())
        if u.path == "/api/sport/play":
            return self.send(200, json.dumps({"url": f"http://{self.headers['Host']}/api/stream/{parse_qs(u.query)['id'][0]}?token=t1.1.x"}).encode())
        if u.path == "/api/stream/hls":
            text = open(f"{HLS}/live.m3u8").read()
            return self.send(200, "\n".join(f"hls/r/{l}?token=t1.1.x" if l.endswith(".ts") else l for l in text.splitlines()).encode(), "application/vnd.apple.mpegurl")
        if u.path.startswith("/api/stream/hls/r/"):
            return self.send(200, open(f"{HLS}/{os.path.basename(u.path)}", "rb").read(), "video/mp2t")
        if u.path == "/api/stream/ts":
            self.send_response(200)
            self.send_header("Content-Type", "video/mp2t")
            self.end_headers()
            p = subprocess.Popen(SRC + ["-f", "mpegts", "pipe:1"], stdout=subprocess.PIPE)
            try:
                while chunk := p.stdout.read(18800):
                    self.wfile.write(chunk)
            except OSError:
                pass
            finally:
                p.kill()
            return
        self.send(404, b"{}")


http.server.ThreadingHTTPServer(("0.0.0.0", 8123), H).serve_forever()
