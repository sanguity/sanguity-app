"""python/main.py run as the app runs it, for test_host.py: in a process and folder of its own, by the same bridge.

Phone(home) starts it and speaks Dart's part. Run as a script, this file is that process: a stand-in for dart_bridge
(each call as serious_python 6.2.0's C code does it), then the file start in __main__, as the bridge runs it.
"""
import json, os, queue, subprocess, sys, threading, time
from base64 import b64decode, b64encode

PYTHON = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WAIT = 60   # seconds: longer than any of this takes, so a hang fails


class Phone:
    def __init__(self, home, first="", port=101, zone="UTC", parts=None):
        """first: Python the process runs before main.py. zone: the time zone the app says the phone has, or None. parts: the folders
        its Python is in, the app's own first, and no other package is found then (compiled.py). Else it's what's here."""
        mine, theirs = os.pipe()
        env = {k: v for k, v in os.environ.items() if not k.startswith("SANGUITY_") and k != "TZ"}
        env["PYTHONTZPATH"] = ""   # as on a phone: Python finds no time zones on it
        if zone is not None:
            env["TZ"] = zone
        self.home = home
        self.port, self.next_id, self.news, self.told = port, 0, queue.Queue(), []   # told: the news that came before answers
        self.people = {}   # the newest profile of each name (person)
        self.process = subprocess.Popen(
            [sys.executable, *(["-S"] if parts else []), os.path.abspath(__file__), str(theirs), first], pass_fds=[theirs],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding="utf-8",
            env={**env, "SANGUITY_APP_PORT": str(port), "SANGUITY_APP_HOME": home, "PYTHONPATH": os.pathsep.join(parts or [PYTHON])})
        os.close(theirs)
        self.out, self.err = [], []
        self.readers = [threading.Thread(target=self._read, args=a, daemon=True)
                        for a in ((self.process.stdout, self.out), (self.process.stderr, self.err))]
        self.readers.append(threading.Thread(target=self._hear, args=(mine,), daemon=True))
        for t in self.readers:
            t.start()

    def _read(self, pipe, lines):
        with pipe:
            for line in pipe:
                lines.append(line)

    def _hear(self, fd):
        from phone_host.frames import unpack
        with open(fd, encoding="utf-8") as f:
            for line in f:
                port, data = json.loads(line)
                self.news.put((port, *unpack(b64decode(data))))

    def hear(self, timeout=WAIT):
        """The next (port, head, body) Dart gets. queue.Empty after timeout seconds."""
        return self.news.get(timeout=timeout)

    def _tell(self, **what):
        self.process.stdin.write(json.dumps(what) + "\n")
        self.process.stdin.flush()

    def send(self, method, path, body=None, once=None):
        """A request, its body JSON or bytes as they are: its id. once: the same for the same one sent again."""
        from phone_host.frames import pack
        self.next_id += 1
        path, _, query = path.partition("?")
        head = {"id": self.next_id, "method": method, "path": path, "query": query, "type": "application/json",
                **({"once": once} if once else {})}
        raw = b"" if body is None else body if isinstance(body, bytes) else json.dumps(body).encode()
        self._tell(port=self.port, data=b64encode(pack(head, raw)).decode())
        return self.next_id

    def zone(self, name):
        """The app says the phone has another time zone now. It hears an event back."""
        head = json.dumps({"event": "zone", "name": name}).encode()   # not pack, which half a character stops; Dart's doesn't
        self._tell(port=self.port, data=b64encode(len(head).to_bytes(4, "big") + head).decode())

    def answer(self, id):
        """(status, the answer's JSON) to request id, which is the next to be answered. News before it goes to told."""
        port, head, said = self.hear()
        while "event" in head:
            self.told.append(head)
            port, head, said = self.hear()
        assert (port, head["id"], head["type"]) == (self.port, id, "application/json"), (port, head)
        return head["status"], json.loads(said)

    def ask(self, method, path, body=None, once=None):
        return self.answer(self.send(method, path, body, once))

    def answers(self, *ids):
        """The same of several requests at once, however they come: in the order of ids."""
        came = {}
        while len(came) < len(ids):
            port, head, said = self.hear()
            if "event" in head:
                self.told.append(head)
            else:
                assert port == self.port and head["id"] in ids, head
                came[head["id"]] = head["status"], json.loads(said)
        return [came[i] for i in ids]

    def person(self, name):
        """A new profile of that name: its id. The engine has one of a name only, so an earlier one gets another."""
        if before := self.people.get(name):
            status, said = self.ask("PUT", f"/api/profiles/{before}/phone/profile", {"key": "name", "value": f"{name} {before}"})
            assert status == 200, (status, said)
        status, said = self.ask("POST", "/api/profiles", {"name": name})
        assert status == 200, (status, said)
        self.people[name] = said["id"]
        return said["id"]

    def leave(self, *files):
        """The files the person picked, bytes, left where the engine takes them from: what's sent next takes them all."""
        folder = os.path.join(self.home, "sanguity", "tmp", "adding")
        os.makedirs(folder)
        for n, raw in enumerate(files):
            with open(os.path.join(folder, str(n)), "wb") as f:
                f.write(raw)

    def add(self, pid, files):
        """files ({name: bytes}) added as one import: the way to its job."""
        self.leave(*files.values())
        status, said = self.ask("POST", f"/api/profiles/{pid}/phone/add", {"names": list(files)})
        assert status == 202, (status, said)
        return f"/api/profiles/{pid}/jobs/{said['id']}"

    def settled(self, job, seconds=WAIT):
        """The import's review, once it isn't being read or saved."""
        until = time.monotonic() + seconds
        while time.monotonic() < until:
            status, said = self.ask("GET", f"{job}/review")
            assert status == 200, (status, said)
            if said["state"] not in ("reading", "saving"):
                return said
            time.sleep(0.05)
        raise AssertionError(f"still {said['state']} after {seconds} s")

    def save(self, job, review):
        """The import added as this review of it said, once it's saved."""
        status, said = self.ask("POST", f"{job}/add", {"mark": review.get("mark")})   # an older engine's review has none
        assert status == 200, (status, said)
        return self.settled(job)

    def open(self, *keys):
        """The app hands these keys, bytes, over: (status, answer)."""
        return self.ask("POST", "/host/open", {"keys": [b64encode(k).decode() for k in keys]})

    def reopen(self, port):
        """The screen closed and opened again with the process kept: a new Dart, on a new port."""
        self.port = port
        self._tell(session={"engine": port})

    def kill(self):
        """As a phone ends an app: at once, with no warning."""
        self.process.kill()
        self.end()

    def end(self):
        """Wait for its end, however it comes: its exit code."""
        code = self.process.wait(WAIT)
        for t in self.readers:
            t.join(WAIT)
        self.process.stdin.close()
        return code


