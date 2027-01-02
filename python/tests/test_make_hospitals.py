"""What scripts/make_hospitals.py takes from Epic's list, and what it refuses, with a small made-up one."""
import contextlib, gzip, io, json, os, sys, tempfile, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))

import make_hospitals   # noqa: E402

SERVER = "https://fhir.example.org/PRD/api/FHIR/R4"


def endpoint(name, address=SERVER, **more):
    return {"resourceType": "Endpoint", "id": name, "status": "active", "address": address, **more}


def place(name, called, *towns, at=None, of=None, **more):
    """An organisation: with its own server, or part of another."""
    made = {"resourceType": "Organization", "id": name, "active": True, "name": called,
            "address": [{"city": city, "state": state} for city, state in towns], **more}
    if at:
        made["endpoint"] = [{"reference": f"urn:uuid:{at}"}]
    if of:
        made["partOf"] = {"reference": f"urn:uuid:{of}"}
    return made


class Hospitals(unittest.TestCase):
    def setUp(self):
        self.folder = self.enterContext(tempfile.TemporaryDirectory())
        self.out, self.text = (os.path.join(self.folder, name) for name in ("hospitals.Z", "hospitals.txt"))

    def make(self, *resources, places=1, servers=1, silent=()):
        """What was said, and the lines of the file."""
        given = os.path.join(self.folder, "brands.json")
        with open(given, "w", encoding="utf-8") as f:
            json.dump({"resourceType": "Bundle", "entry": [{"resource": it} for it in resources]}, f)
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            make_hospitals.main(given, silent, self.out, self.text, places, servers)
        with open(self.out, "rb") as f:
            lines = gzip.decompress(f.read()).decode().split("\n")
        self.assertEqual(lines.pop(), "")
        return said.getvalue(), lines

    def organisations(self, *resources):
        """Of each: name, server, and its places as (site, city, state). Its own places have no site."""
        lines = self.make(*resources)[1]
        what, version, servers, organisations, places = lines[0].split("\t")
        first = 1 + int(servers)
        self.assertEqual([what, version, len(lines)], ["hospitals", "2", first + int(organisations) + int(places)])
        addresses, made, rest = lines[1:first], [], lines[first:]
        while rest:
            name, server, count = rest[0].split("\t")
            made.append((name, addresses[int(server)], [tuple(it.split("\t")) for it in rest[1:1 + int(count)]]))
            rest = rest[1 + int(count):]
        self.assertEqual([len(made), sum(len(it[2]) for it in made)], [int(organisations), int(places)])
        return made

    def test_a_site_belongs_to_the_organisation_at_the_top(self):
        self.assertEqual(self.organisations(endpoint("e"), place("site", "A Clinic", ("Omaha", "NE"), of="middle"), place("middle", "B Group", of="top"),
                                            place("top", "Made Up Health", ("", "NE"), ("", "IA"), at="e")),
                         [("Made Up Health", SERVER, [("", "", "IA"), ("", "", "NE"), ("A Clinic", "Omaha", "NE"), ("B Group", "", "")])])

    def test_one_organisation_for_each_server(self):
        """The same name at one server is one. A part with a server of its own is there under the whole's name."""
        other = "https://other.example.org/R4"
        self.assertEqual(self.organisations(endpoint("e"), endpoint("f", other), place("a", "A", ("", "NE"), at="e"), place("b", "A", ("", "IA"), at="e"), place("c", "A", at="f"),
                                            place("d", "D", of="a"), place("g", "G", at="f", of="b"), place("h", "H", of="g")),
                         [("A", SERVER, [("", "", "IA"), ("", "", "NE"), ("D", "", "")]), ("A", other, [("", "", ""), ("G", "", ""), ("H", "", "")])])

    def test_no_way_to_a_server(self):
        said, lines = self.make(endpoint("e"), place("a", "A", at="e"), place("b", "B"), place("c", "C", at="gone", of="a"), place("d", "D", of="gone"),
                                place("x", "X", of="y"), place("y", "Y", of="x"))
        self.assertEqual(lines[2:], ["A\t0\t1", "\t\t"])
        self.assertIn("No way to a server: 5", said)

    def test_what_isnt_in_use_any_more(self):
        self.assertEqual(self.organisations(endpoint("e"), endpoint("off", "https://old.example.org/R4", status="off"), place("a", "A", at="e"),
                                            place("b", "B", at="off"), place("c", "C", at="e", active=False), place("d", "D", of="a", active=False)),
                         [("A", SERVER, [("", "", "")])])

    def test_each_server_once(self):
        """However its host's letters and its end are written. The path is left as it is."""
        for address in ("https://FHIR.Example.org/PRD/api/FHIR/R4/", "https://fhir.example.org:443/PRD/api/FHIR/R4", "HTTPS://fhir.example.org/PRD/api/FHIR/R4"):
            self.assertEqual([it[:2] for it in self.organisations(endpoint("e"), endpoint("f", address), place("a", "A", at="e"), place("b", "B", at="f"))],
                             [("A", SERVER), ("B", SERVER)])

    def test_an_address_that_is_refused(self):
        for address in ("http://fhir.example.org/R4", "https://me@fhir.example.org/R4", "https://me:word@fhir.example.org/R4", "https://@fhir.example.org/R4",
                        "https://fhir.example.org:8443/R4", "https://fhir.example.org/R4?a=b", "https://fhir.example.org/R4?", "https://fhir.example.org/R4#a",
                        "https://203.0.113.7/R4", "https://[2001:db8::1]/R4", "https://2130706433/R4", "https://127.1/R4", "https://0x7f.0.0.0x1/R4",
                        "https://localhost/R4", "https://fhir.example.org./R4", "https://fhir..example.org/R4", "https://-a.example.org/R4",
                        "https://fhir.exämple.org/R4", "https://fhir.example.org\\@other.org/R4", "https://fhir.example.org/a/../R4", "https://fhir.example.org/./R4",
                        "https://fhir.example.org/a//R4", "https://fhir.example.org/a%2fR4", "https://fhir.example.org/a\tb", "https://fhir.example.org/a\n",
                        " https://fhir.example.org/R4", "https:///R4", "https://server/R4", "https://a.local/R4", "https://a.internal/R4", "https://a.localhost/R4",
                        "https://a.LAN/R4", "https://a.corp/R4", "https://a.home/R4", "https://a.test/R4", "https://a.example/R4", "https://a.invalid/R4",
                        "https://10.0.0.1.nip.io/R4", "https://10-0-0-1.sslip.io/R4", "https://nip.io/R4", "https://a.localdomain/R4", "https://a.intranet/R4", "https://a.private/R4", "https://10-0-0-1.traefik.me/R4",
                         "https://xn--exmple-cua.org/R4", "https://a.XN--p1ai/R4", "fhir.example.org/R4", "", None, 7):
            with self.subTest(address=address):
                said, lines = self.make(endpoint("e"), endpoint("bad", address), place("a", "A", at="e"), place("b", "B", at="bad", of="a"))
                self.assertEqual(lines[1:], [SERVER, "A\t0\t1", "\t\t"])   # nor does B go to its parent's server instead
                self.assertIn("Addresses refused: 1", said)

    def test_a_host_that_only_looks_like_a_refused_one(self):
        for host in ("local.example.org", "homes.org", "snip.io", "axn--b.org"):
            self.assertEqual(self.organisations(endpoint("e", f"https://{host}"), place("a", "A", at="e"))[0][1], f"https://{host}")

    def test_names(self):
        for given, kept in (("  ST. MARY'S \r\n &  \"SONS\" ", "ST. MARY'S & \"SONS\""), ("a\u202eb\u2066c\u200fd\u200be\ufefff", "abcdef"), ("a\x00b\tc\x85d\u2028e", "a b c d e"),
                            ("a\ud800b", "ab"), ("Pen\u0303a", "Peña"), ("x" * 201, "x" * 200), ("\u202e" * 300 + "a", "a")):
            with self.subTest(given=given):
                self.assertEqual(self.organisations(endpoint("e"), place("a", given, at="e"), place("b", given, of="a")), [(kept, SERVER, [("", "", ""), (kept, "", "")])])
        for none in ("\u202e \n", None):
            self.assertEqual(self.organisations(endpoint("e"), place("a", "A", at="e"), place("b", none, at="e"), place("c", none, of="a"), place("d", "D", of="b")),
                             [("A", SERVER, [("", "", "")])])

    def test_towns(self):
        """One in capitals gets small letters, as others write it if somebody does; each once."""
        self.assertEqual(self.organisations(endpoint("e"), place("a", "A", ("MCALLEN", "TX"), ("mcallen", "tx"), ("O'FALLON", "IL"), ("WINSTON-SALEM", "NC"), at="e"),
                                            place("b", "B", ("McAllen", "TX"), of="a")),
                         [("A", SERVER, [("", "McAllen", "TX"), ("", "O'fallon", "IL"), ("", "Winston-Salem", "NC"), ("B", "McAllen", "TX")])])

    def test_the_order(self):
        """By name as a person reads it, and its own places before its sites."""
        made = self.organisations(endpoint("e"), place("t", "Zz", ("B", "NE"), at="e"), place("a", "beta", of="t"), place("b", "ÁLPHA", ("B", "NE"), ("A", "NE"), of="t"),
                                  place("c", "\"Alpine\"", of="t"), place("d", "able", at="e"))
        self.assertEqual([it[0] for it in made], ["able", "Zz"])
        self.assertEqual(made[1][2], [("", "B", "NE"), ("ÁLPHA", "A", "NE"), ("ÁLPHA", "B", "NE"), ("\"Alpine\"", "", ""), ("beta", "", "")])

    def test_which_servers_are_new_and_which_are_gone(self):
        a, b, c = (f"https://{name}.example.org" for name in "abc")
        there = [place("x", "X", at="e"), place("y", "Y", at="f")]
        self.assertIn("No list there to compare with", self.make(endpoint("e", a), endpoint("f", b), *there)[0])
        said = self.make(endpoint("e", b), endpoint("f", c), *there)[0]
        self.assertIn(f"New servers: 1\n  {c}\nServers gone: 1\n  {a}\n", said)
        self.assertIn("New servers: 0\nServers gone: 0\n", self.make(endpoint("e", b), endpoint("f", c), *there)[0])
        for damaged in (b"", b"other", gzip.compress(b"other")):
            with open(self.out, "wb") as f:
                f.write(damaged)
            self.assertIn("No list there to compare with", self.make(endpoint("e", a), *there[:1])[0])

    def test_the_same_bytes_each_time(self):
        given = [endpoint("e"), endpoint("f", "https://b.example.org/R4"), *(place(f"{n}", f"A {n % 7}", (f"B {n % 5}", "NE"), at="ef"[n % 2]) for n in range(50))]
        made = []
        for these in (given, given[::-1]):
            self.make(*these)
            with open(self.out, "rb") as f:
                made.append(f.read())
        self.assertEqual(made[0], made[1])
        self.assertEqual(made[0][:10], bytes([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 2, 255]))   # the last says which system: each Python has its own idea of it

    def test_the_same_as_text(self):
        """A line for each organisation at each server, with the towns and states it has itself."""
        other = "https://other.example.org/R4"
        self.make(endpoint("e"), endpoint("f", other), place("a", "A", ("OMAHA", "NE"), ("", "IA"), at="e"), place("b", "B", at="f"), place("c", "A", at="f"),
                  place("d", "D", ("Boston", "MA"), of="b"))
        with open(self.text, encoding="utf-8", newline="") as f:
            first, *lines = f.read().split("\n")
        self.assertEqual(lines, [f"A\tIA; Omaha, NE\t{SERVER}", f"A\t\t{other}", f"B\t\t{other}", ""])
        self.assertRegex(first, "^# 3 organisations, 5 places, [0-9a-f]{64}: ")

    def test_a_site_that_moves_is_seen_in_the_text(self):
        seen = set()
        for of in "ab":
            self.make(endpoint("e"), place("a", "A", at="e"), place("b", "B", at="e"), place("c", "C", ("Omaha", "NE"), of=of))
            with open(self.text, encoding="utf-8") as f:
                seen.add(f.read())
        self.assertEqual(len(seen), 2)

    def test_the_list_in_the_app_is_the_one_in_the_text(self):
        """Nobody can read what changes in the packed one, so the text says it, and has to be right: all that's in one is in the other."""
        with open(make_hospitals.OUT, "rb") as f:
            packed = make_hospitals.as_text(f.read()).split("\n")
        with open(make_hospitals.TEXT, encoding="utf-8", newline="") as f:
            text = f.read().split("\n")
        self.assertEqual(sorted(set(packed) - set(text)), [], "only in assets/hospitals.Z")
        self.assertEqual(sorted(set(text) - set(packed)), [], "only in scripts/hospitals.txt")
        self.assertEqual(packed, text)
        self.assertGreater(len(text), 1000)
        for line in text[1:-1]:
            name, where, server = line.split("\t")
            self.assertEqual((make_hospitals.clean(name), make_hospitals.clean(where), make_hospitals.server(server)), (name, where, server))

    def test_a_damaged_list_has_no_text(self):
        good = "hospitals\t2\t1\t1\t1\nhttps://a.example.org\nA\t0\t1\n\tOmaha\tNE\n"
        self.assertIn("A\tOmaha, NE\thttps://a.example.org\n", make_hospitals.as_text(gzip.compress(good.encode())))
        for old, new in (("2\t1\t1\t1", "2\t1\t1\t2"), ("2\t1\t1\t1", "2\t1\t2\t1"), ("A\t0\t1", "A\t0\t2"), ("A\t0", "A\t1"), ("A\t0", "A\t-1"), ("\tNE\n", "\tNE\nB\t0\t0\n"),
                         ("\tNE\n", "\tNE"), ("\t2\t", "\t3\t")):
            with self.subTest(new=new), self.assertRaises(ValueError):
                make_hospitals.as_text(gzip.compress(good.replace(old, new, 1).encode()))

    def test_machines_that_dont_answer(self):
        """What's there only is left out, and doesn't go to another server."""
        silent, other = "https://silent.example.org", "https://other.example.org"
        given = [endpoint("e", other), endpoint("f", f"{silent}/a"), endpoint("g", f"{silent}/b"), place("a", "A", at="e"), place("b", "B", at="f", of="a"), place("c", "C", at="g")]
        said, lines = self.make(*given, silent={"silent.example.org"})
        self.assertEqual(lines[1:], [other, "A\t0\t1", "\t\t"])
        self.assertIn("Servers that don't answer: 2\n", said)
        self.assertIn("Addresses refused: 0\n", said)
        self.assertIn("Servers that don't answer: 0\n", self.make(*given)[0])

    def test_the_machines_by_a_file(self):
        path = os.path.join(self.folder, "silent.txt")
        with open(path, "w", encoding="utf-8") as f:
            f.write("a.example.org\n\nB.example.org\n")
        self.assertEqual(make_hospitals.machines(path), {"a.example.org", "b.example.org"})
        with open(path, "w", encoding="utf-8") as f:
            f.write("https://a.example.org/R4\n")
        with self.assertRaises(SystemExit):
            make_hospitals.machines(path)

    def test_half_a_download(self):
        """Nothing is written, and what was there stays."""
        with open(self.out, "wb") as f:
            f.write(b"before")
        for least in ({"places": 3}, {"servers": 2}):
            with self.assertRaises(SystemExit) as stopped:
                self.make(endpoint("e"), place("a", "A", at="e"), place("b", "B", at="e"), **least)
            self.assertIn("nothing was written", str(stopped.exception))
        with open(self.out, "rb") as f:
            self.assertEqual(f.read(), b"before")
        self.assertFalse(os.path.exists(self.text))
        self.assertEqual((make_hospitals.PLACES, make_hospitals.SERVERS), (90_000, 700))


if __name__ == "__main__":
    unittest.main()
