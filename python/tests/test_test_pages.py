import json, os, re, unittest

HERE = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


class TestPages(unittest.TestCase):
    """The pages about tests that the browser is sent to: the app and each phone's side take only one site's, and the engine
    has no other."""

    def read(self, path):
        with open(os.path.join(HERE, path), encoding="utf-8") as f:
            return f.read()

    def test_the_browser_takes_every_page_the_engine_has(self):
        start = re.search(r"const testPages = '([^']+)';", self.read("lib/phone/phone.dart"))[1]
        found = re.findall(r'"(https?:[^"]*)"', json.dumps(json.loads(self.read("python/engine/lab-test-pages.json"))["pages"]))
        self.assertGreater(len(found), 50)
        self.assertEqual([], [page for page in found if not page.startswith(start)])

    def test_each_phone_checks_the_same_letters(self):
        start = re.search(r"const testPages = '([^']+)';", self.read("lib/phone/phone.dart"))[1]
        self.assertTrue(re.fullmatch(r"https://[a-z.]+/", start))
        self.assertIn(f'page.startsWith("{start}")', self.read("android/app/src/main/kotlin/com/sanguity/app/MainActivity.kt"))
        self.assertIn(f'page.hasPrefix("{start}")', self.read("ios/Runner/AppDelegate.swift"))
