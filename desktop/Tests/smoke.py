"""Exercise the native model using a packaged runtime and simulated inference."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Engine(BaseHTTPRequestHandler):
    def do_GET(self):
        assert self.path == "/status"
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps({
            "ready": True, "instance": {"id": "test", "pid": 42},
            "memory_governor": {
                "current_bytes": 7_400_000_000, "peak_bytes": 7_500_000_000,
                "limit_bytes": 7_784_628_224, "host_available_bytes": 9_000_000_000,
                "pressure": "normal", "thermal": "nominal",
            },
            "streamed_experts": {
                "slots": 5120, "experts": 10240, "arena_bytes": 4_404_019_200,
                "slot_bytes": [819200, 819200, 917504, 917504, 1048576, 1048576],
                "decode": {"hit_rate": 0.89, "read_bytes": 1_200_000_000},
                "prefill": {"hit_rate": 0.74, "read_bytes": 3_400_000_000},
            },
        }).encode())

    def do_POST(self):
        assert self.path == "/v1/chat/completions"
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert request["messages"] == [{"role": "user", "content": "Hello"}]
        assert request["stream"]
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        for delta in [{"reasoning_content": "Thinking"}, {"content": "Hello"}, {"content": " there"}]:
            self.wfile.write(b'data: {"choices":[{"delta":' + json.dumps(delta).encode() + b'}]}\n\n')
        self.wfile.write(b'data: {"usage":{"prompt_tokens_details":{"cached_tokens":2}}}\n\ndata: [DONE]\n\n')


if __name__ == "__main__":
    desktop = Path(__file__).resolve().parents[1]
    runtime = Path(sys.argv[1]).resolve() / "Contents/Resources/runtime"
    with tempfile.TemporaryDirectory() as tmp, ThreadingHTTPServer(("127.0.0.1", 0), Engine) as server:
        binary = Path(tmp) / "Smoke"
        sources = [p for p in desktop.glob("*.swift") if p.name != "SparrowApp.swift"]
        subprocess.run(["xcrun", "swiftc", "-parse-as-library", "-target", "arm64-apple-macosx26.4",
                        *sources, *desktop.glob("Views/*.swift"), desktop / "Tests/Smoke.swift",
                        "-o", binary], check=True)
        (Path(tmp) / "settings.json").write_text(json.dumps({
            "port": server.server_port, "auto_check_updates": False,
        }))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        subprocess.run([binary], cwd=runtime, env=dict(os.environ, SPARROW_DATA_DIR=tmp), check=True)
        server.shutdown()
