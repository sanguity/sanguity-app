"""scripts/licences.py: what's in the app has its licence in the app's list, and one that can't go with an app store stops
the build, with its name. On packages made up here, and on the list itself."""
import contextlib, io, json, os, sys, tempfile, unittest, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import licences   # noqa: E402

MIT = "MIT License\n\nPermission is hereby granted, free of charge, to any person obtaining a copy"
GPL = "GNU GENERAL PUBLIC LICENSE\nVersion 3, 29 June 2007"


def write(path, text=""):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


class Build(unittest.TestCase):
    """A checkout after packaging, in small: one Python package, one Dart package, Python and the engine."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = folder.name
        write(self.at("build/build_python_3.14.1/python/lib/python3.14/LICENSE.txt"), "The licence of Python")
        write(self.at("build/python-app/engine/server/main.pyc"))
        write(self.at("build/python-app/engine/server/passwords/README.md"), "MIT, by the list's makers")
        write(self.at("build/python-app/engine/server/passwords/common.txt.gz"))
        write(self.at("python/requirements.txt"), "good-one==1.0\n")
        self.package("good_one", "License-Expression: MIT", {"LICENSE": MIT})
        self.dart({"clock": MIT})

    def at(self, path):
        return os.path.join(self.root, *path.split("/"))

    def package(self, name, says, texts, sbom=None, phone="arm64-v8a"):
        info = f"build/python-parts/{phone}/{name}-1.0.dist-info"
        write(self.at(f"{info}/METADATA"), f"Metadata-Version: 2.4\nName: {name}\nVersion: 1.0\n{says}\n\nWords: License: GPL")
        for file, text in texts.items():
            write(self.at(f"{info}/licenses/{file}"), text)
        if sbom is not None:
            write(self.at(f"{info}/sboms/{name}.cyclonedx.json"), json.dumps({"components": sbom}))

    def dart(self, texts, dev=()):
        """The app needs the Dart packages in texts, and those in dev to build only. None: it has no licence."""
        packages = [{"name": "sanguity_app", "dependencies": [n for n in texts if n not in dev], "devDependencies": list(dev)}]
        packages += [{"name": name, "dependencies": []} for name in texts]
        write(self.at(".dart_tool/package_graph.json"), json.dumps({"packages": packages}))
        write(self.at(".dart_tool/package_config.json"), json.dumps(
            {"packages": [{"name": n, "rootUri": f"file://{self.at('pub/' + n)}"} for n in texts]}))
        for name, text in texts.items():
            os.makedirs(self.at(f"pub/{name}"), exist_ok=True)
            if text is not None:
                write(self.at(f"pub/{name}/LICENSE"), text)

    def collect(self, phone="Android"):
        """{name: its texts}"""
        found = {}
        for names, text in licences.collect(self.root, phone):
            for name in names:
                found.setdefault(name, []).append(text)
        return found

    def stops(self, *words, phone="Android"):
        with self.assertRaises(SystemExit) as e:
            self.collect(phone)
        for word in words:
            self.assertIn(word, str(e.exception.code))

    def test_every_part_is_there_with_its_own_text(self):
        found = self.collect()
        self.assertEqual(found["good_one (Python)"], [MIT])
        self.assertEqual(found["Python"], ["The licence of Python"])
        self.assertEqual(found["Common passwords (SecLists)"], ["MIT, by the list's makers"])
        for name in ("OpenSSL", "SQLite", "libffi", "bzip2", "XZ (liblzma)", "Zstandard", "HACL*", "AndroidX"):
            self.assertGreater(len(found[name][0]), 200, name)
        self.assertIn("libmpdec", found["Parts of others in Python"][0])

    def test_an_iphone_brings_some_of_them_itself(self):
        found = self.collect("iOS")
        for name in ("SQLite", "bzip2", "AndroidX", "Kotlin"):
            self.assertNotIn(name, found)
        self.assertIn("OpenSSL", found)

    def test_a_package_without_a_text_stops_the_build(self):
        self.package("bare", "License-Expression: MIT", {})
        self.stops("bare")

    def test_a_package_that_names_no_licence_stops_the_build(self):
        self.package("silent", "Summary: nothing said", {"LICENSE": MIT})
        self.stops("silent")

    def test_a_licence_that_cannot_stand_beside_the_exception_stops_the_build(self):
        for says in ("GPL-3.0-only", "MIT AND GPL-3.0-only", "LGPL-2.1-or-later", "AGPL-3.0-only", "MPL-2.0", "Made-Up-1.0",
                     "Apache-2.0 WITH Made-Up-exception", "MIT AND (GPL-2.0-only OR LGPL-2.1-only)", "MIT OR", ""):
            with self.subTest(says):
                self.package("strict", f"License-Expression: {says}", {"LICENSE": GPL})
                self.stops("strict", says)

    def test_one_of_two_licences_is_enough_where_it_is_the_apps_to_choose(self):
        self.package("either", "License-Expression: (GPL-2.0-only OR Apache-2.0) AND MIT", {"LICENSE": MIT})
        self.assertIn("either (Python)", self.collect())

    def test_all_that_is_wrong_is_said_at_once(self):
        self.package("strict", "License-Expression: GPL-3.0-only", {"LICENSE": GPL})
        self.package("bare", "License-Expression: MIT", {})
        self.stops("strict", "bare")

    def test_every_kind_of_phone_is_looked_at(self):
        self.package("strict", "License-Expression: GPL-3.0-only", {"LICENSE": GPL}, phone="x86_64")
        self.stops("strict")

    def test_a_package_asked_for_that_is_not_there_stops_the_build(self):
        write(self.at("python/requirements.txt"), "good-one==1.0\ngone==2.0\n")
        self.stops("gone")

    def test_no_packages_at_all_is_no_clean_app(self):
        write(self.at("python/requirements.txt"))
        os.rename(self.at("build/python-parts"), self.at("build/elsewhere"))
        self.stops("package_python.sh")

    def crate(self, name, licence, **more):
        return {"name": name, "version": "1.0", "licenses": [{"expression": licence}], **more}

    def test_what_is_built_into_a_package_counts_too(self):
        self.package("rusty", "License-Expression: MIT", {"LICENSE": MIT}, [self.crate("unheard-of", "MIT")])
        self.stops("unheard-of 1.0", "--rust")
        self.package("rusty", "License-Expression: MIT", {"LICENSE": MIT}, [self.crate("viral", "GPL-3.0-only")])
        self.stops("viral")

    def test_what_only_built_a_package_or_is_its_own_does_not(self):
        self.package("rusty", "License-Expression: MIT", {"LICENSE": MIT}, [
            self.crate("only-builds", "GPL-3.0-only", scope="excluded"),
            self.crate("its-own", "MIT", purl="pkg:cargo/its-own@1.0?download_url=file://its-own")])
        self.assertIn("rusty (Python)", self.collect())

    def test_a_dart_package_without_a_licence_stops_the_build(self):   # Flutter would only leave it out
        self.dart({"clock": MIT, "nameless": None})
        self.stops("nameless")

    def test_a_dart_package_with_a_licence_that_cannot_go_along_stops_the_build(self):
        for text in (GPL, "GNU LESSER GENERAL PUBLIC LICENSE", "Mozilla Public License Version 2.0", "All rights reserved."):
            with self.subTest(text):
                self.dart({"clock": MIT, "strict": text})
                self.stops("strict")
        self.dart({"clock": MIT, "strict": GPL}, dev=["strict"])   # it's in no app
        self.collect()

    def test_the_growth_tables_and_the_recovery_words_stop_the_build(self):
        for path, name in (("www/js/growth-lms.json", "growth charts"), ("server/wordlist/eff-large.txt", "recovery phrase")):
            with self.subTest(name):
                write(self.at(f"build/python-app/engine/{path}"))
                self.stops(name)
                os.remove(self.at(f"build/python-app/engine/{path}"))

    def test_a_file_in_the_engine_nobody_has_looked_at_stops_the_build(self):
        write(self.at("build/python-app/engine/server/new-tables.csv"))
        self.stops("server/new-tables.csv")


class BuiltApp(unittest.TestCase):
    """The check of a finished app, on ones made up here."""

    LISTED = [[["Python"], "Python's"], [["good_one (Python)", "OpenSSL", "AndroidX", "SQLite", "dart_bridge"], "a text"]]

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = folder.name

    def stored(self, files):
        data = io.BytesIO()
        with zipfile.ZipFile(data, "w") as z:
            for name, text in files.items():
                z.writestr(name, text)
        return data.getvalue()

    def apk(self, more={}, site={}, without=(), listed=LISTED):
        assets = "assets/flutter_assets/"
        files = {assets + "assets/licences.json": json.dumps(listed), assets + "LICENSE": "AGPL", assets + "LICENSE-EXCEPTION.md": "but",
                 "assets/stdlib.zip": self.stored({"LICENSE.txt": "Python's", "math.soref": "libmath.so"}),
                 "assets/sitepackages.zip": self.stored({"good_one-1.0.dist-info/METADATA": "", "good_one/x.soref": "libgood_one-x.so", **site}),
                 **{f"lib/arm64-v8a/lib{n}.so": "" for n in ("app", "flutter", "math", "good_one-x", "crypto_python", "python3.14")},
                 "META-INF/androidx.core_core.version": "1.0", **more}
        path = os.path.join(self.root, "app.apk")
        with open(path, "wb") as f:
            f.write(self.stored({n: t for n, t in files.items() if n not in without}))
        return path

    def iphone(self, more=(), listed=LISTED):
        app = os.path.join(self.root, "Runner.app")
        assets, bundle = f"{app}/Frameworks/App.framework/flutter_assets", f"{app}/serious_python.bundle"
        write(f"{assets}/assets/licences.json", json.dumps(listed))
        write(f"{assets}/LICENSE")
        write(f"{assets}/LICENSE-EXCEPTION.md")
        write(f"{bundle}/stdlib/LICENSE.txt", "Python's")
        write(f"{bundle}/stdlib/lib-dynload/math.fwork", "Frameworks/math.framework/math\n")
        write(f"{bundle}/site-packages/good_one-1.0.dist-info/METADATA")
        for name in ("math", "Python", "Flutter", *more):
            write(f"{app}/Frameworks/{name}.framework/{name}")
        return app

    def check(self, app):
        with contextlib.redirect_stdout(io.StringIO()):
            return "\n".join(licences.check(app))

    def test_an_app_in_order(self):
        self.assertEqual(self.check(self.apk()), "")
        self.assertEqual(self.check(self.iphone()), "")

    def test_what_is_in_the_app_and_not_in_its_list(self):
        for app, word in ((self.apk, "libnew.so"), (self.apk, "com.example"), (self.apk, "stranger")):
            with self.subTest(word):
                more = {"libnew.so": {"lib/arm64-v8a/libnew.so": ""}, "com.example": {"META-INF/com.example_thing.version": "1"}}
                site = {"stranger-2.0.dist-info/METADATA": ""} if word == "stranger" else {}
                self.assertIn(word, self.check(app(more.get(word, {}), site)))
        self.assertIn("new", self.check(self.iphone(["new"])))

    def test_a_part_whose_line_is_gone_from_the_list(self):
        self.assertIn("OpenSSL", self.check(self.apk(listed=[[["Python"], "Python's"], [["good_one (Python)", "AndroidX"], "a text"]])))

    def test_another_python_than_the_list_was_made_for(self):
        self.assertIn("Python", self.check(self.apk(listed=[[["Python"], "older"], self.LISTED[1]])))

    def test_an_app_without_its_list_or_its_own_licence(self):
        for file in ("assets/licences.json", "LICENSE", "LICENSE-EXCEPTION.md"):
            with self.subTest(file):
                self.assertIn(file, self.check(self.apk(without=["assets/flutter_assets/" + file])))


if __name__ == "__main__":
    unittest.main()
