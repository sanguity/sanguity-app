"""The kinds of files the app adds by itself although something was left out are named by the engine's own titles."""
import ast, os, re, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
REVIEW = os.path.join(ROOT, "python", "engine", "server", "phone_review.py")
EXPORTS = ("epic-mychart", "ccda", "fhir", "apple-health", "carespace", "sanguity")


@unittest.skipUnless(os.path.isfile(REVIEW), "no engine: bash scripts/fetch_engine.sh")
class Titles(unittest.TestCase):
    def test_they_are_the_engines(self):
        with open(REVIEW, encoding="utf-8") as f:
            tree = ast.parse(f.read())
        titles = next(ast.literal_eval(n.value) for n in tree.body
                      if isinstance(n, ast.Assign) and getattr(n.targets[0], "id", "") == "TITLES")
        with open(os.path.join(ROOT, "lib", "imports.dart"), encoding="utf-8") as f:
            ours = re.search(r"const exportTitles = \{(.*?)\};", f.read(), re.S)
        self.assertIsNotNone(ours)
        ours = re.findall(r"'([^']*)'", ours[1])
        self.assertEqual(sorted(ours), sorted(titles[name] for name in EXPORTS))
        others = [said for name, said in titles.items() if name not in EXPORTS]
        self.assertFalse(set(ours) & set(others))   # none of them is another kind's too


if __name__ == "__main__":
    unittest.main()
