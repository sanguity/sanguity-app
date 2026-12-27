"""A throwaway: how long each step of a start takes, for the timing app only. Numbers and names of steps and modules, nothing of anyone's."""
import os, sys, time

marks, facts, _load, _cost, _inner = [], [], None, {}, [0.0]


def mark(what, note=""):
    marks.append([what + (f" [{note}]" if note else ""), int(time.time() * 1000)])


def speed():
    """How fast this thread is now: the time a fixed piece of work takes."""
    t = time.perf_counter()
    n = 0
    for i in range(300_000):
        n += i & 7
    return f"{(time.perf_counter() - t) * 1000:.0f} ms"


def where():
    said = []
    for name in ("/proc/self/cpuset", "/proc/self/cgroup"):
        try:
            with open(name) as f:
                said.append(f.read().strip().replace("\n", " ")[:80])
        except OSError as e:
            said.append(type(e).__name__)
    try:
        said.append(f"cores {sorted(os.sched_getaffinity(0))}")
        with open("/proc/thread-self/stat") as f:
            said.append(f"on core {f.read().rsplit(')', 1)[1].split()[36]}")
        said.append(f"nice {os.getpriority(os.PRIO_PROCESS, 0)}")
    except (OSError, AttributeError) as e:
        said.append(type(e).__name__)
    return ", ".join(said)


def watch_imports():
    import importlib._bootstrap as b
    global _load
    _load = b._load_unlocked

    def load(spec):
        t, _ = time.perf_counter(), _inner.append(0.0)
        try:
            return _load(spec)
        finally:
            whole = time.perf_counter() - t
            _cost[spec.name] = whole - _inner.pop()
            _inner[-1] += whole
    b._load_unlocked = load


def imports_done():
    import importlib._bootstrap as b
    b._load_unlocked = _load
    facts.append(f"{len(_cost)} modules in {sum(_cost.values()):.2f} s; slowest: " + ", ".join(
        f"{name} {s * 1000:.0f}" for name, s in sorted(_cost.items(), key=lambda x: -x[1])[:14]))


def news():
    """What came since the last time, for the app."""
    said = {"event": "times", "marks": marks[:], "facts": facts[:]}
    marks.clear(), facts.clear()
    return said
