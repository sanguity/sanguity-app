"""scripts/check_packages.py, on two small packages made here."""
import os, sys, tempfile, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "scripts"))

import check_packages   # noqa: E402


class Packages(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = folder.name
        self.write("requirements.txt", "one-two==1.0\nannotated-types==0.8.0\n")
        self.write("one_two-1.0.dist-info/RECORD", "../../bin/one,sha256=a,9\none/__init__.py,sha256=a,9\none/late.py,,\n"
                   'one/_fast.cpython-314-iphoneos.so,,\n"one/a,b.py",,\none/py.typed,,\none/__pycache__/late.cpython-314.pyc,,\n')
        self.write("annotated_types-0.8.0.dist-info/RECORD", "annotated_types/__init__.py,,\nannotated_types/test_cases.py,,\n")
        for name in ("one/__init__.pyc", "one/late.pyc", "one/_fast.cpython-314-iphoneos.so", "one/a,b.pyc",
                     "annotated_types/__init__.pyc"):
            self.write(name)

    def write(self, name, what=""):
        path = os.path.join(self.folder, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(what)

    def missing(self):
        return check_packages.missing(self.folder, os.path.join(self.folder, "requirements.txt"))

    def test_all_there_but_what_is_left_out_on_purpose(self):
        self.assertEqual(self.missing(), [])

    def test_the_sums_beside_a_package_and_the_words_above_it(self):
        self.write("requirements.txt", "# Two packages==0\none-two==1.0 --hash=sha256:ab\n\n"
                   "annotated-types==0.8.0 \\\n    --hash=sha256:ab \\\n    --hash=sha256:cd\nthree==1.0 --hash=sha256:ab\n")
        wrong = self.missing()
        self.assertEqual(len(wrong), 1, wrong)
        self.assertIn("three 1.0", wrong[0])

    def test_a_module_that_is_not_there(self):
        for name in ("one/late.pyc", "one/_fast.cpython-314-iphoneos.so"):
            os.rename(os.path.join(self.folder, name), os.path.join(self.folder, "kept"))
            wrong = self.missing()
            self.assertEqual(len(wrong), 1, wrong)
            self.assertIn(name.split(".")[0], wrong[0])
            os.rename(os.path.join(self.folder, "kept"), os.path.join(self.folder, name))

    def test_a_native_module_the_iphone_has_in_a_framework(self):
        os.remove(os.path.join(self.folder, "one/_fast.cpython-314-iphoneos.so"))
        self.write("one/_fast.fwork")
        self.assertEqual(self.missing(), [])

    def test_a_test_case_of_another_package_is_missed(self):
        self.write("one_two-1.0.dist-info/RECORD", "one/test_cases.py,,\n")
        self.assertEqual(len(self.missing()), 1)

    def test_a_whole_package_that_is_not_there(self):
        for version in ("1.0", "2.0"):
            self.write("requirements.txt", f"one-two==1.0\nannotated-types==0.8.0\nthree=={version}\n")
            self.assertEqual(len(self.missing()), 1)
        self.write("requirements.txt", "one-two==1.1\n")
        self.assertEqual(len(self.missing()), 1)


if __name__ == "__main__":
    unittest.main()
