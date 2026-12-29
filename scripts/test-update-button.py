#!/usr/bin/env python3
"""Presses Update in a running copy of the app people download, as a paired phone does. It must only open the download page.
For throwaway Macs only. Usage: test-update-button.py <pairing PIN>"""
import base64, json, os, pathlib, socket, struct, sys, time, urllib.request

checkout, log = pathlib.Path.home() / "macdeck", pathlib.Path("/tmp/macdeck-update.log")
assert os.environ.get("GITHUB_ACTIONS") == "true", "This is only for GitHub's test Macs."
assert not checkout.exists() and not log.exists(), "This Mac has updated MacDeck before."

pair = urllib.request.Request("http://127.0.0.1:9455/api/pair", json.dumps({"pin": sys.argv[1], "deviceName": "Test"}).encode(),
                              {"Content-Type": "application/json"})
token = json.load(urllib.request.urlopen(pair, timeout=10))["token"]

link = socket.create_connection(("127.0.0.1", 9455), 10)
link.sendall((f"GET /ws?token={token} HTTP/1.1\r\nHost: 127.0.0.1:9455\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
              f"Sec-WebSocket-Key: {base64.b64encode(os.urandom(16)).decode()}\r\nSec-WebSocket-Version: 13\r\n\r\n").encode())
stream = link.makefile("rb")
assert b"101" in stream.readline(), "The live connection was refused."
while stream.readline().strip(): pass

message, mask = json.dumps({"t": "sys.update"}).encode(), os.urandom(4)
link.sendall(bytes([0x81, 0x80 | len(message)]) + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(message)))

deadline = time.time() + 20
while time.time() < deadline:
    kind, size = stream.read(2)
    size &= 127
    if size == 126: size = struct.unpack(">H", stream.read(2))[0]
    elif size == 127: size = struct.unpack(">Q", stream.read(8))[0]
    body = stream.read(size)
    if kind & 15 != 1: continue
    news = json.loads(body)
    if news.get("t") == "toast" and "download page" in news.get("message", ""): break
else:
    sys.exit("MacDeck didn't say that it opened the download page.")
time.sleep(5)
assert not checkout.exists() and not log.exists(), "Update started building a copy of its own."
print("::notice::Update opened the download page and installed nothing")
