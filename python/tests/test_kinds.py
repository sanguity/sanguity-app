"""Every kind of file the engine reads can be sent to the app: testdata/kinds.json has them, and both phones' lists."""
import ast, glob, json, os, plistlib, re, unittest
from xml.etree import ElementTree

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
IMPORTERS = os.path.join(ROOT, "python", "engine", "server", "importers")
ANDROID = "{http://schemas.android.com/apk/res/android}"

with open(os.path.join(ROOT, "testdata", "kinds.json"), encoding="utf-8") as f:
    KINDS = json.load(f)["read"]


def endings(tree):
    return {n.value for n in ast.walk(tree) if isinstance(n, ast.Constant) and isinstance(n.value, str)
            and re.fullmatch(r"\.[a-z][a-z0-9]{1,6}", n.value)}


@unittest.skipUnless(os.path.isdir(IMPORTERS), "no engine: bash scripts/fetch_engine.sh")
class Kinds(unittest.TestCase):
    def test_every_ending_the_importers_name_is_in_the_list(self):
        """Or in the engine's own list of what it never reads. An ending more, and someone has to decide on it."""
        named, never = {}, set()
        for path in glob.glob(os.path.join(IMPORTERS, "*.py")):
            with open(path, encoding="utf-8") as f:
                tree = ast.parse(f.read())
            for n in tree.body:
                if isinstance(n, ast.Assign) and getattr(n.targets[0], "id", "") == "_NEVER":
                    never = endings(n)
            # (_PAPERS names what's told apart as a paper where it wasn't read: nothing reads by it)
            papers = [n for n in tree.body if isinstance(n, ast.Assign) and getattr(n.targets[0], "id", "") == "_PAPERS"]
            tree.body = [n for n in tree.body if n not in papers]
            for ending in endings(tree):
                named.setdefault(ending, set()).add(os.path.basename(path))
        self.assertIn(".jpg", never)
        self.assertEqual({k for k in named if k not in never}, {x["ending"] for x in KINDS})
        for x in KINDS:
            self.assertLessEqual(set(x["from"].split(", ")), named[x["ending"]], x["ending"])


class Phones(unittest.TestCase):
    def test_android(self):
        manifest = ElementTree.parse(os.path.join(ROOT, "android/app/src/main/AndroidManifest.xml"))
        sent = next(a for a in manifest.iter("activity") if a.get(ANDROID + "name") == ".SentActivity")
        types = {f.find("action").get(ANDROID + "name").rsplit(".")[-1]:
                 {d.get(ANDROID + "mimeType") for d in f.iter("data")} - {None} for f in sent.iter("intent-filter")}
        want = {t for x in KINDS for t in x["android"]} | {"application/octet-stream"}
        self.assertEqual(types, {"SEND": want - {"text/plain"}, "SEND_MULTIPLE": want, "VIEW": want})

    def test_iphone(self):
        with open(os.path.join(ROOT, "ios/Runner/Info.plist"), "rb") as f:
            info = plistlib.load(f)
        listed = set(info["CFBundleDocumentTypes"][0]["LSItemContentTypes"])
        ours = {t["UTTypeIdentifier"]: t["UTTypeTagSpecification"]["public.filename-extension"]
                for t in info["UTImportedTypeDeclarations"]}
        self.assertLessEqual({x["iphone"] for x in KINDS}, listed)
        for x in KINDS:
            if x["iphone"] in ours:   # the others are the iPhone's own, by the same ending
                self.assertIn(x["ending"][1:], ours[x["iphone"]])


if __name__ == "__main__":
    unittest.main()
