#!/usr/bin/env python3
"""Makes assets/hospitals.Z, the hospitals a person can look for (lib/hospitals.dart), from Epic's public list. Renewed with each release:
    curl -fo brands.json https://open.epic.com/Endpoints/Brands        # about 100 MB, a FHIR Bundle
    python3 -I scripts/make_hospitals.py brands.json
Nothing here uses the network, and the same list gives the same bytes. What's made is committed.

It's lines of text, packed as .gz is. Not called so, as Android's build may unpack a .gz by itself (Flutter has its NOTICES.Z for that):
    hospitals <tab> 1 <tab> how many servers <tab> how many rows
    a server's address, each once
    name <tab> city <tab> state <tab> which server, from 0          the top organisations before their sites, each by name"""
import collections, gzip, json, os, re, sys, unicodedata

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "hospitals.Z")
ROWS, SERVERS = 90_000, 700   # fewer than these, and it was half a download
LONGEST = 200
# A name with letters at its end, so no numbers that stand for a machine, and a path with nothing in it that could be read in two ways
ADDRESS = re.compile(r"(?i:https)://((?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,})(?::443)?((?:/(?!\.\.?(?:/|\Z))[A-Za-z0-9._~-]+)*)/?")


def server(address):
    """An address as it's kept, or None where it's refused."""
    if isinstance(address, str) and (found := ADDRESS.fullmatch(address)):
        return f"https://{found[1].lower()}{found[2]}"


def clean(text):
    """In one line, without the marks that turn the direction of a text or aren't seen."""
    kinds = [(c, unicodedata.category(c)) for c in text or ""]
    seen = "".join(" " if kind in ("Cc", "Zl", "Zp") else c for c, kind in kinds if kind not in ("Cf", "Cs", "Co", "Cn"))
    return " ".join(unicodedata.normalize("NFC", seen).split())[:LONGEST].rstrip()


def reading(text):
    """What a text is put in order by."""
    plain = "".join(c for c in unicodedata.normalize("NFD", text.casefold()) if c not in "'’" and not unicodedata.combining(c))
    return " ".join(re.findall(r"\w+", plain))


def towns(places):
    """How a town in capitals is written: as most others write it, or with one capital to a word."""
    ways = collections.defaultdict(collections.Counter)
    for city, state in places:
        if city not in (city.upper(), city.lower()):
            ways[city.casefold(), state][city] += 1
    best = {key: min(seen, key=lambda way: (-seen[way], way)) for key, seen in ways.items()}
    return lambda city, state: best.get((city.casefold(), state)) or re.sub(r"[^\W\d_]+(?:['’][^\W\d_]+)*", lambda word: word[0].capitalize(), city)


def read(bundle):
    """Its rows, (name, city, state, server), with whether each is a top organisation; and what it has that wasn't taken."""
    resources = [entry["resource"] for entry in bundle["entry"]]
    endpoints = {it["id"]: server(it.get("address")) for it in resources if it["resourceType"] == "Endpoint" and it.get("status") == "active"}
    organisations = {it["id"]: it for it in resources if it["resourceType"] == "Organization"}

    def last(reference):
        return reference.get("reference", "").split("/")[-1].removeprefix("urn:uuid:")

    def servers(one):
        """Its own, or those of what it's part of. One whose own can't be used has none: another's may not be right for it."""
        for _ in range(8):
            if own := one.get("endpoint"):
                return {endpoints.get(last(it)) for it in own} - {None}
            one = organisations.get(last(one.get("partOf", {})), {})
        return set()

    found, lost = [], 0
    for one in organisations.values():
        name, its = clean(one.get("name")), servers(one)
        if not its:
            lost += 1
        elif name and one.get("active", True):
            for address in one.get("address") or [{}]:
                found += [(name, clean(address.get("city")), clean(address.get("state")).upper(), it, "partOf" not in one) for it in its]
    town, rows = towns({row[1:3] for row in found}), {}
    for name, city, state, it, top in found:
        row = name, town(city, state), state, it
        rows[row] = rows.get(row, False) or top
    return rows, {"No way to a server": lost, "Addresses refused": sum(it is None for it in endpoints.values())}


def main(given, out=OUT, least_rows=ROWS, least_servers=SERVERS):
    with open(given, encoding="utf-8") as f:
        rows, left = read(json.load(f))
    servers = {it: n for n, it in enumerate(sorted({row[3] for row in rows}))}
    for what, count in {"Rows": len(rows), "Top organisations": sum(rows.values()), "Servers": len(servers), **left}.items():
        print(f"{what}: {count}")
    if len(rows) < least_rows or len(servers) < least_servers:
        sys.exit(f"Fewer than {least_rows} rows or {least_servers} servers: that isn't the whole list, and nothing was written")
    order = sorted(rows, key=lambda row: (not rows[row], reading(row[0]), row))
    lines = [f"hospitals\t1\t{len(servers)}\t{len(rows)}", *servers, *(f"{name}\t{city}\t{state}\t{servers[it]}" for name, city, state, it in order)]
    text = "".join(line + "\n" for line in lines).encode()
    data = gzip.compress(text, 9, mtime=0)
    with open(out, "wb") as f:
        f.write(data)
    print(f"{out}: {len(data)} bytes, {len(text)} unpacked")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: python3 -I scripts/make_hospitals.py <downloaded file>")
    main(sys.argv[1])
