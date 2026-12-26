#!/usr/bin/env python3
"""Optional: run the enemies' brains on a computer in the same Wi-Fi as the headset.

    pip install numpy
    python3 brain/server.py

Start it before or during the game: the headset finds it by itself. Edit custom.py while you
play and the enemies change their behaviour at once. Without this program the same network
runs inside the headset."""
import importlib
import json
import os
import socket
import sys
import traceback

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import custom                      # noqa: E402
from model import Brains           # noqa: E402

PORT = 47777


def main():
    brains = Brains()
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("0.0.0.0", PORT))
    memories = {}
    stamp = os.path.getmtime(custom.__file__)
    print(f"Мозг NPC ждёт шлем на UDP-порту {PORT}. Ctrl+C — выход.", flush=True)
    while True:
        data, addr = sock.recvfrom(65535)
        if data == b"MYASO_DISCOVER":
            sock.sendto(b"MYASO_HERE", addr)
            print("шлем подключился:", addr[0], flush=True)
            continue
        try:
            message = json.loads(data)
        except ValueError:
            continue
        if os.path.getmtime(custom.__file__) != stamp:
            stamp = os.path.getmtime(custom.__file__)
            try:
                importlib.reload(custom)
                print("custom.py перечитан", flush=True)
            except Exception:
                traceback.print_exc()
        if len(memories) > 500:
            memories.clear()
        acts = []
        for npc_id, name, obs in message.get("obs", []):
            action = [float(v) for v in brains.think(name, obs)]
            phrase = None
            try:
                phrase = custom.react(npc_id, name, obs, action, memories.setdefault(npc_id, {}))
            except Exception:
                traceback.print_exc()
            acts.append([npc_id, [round(v, 3) for v in action], phrase or ""])
        sock.sendto(json.dumps({"act": acts}, ensure_ascii=False).encode(), addr)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