def bridge(out):
    """The module dart_bridge, its ports' other side being Phone: out is the pipe to it."""
    import traceback, types
    handlers, sessions, alive, lock = {}, [], {int(os.environ["SANGUITY_APP_PORT"])}, threading.Lock()

    def set_enqueue_handler_func(port, handler):
        handlers.pop(port, None)
        if handler is not None:
            handlers[port] = handler

    def send_bytes(port, data):
        if type(data) is not bytes:
            raise TypeError("a bytes-like object is required")
        if port not in alive:
            raise RuntimeError("Dart_PostCObject_DL failed")
        with lock:
            out.write(json.dumps([port, b64encode(data).decode()]) + "\n")
            out.flush()
        return True

    def call(handler, arg):
        try:
            handler(arg)
        except BaseException:   # noqa: B036  (PyErr_Print)
            traceback.print_exc()

    def dart():   # Dart's thread
        for line in sys.stdin:
            m = json.loads(line)
            if "session" in m:
                alive.clear()
                alive.update(m["session"].values())
                for handler in reversed(sessions):
                    call(handler, dict(m["session"]))
            elif m["port"] in handlers:
                call(handlers[m["port"]], b64decode(m["data"]))
            else:
                print("no handler for the port", file=sys.stderr)
    threading.Thread(target=dart, daemon=True).start()
    module = types.ModuleType("dart_bridge")
    module.set_enqueue_handler_func, module.send_bytes = set_enqueue_handler_func, send_bytes
    module.add_session_restart_handler = sessions.append
    return module


if __name__ == "__main__":
    sys.path.remove(os.path.dirname(os.path.abspath(__file__)))
    sys.modules["dart_bridge"] = bridge(open(int(sys.argv[1]), "w", encoding="utf-8"))
    exec(sys.argv[2], {"__name__": "first"})
    with open(os.path.join(os.environ["PYTHONPATH"].split(os.pathsep)[0], "start"), encoding="utf-8") as f:
        source = f.read()
    exec(compile(source, "start", "exec"), {"__name__": "__main__"})
