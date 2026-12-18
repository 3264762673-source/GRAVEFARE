"""Loopback Storage protocol fixture; no deployed service or user credential."""

from copy import deepcopy
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import re
import shlex
import threading
import time
from urllib.parse import parse_qs, unquote, urlsplit

STORE_PATH = re.compile(r"/stores/([^/]+)/entries")
# The lookup the SDK calls in resolve_write(): GET .../entries/operations/<op>/attempts/<attempt>?key=<key>
RECEIPT_PATH = re.compile(r"/entries/operations/([^/]+)/attempts/([^/?]+)$")


class StorageFixture:
    # The Store WorldPersistence uses by default (`WorldPersistence.store_name`).
    PLAYER_STORE = "session_players"

    def __init__(self, directory: Path):
        # Records and receipts are keyed by (store, key): the same key in two Stores is two records.
        self.records = {}
        self.receipts = {}
        self.lock = threading.Lock()
        self.writes = {}
        # (monotonic time, store, key) of every write request, committed or not,
        # including conflicts and repeated deliveries of one attempt.
        self.requests = []
        # Opt-in lost reply (see drop_next_write_reply). Default: every reply is delivered.
        self.drop_armed = None
        self.dropping = set()
        self.dropped = 0
        self.receipt_queries = 0
        fixture = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def respond(self, status, data, error=None):
                body = json.dumps({"ok": error is None, "data": data} if error is None else {"ok": False, "error": error}).encode()
                self.send_response(status)
                self.send_header("X-GameWave-Storage-Protocol", "storage.v1")
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def address(self):
                parts = urlsplit(self.path)
                return unquote(STORE_PATH.search(parts.path).group(1)), parse_qs(parts.query)["key"][0]

            def do_GET(self):
                address = self.address()
                lookup = RECEIPT_PATH.search(urlsplit(self.path).path)
                if lookup:
                    operation, attempt = unquote(lookup.group(1)), unquote(lookup.group(2))
                    with fixture.lock:
                        fixture.receipt_queries += 1
                        receipt = deepcopy(fixture.receipts.get((address, operation, attempt)))
                    if receipt is None:
                        receipt = {"status": "unknown", "operation_id": operation, "attempt_id": attempt}
                    elif receipt["status"] == "conflict":
                        receipt["error_code"] = "CONFLICT"
                    self.respond(200, receipt)
                    return
                with fixture.lock:
                    record = deepcopy(fixture.records.get(address, fixture.empty()))
                self.respond(200, record)

            def do_POST(self):
                request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                address = self.address()
                identity = (address, request["operation_id"], request["attempt_id"])
                with fixture.lock:
                    fixture.requests.append((time.monotonic(), address[0], address[1]))
                    current = fixture.records.get(address, fixture.empty())
                    receipt = fixture.receipts.get(identity)
                    if receipt is None and fixture.drop_armed in (address[0], address, True):
                        # Commit this write, then lose every reply to this attempt.
                        fixture.drop_armed = None
                        fixture.dropping.add(identity)
                    if receipt is None:
                        conflict = request["expected_revision"] != current["revision"]
                        if not conflict:
                            fixture.writes[address[0]] = fixture.writes.get(address[0], 0) + 1
                            current = {"found": True, "deleted": False, "revision": str(int(current["revision"]) + 1), "value": request["value"]}
                            fixture.records[address] = current
                        receipt = {"status": "conflict" if conflict else "committed", "operation_id": request["operation_id"], "attempt_id": request["attempt_id"], "record": deepcopy(current)}
                        fixture.receipts[identity] = receipt
                    receipt = deepcopy(receipt)
                    drop = identity in fixture.dropping
                    if drop:
                        fixture.dropped += 1
                if drop:
                    # The write stays committed; the connection closes without a reply.
                    self.close_connection = True
                    return
                if receipt["status"] == "conflict":
                    self.respond(409, {}, {"code": "CONFLICT", "message": "CAS conflict", "details": {"receipt": receipt}})
                else:
                    self.respond(200, receipt)

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_port}"
        self.cli = directory / "fixture-cli"
        credentials = json.dumps({"source": self.url, "access_token": "loopback-fixture-only", "expires_at": (datetime.now(timezone.utc) + timedelta(hours=1)).isoformat()})
        self.cli.write_text("#!/bin/sh\nprintf '%s\\n' " + shlex.quote(credentials) + "\n")
        self.cli.chmod(0o700)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    @staticmethod
    def empty():
        return {"found": False, "deleted": False, "revision": "0", "value": None}

    def seed(self, key, visits, position, store=PLAYER_STORE):
        with self.lock:
            self.records[(store, key)] = {"found": True, "deleted": False, "revision": "1", "value": {"version": 1, "visits": visits, "position": {"x": position[0], "y": position[1]}}}

    def value(self, key, store=PLAYER_STORE):
        with self.lock:
            return deepcopy(self.records.get((store, key), self.empty())["value"])

    def close(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()

    def drop_next_write_reply(self, store=True):
        """Opt-in: commit the next compare-exchange write (to `store`, to one `(store, key)` record,
        or to any Store with True),
        then drop every reply to that attempt, including the SDK's transport retries, so the game
        sees OUTCOME_UNKNOWN. resolve_write() still finds the committed receipt; stop_dropping()
        lets later deliveries of the same attempt succeed."""
        with self.lock:
            self.drop_armed = store

    def stop_dropping(self):
        with self.lock:
            self.drop_armed = None
            self.dropping.clear()

    def server_writes(self, store=None):
        """Committed writes to one Store, or to all Stores when `store` is None."""
        with self.lock:
            return sum(self.writes.values()) if store is None else self.writes.get(store, 0)

    def write_requests(self):
        """Monotonic times of every write request per key across all Stores, including
        uncommitted attempts. Player keys are `user_<account>`, so a key is one account."""
        with self.lock:
            times = {}
            for moment, _, key in self.requests:
                times.setdefault(key, []).append(moment)
            return times
