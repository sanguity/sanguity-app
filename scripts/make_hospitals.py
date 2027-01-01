#!/usr/bin/env python3
"""Makes assets/hospitals.Z, the hospitals a person can look for (lib/hospitals.dart), from Epic's public list. Renewed with each release:
    curl -fo brands.json https://open.epic.com/Endpoints/Brands        # about 100 MB, a FHIR Bundle
    python3 -I scripts/make_hospitals.py brands.json
Nothing here uses the network, and the same list gives the same bytes. What's made is committed.

It's lines of text, packed as .gz is. Not called so, as Android's build may unpack a .gz by itself (Flutter has its NOTICES.Z for that):
    hospitals <tab> 2 <tab> how many servers <tab> how many organisations <tab> how many places
    a server's address, each once
    an organisation <tab> which server, from 0 <tab> how many places        by name; one at two servers is there twice
    site <tab> city <tab> state                                             right after it its places, first its own, with no site's name"""
import collections, gzip, json, os, re, sys, unicodedata, zlib

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "hospitals.Z")
PLACES, SERVERS = 90_000, 700   # fewer than these, and it was half a download
LONGEST = 200
# A name with letters at its end, so no numbers that stand for a machine, and a path with nothing in it that could be read in two ways
ADDRESS = re.compile(r"(?i:https)://((?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,})(?::443)?"
                     r"((?:/(?!\.\.?(?:/|\Z))[A-Za-z0-9._~-]+)*)/?")
# Names that are only a home's or a company's own, names that lead to whatever number is in them, and letters written in another way
NOWHERE = re.compile(r"(?:.*\.)?(?:(?:local|localdomain|internal|intranet|private|localhost|lan|corp|home|test|example|invalid|arpa)"
                     r"|(?:nip|sslip|xip)\.io|(?:localtest|lvh|traefik)\.me)|(?:.*\.)?xn--.*")


def server(address):
    """An address as it's kept, or None where it's refused."""
    if isinstance(address, str) and (found := ADDRESS.fullmatch(address)) and not NOWHERE.fullmatch(host := found[1].lower()):
        return f"https://{host}{found[2]}"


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
    """The places, (site, city, state), of each organisation, (name, server); and how much there is that wasn't taken."""
    resources = [entry["resource"] for entry in bundle["entry"]]
    endpoints = {it["id"]: server(it.get("address")) for it in resources if it["resourceType"] == "Endpoint" and it.get("status") == "active"}
    organisations = {it["id"]: it for it in resources if it["resourceType"] == "Organization"}

    def last(reference):
        return reference.get("reference", "").split("/")[-1].removeprefix("urn:uuid:")

    def above(one):
        """It, what it's part of, and so on."""
        for _ in range(8):
            if one is None:
                return
            yield one
            one = organisations.get(last(one.get("partOf", {})))

    found, lost = [], 0
    for one in organisations.values():
        line = list(above(one))
        # Its own, or those of what it's part of. One whose own can't be used has none: another's may not be right for it
        own = next((it["endpoint"] for it in line if it.get("endpoint")), [])
        servers = {endpoints.get(last(it)) for it in own} - {None}
        if not servers:
            lost += 1
            continue
        name, top = clean(one.get("name")), clean(line[-1].get("name"))
        if name and top and one.get("active", True):
            for address in one.get("address") or [{}]:
                found += [(top, it, name if len(line) > 1 else "", clean(address.get("city")), clean(address.get("state")).upper()) for it in servers]
    town, places = towns({row[3:] for row in found}), collections.defaultdict(set)
    for top, it, site, city, state in found:
        places[top, it].add((site, town(city, state), state))
    for its in places.values():
        if all(site for site, _, _ in its):
            its.add(("", "", ""))
    return places, {"No way to a server": lost, "Addresses refused": sum(it is None for it in endpoints.values())}


def servers_of(path):
    """Those of a list that was made before, of any version, or None."""
    try:
        with open(path, "rb") as f:
            lines = gzip.decompress(f.read()).decode().split("\n")
        return set(lines[1:1 + int(lines[0].split("\t")[2])])
    except (OSError, EOFError, ValueError, IndexError, zlib.error):
        return None


def main(given, out=OUT, least_places=PLACES, least_servers=SERVERS):
    with open(given, encoding="utf-8") as f:
        found, left = read(json.load(f))
    servers = {it: n for n, it in enumerate(sorted({it for _, it in found}))}
    places = sum(map(len, found.values()))
    for what, count in {"Organisations": len(found), "Places": places, "Servers": len(servers), **left}.items():
        print(f"{what}: {count}")
    if (before := servers_of(out)) is None:
        print("No list there to compare with")
    else:
        for what, which in (("New servers", servers.keys() - before), ("Servers gone", before - servers.keys())):
            print(f"{what}: {len(which)}", *(f"  {it}" for it in sorted(which)), sep="\n")
    if places < least_places or len(servers) < least_servers:
        sys.exit(f"Fewer than {least_places} places or {least_servers} servers: that isn't the whole list, and nothing was written")
    lines = [f"hospitals\t2\t{len(servers)}\t{len(found)}\t{places}", *servers]
    for name, it in sorted(found, key=lambda one: (reading(one[0]), one)):
        its = sorted(found[name, it], key=lambda place: (place[0] != "", reading(place[0]), place))
        lines += [f"{name}\t{servers[it]}\t{len(its)}", *map("\t".join, its)]
    text = "".join(line + "\n" for line in lines).encode()
    data = gzip.compress(text, 9, mtime=0)
    data = data[:9] + b"\xff" + data[10:]   # the system it was made on: not every Python writes the same
    with open(out, "wb") as f:
        f.write(data)
    print(f"{out}: {len(data)} bytes, {len(text)} unpacked")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: python3 -I scripts/make_hospitals.py <downloaded file>")
    main(sys.argv[1])
