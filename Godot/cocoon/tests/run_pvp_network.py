"""Run a real ENet server and two or four Godot clients on loopback."""

import argparse
import concurrent.futures
import heapq
import itertools
from pathlib import Path
import random
import select
import socket
import subprocess
import sys
import threading
import time


PROJECT = Path(__file__).resolve().parents[1]


def udp_port():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


class DatagramRelay:
    def __init__(self, server_port, delay_ms, loss, seed):
        self.server = ("127.0.0.1", server_port)
        self.delay = delay_ms / 1000
        self.loss = loss
        self.random = random.Random(seed)
        self.socket = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.socket.bind(("127.0.0.1", 0))
        self.port = self.socket.getsockname()[1]
        self.stopped = threading.Event()
        self.thread = threading.Thread(target=self.forward, daemon=True)
        self.thread.start()

    def forward(self):
        pending = []
        order = itertools.count()
        client = None
        while not self.stopped.is_set():
            now = time.monotonic()
            while pending and pending[0][0] <= now:
                _, _, data, target = heapq.heappop(pending)
                self.socket.sendto(data, target)

            timeout = min(0.02, max(0.0, pending[0][0] - now)) if pending else 0.02
            if not select.select([self.socket], [], [], timeout)[0]:
                continue
            try:
                data, source = self.socket.recvfrom(65535)
            except ConnectionResetError:
                # Windows reports ICMP port-unreachable here while a client reconnects.
                continue
            if source != self.server:
                client = source
            target = client if source == self.server else self.server
            if target is not None and self.random.random() >= self.loss:
                delay = self.delay * self.random.uniform(0.85, 1.15)
                heapq.heappush(pending, (time.monotonic() + delay, next(order), data, target))

    def close(self):
        self.stopped.set()
        self.thread.join()
        self.socket.close()


def run(godot, mode, delay_ms, loss, listen):
    server_port = udp_port()
    clients = (2 if mode == 0 else 4) - int(listen)
    relays = []
    workers = []
    try:
        ports = [server_port] * clients
        if delay_ms or loss:
            relays = [DatagramRelay(server_port, delay_ms, loss, i) for i in range(clients)]
            ports = [relay.port for relay in relays]

        host_role = "listen" if listen else "server"
        for role, port in [(host_role, server_port), *(("client", p) for p in ports)]:
            args = [
                godot, "--headless", "--max-fps", "90", "--path", str(PROJECT),
                "res://tests/pvp_network.tscn", "--", role, str(port), str(mode), str(delay_ms),
            ]
            workers.append(subprocess.Popen(
                args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                encoding="utf-8", errors="replace",
            ))
            if role == host_role:
                time.sleep(0.6)

        with concurrent.futures.ThreadPoolExecutor(max_workers=len(workers)) as pool:
            logs = list(pool.map(lambda worker: worker.communicate(timeout=74)[0], workers))
        passed = True
        for index, (worker, log) in enumerate(zip(workers, logs)):
            role = "server" if index == 0 else f"client {index}"
            print(f"--- {role} ---\n{log}", end="")
            passed &= worker.returncode == 0 and "[pvp_network] PASS" in log
            passed &= "SCRIPT ERROR:" not in log and "ERROR:" not in log
        return passed
    finally:
        for worker in workers:
            if worker.poll() is None:
                worker.kill()
                worker.communicate()
        for relay in relays:
            relay.close()


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--godot", required=True, help="path to Godot 4.7 console executable")
    cli.add_argument("--mode", choices=["1v1", "2v2"], required=True)
    cli.add_argument("--delay-ms", type=float, default=0, help="one-way relay delay")
    cli.add_argument("--loss", type=float, default=0, help="datagram drop probability (0–1)")
    cli.add_argument("--listen", action="store_true", help="give the server a local player")
    options = cli.parse_args()
    if options.delay_ms < 0 or not 0 <= options.loss < 1:
        cli.error("delay must be nonnegative and loss must be in [0, 1)")
    godot = str(Path(options.godot).resolve())
    return 0 if run(godot, int(options.mode == "2v2"), options.delay_ms, options.loss, options.listen) else 1


if __name__ == "__main__":
    raise SystemExit(main())
