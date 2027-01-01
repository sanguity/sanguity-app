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
        self.out = os.path.join(self.folder, "hospitals.Z")

    def make(self, *resources, rows=1, servers=1):
        """What was said, and the lines of the file."""
        given = os.path.join(self.folder, "brands.json")
        with open(given, "w", encoding="utf-8") as f:
            json.dump({"resourceType": "Bundle", "entry": [{"resource": it} for it in resources]}, f)
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            make_hospitals.main(given, self.out, rows, servers)
        with open(self.out, "rb") as f:
            lines = gzip.decompress(f.read()).decode().split("\n")
        self.assertEqual(lines.pop(), "")
        return said.getvalue(), lines

    def rows(self, *resources):
        """Of each row: name, city, state, server."""
        lines = self.make(*resources)[1]
        what, version, servers, rows = lines[0].split("\t")
        self.assertEqual([what, version, len(lines)], ["hospitals", "1", 1 + int(servers) + int(rows)])
        addresses = lines[1:1 + int(servers)]
        return [(*row[:3], addresses[int(row[3])]) for row in (line.split("\t") for line in lines[1 + int(servers):])]

    def test_a_site_reaches_its_server_through_what_its_part_of(self):
        self.assertEqual(self.rows(endpoint("e"), place("site", "A Clinic", ("Omaha", "NE"), of="middle"), place("middle", "B Group", of="top"),
                                   place("top", "Made Up Health", ("", "NE"), at="e")),
                         [("Made Up Health", "", "NE", SERVER), ("A Clinic", "Omaha", "NE", SERVER), ("B Group", "", "", SERVER)])

    def test_no_way_to_a_server(self):
        said, lines = self.make(endpoint("e"), place("a", "A", at="e"), place("b", "B"), place("c", "C", at="gone", of="a"), place("d", "D", of="gone"),
                                place("x", "X", of="y"), place("y", "Y", of="x"))
        self.assertEqual(lines[2:], ["A\t\t\t0"])
        self.assertIn("No way to a server: 5", said)

    def test_what_isnt_in_use_any_more(self):
        self.assertEqual(self.rows(endpoint("e"), endpoint("off", "https://old.example.org/R4", status="off"), place("a", "A", at="e"),
                                   place("b", "B", at="off"), place("c", "C", at="e", active=False)), [("A", "", "", SERVER)])

    def test_each_server_once(self):
        """However its host's letters and its end are written. The path is left as it is."""
        for address in ("https://FHIR.Example.org/PRD/api/FHIR/R4/", "https://fhir.example.org:443/PRD/api/FHIR/R4", "HTTPS://fhir.example.org/PRD/api/FHIR/R4"):
            self.assertEqual(self.rows(endpoint("e"), endpoint("f", address), place("a", "A", at="e"), place("b", "B", at="f")),
                             [("A", "", "", SERVER), ("B", "", "", SERVER)])

    def test_an_address_that_is_refused(self):
        for address in ("http://fhir.example.org/R4", "https://me@fhir.example.org/R4", "https://me:word@fhir.example.org/R4", "https://@fhir.example.org/R4",
                        "https://fhir.example.org:8443/R4", "https://fhir.example.org/R4?a=b", "https://fhir.example.org/R4?", "https://fhir.example.org/R4#a",
                        "https://203.0.113.7/R4", "https://[2001:db8::1]/R4", "https://2130706433/R4", "https://127.1/R4", "https://0x7f.0.0.0x1/R4",
                        "https://localhost/R4", "https://fhir.example.org./R4", "https://fhir..example.org/R4", "https://-a.example.org/R4",
                        "https://fhir.exämple.org/R4", "https://fhir.example.org\\@other.org/R4", "https://fhir.example.org/a/../R4", "https://fhir.example.org/./R4",
                        "https://fhir.example.org/a//R4", "https://fhir.example.org/a%2fR4", "https://fhir.example.org/a\tb", "https://fhir.example.org/a\n",
                        " https://fhir.example.org/R4", "https:///R4", "fhir.example.org/R4", "", None, 7):
            with self.subTest(address=address):
                said, lines = self.make(endpoint("e"), endpoint("bad", address), place("a", "A", at="e"), place("b", "B", at="bad", of="a"))
                self.assertEqual(lines[1:], [SERVER, "A\t\t\t0"])   # nor does B go to its parent's server instead
                self.assertIn("Addresses refused: 1", said)

    def test_names(self):
        for given, kept in (("  ST. MARY'S \r\n &  \"SONS\" ", "ST. MARY'S & \"SONS\""), ("a\u202eb\u2066c\u200fd\u200be\ufefff", "abcdef"), ("a\x00b\tc\x85d\u2028e", "a b c d e"),
                            ("a\ud800b", "ab"), ("Pen\u0303a", "Peña"), ("x" * 201, "x" * 200), ("\u202e" * 300 + "a", "a")):
            with self.subTest(given=given):
                self.assertEqual(self.rows(endpoint("e"), place("a", given, at="e")), [(kept, "", "", SERVER)])
        self.assertEqual(self.rows(endpoint("e"), place("a", "A", at="e"), place("b", "\u202e \n", at="e"), place("c", None, at="e")), [("A", "", "", SERVER)])

    def test_towns(self):
        """One in capitals gets small letters, as others write it if somebody does; each once."""
        self.assertEqual(self.rows(endpoint("e"), place("a", "A", ("MCALLEN", "TX"), ("mcallen", "tx"), ("O'FALLON", "IL"), ("WINSTON-SALEM", "NC"), at="e"),
                                   place("b", "B", ("McAllen", "TX"), of="a")),
                         [("A", "McAllen", "TX", SERVER), ("A", "O'fallon", "IL", SERVER), ("A", "Winston-Salem", "NC", SERVER), ("B", "McAllen", "TX", SERVER)])

    def test_the_same_name_in_two_towns(self):
        self.assertEqual(len(self.rows(endpoint("e"), place("a", "A", ("Omaha", "NE"), at="e"), place("b", "A", ("Lincoln", "NE"), of="a"),
                                       place("c", "A", ("Omaha", "NE"), of="a"))), 2)

    def test_the_order(self):
        """The top ones first, then by name as a person reads it."""
        self.assertEqual([row[0] for row in self.rows(endpoint("e"), place("t", "Zz", at="e"), place("a", "beta", of="t"), place("b", "ÁLPHA", of="t"),
                                                      place("c", "\"Alpine\"", of="t"), place("d", "Able", at="e"))], ["Able", "Zz", "ÁLPHA", "\"Alpine\"", "beta"])

    def test_the_same_bytes_each_time(self):
        given = [endpoint("e"), endpoint("f", "https://b.example.org/R4"), *(place(f"{n}", f"A {n % 7}", (f"B {n % 5}", "NE"), at="ef"[n % 2]) for n in range(50))]
        made = []
        for these in (given, given[::-1]):
            self.make(*these)
            with open(self.out, "rb") as f:
                made.append(f.read())
        self.assertEqual(made[0], made[1])

    def test_half_a_download(self):
        """Nothing is written, and what was there stays."""
        with open(self.out, "wb") as f:
            f.write(b"before")
        for least in ({"rows": 3}, {"servers": 2}):
            with self.assertRaises(SystemExit) as stopped:
                self.make(endpoint("e"), place("a", "A", at="e"), place("b", "B", at="e"), **least)
            self.assertIn("nothing was written", str(stopped.exception))
        with open(self.out, "rb") as f:
            self.assertEqual(f.read(), b"before")
        self.assertEqual((make_hospitals.ROWS, make_hospitals.SERVERS), (90_000, 700))


if __name__ == "__main__":
    unittest.main()
