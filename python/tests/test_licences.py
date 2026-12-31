"""scripts/licences.py: what's in the app has its licence in the app's list, and one that can't go with an app store stops
the build, with its name. On packages made up here, and on the list itself."""
import contextlib, io, json, os, shutil, subprocess, sys, tempfile, unittest, unittest.mock, zipfile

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

    LIBRARY = "build/build_python_3.14.1/python/lib/python3.14"

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = folder.name
        write(self.at(f"{self.LIBRARY}/LICENSE.txt"), "The licence of Python")
        write(self.at(f"{self.LIBRARY}/os.py"), "import sys\n")
        write(self.at("build/python-app/engine/server/main.pyc"))
        write(self.at("build/python-app/engine/server/passwords/README.md"), "MIT, by the list's makers")
        write(self.at("build/python-app/engine/server/passwords/common.txt.gz"))
        write(self.at("python/requirements.txt"), "good-one==1.0\n")
        self.package("good_one", "License-Expression: MIT", {"LICENSE": MIT})
        self.dart({"clock": MIT})

    def at(self, path):
        return os.path.join(self.root, *path.split("/"))

    def package(self, name, says, texts, sbom=None, phone="arm64-v8a", files={}, beside={}):
        """texts are its licences, files its own files, and beside those right in its .dist-info."""
        info = f"build/python-parts/{phone}/{name}-1.0.dist-info"
        write(self.at(f"{info}/RECORD"), "".join(f"{file},sha256=abc,1\n" for file in files))
        for file, text in files.items():
            write(self.at(f"build/python-parts/{phone}/{file}"), text)
        for file, text in beside.items():
            write(self.at(f"{info}/{file}"), text)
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

    def collect(self, phone="Android", looked=True):
        """{name: its texts}. looked: as if the sources had been looked through."""
        if looked:
            write(self.at(licences.LOOKED), licences.looked_at(self.root))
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
        for name in ("OpenSSL", "SQLite", "libffi", "bzip2", "XZ (liblzma)", "Zstandard", "HACL*", "AndroidX", "Material Icons (Google)"):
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

    def test_a_licence_built_into_a_package_that_cannot_go_along_stops_the_build(self):
        rust = {"crates": {"viral 1.0": ["a"]}, "texts": {"a": GPL}}   # its text is there, so that isn't what stops it
        read = licences.read
        with unittest.mock.patch.object(licences, "read", lambda *path: json.dumps(rust) if path[-1] == "rust.json" else read(*path)):
            self.package("rusty", "License-Expression: MIT", {"LICENSE": MIT}, [self.crate("viral", "GPL-3.0-only")])
            self.stops("viral 1.0", "GPL-3.0-only")
            self.package("rusty", "License-Expression: MIT", {"LICENSE": MIT}, [self.crate("viral", "GPL-3.0-only OR MIT")])
            self.assertEqual(self.collect()["viral (Rust)"], [GPL])

    def test_licences_and_notices_right_in_a_packages_dist_info_count(self):
        self.package("older", "License: MIT", {}, beside={"LICENSE": MIT, "NOTICE": "Thanks to somebody", "WHEEL": "no licence"})
        self.assertEqual(self.collect()["older (Python)"], [MIT + "\n\n\nThanks to somebody"])

    def test_a_compiled_library_whose_parts_nobody_has_said_stops_the_build(self):
        for file in ("in_c/_fast.cpython-314-aarch64-linux-android.so", "in_c/_fast.cpython-314-iphoneos.dylib", "in_c.libs/libx.so.1"):
            with self.subTest(file):
                self.package("in_c", "License-Expression: MIT", {"LICENSE": MIT}, files={file: ""})
                self.stops("in_c", file)
        self.package("in_c", "License-Expression: MIT", {"LICENSE": MIT}, [], files={file: ""})   # it has a list, of nothing
        self.collect()
        self.package("cffi", "License-Expression: MIT", {"LICENSE": MIT}, files={"_cffi_backend.so": ""})   # and this has a line
        self.collect()

    def test_a_package_that_does_not_say_what_files_it_brought_stops_the_build(self):
        self.package("secret", "License-Expression: MIT", {"LICENSE": MIT})
        os.remove(self.at("build/python-parts/arm64-v8a/secret-1.0.dist-info/RECORD"))
        self.stops("secret")

    def test_each_line_for_a_package_with_a_compiled_library_is_a_part_on_both_phones(self):
        for name in licences.IN_C.values():
            self.assertIn((name, licences.BOTH), [(part[0], part[3]) for part in licences.PARTS])

    def test_the_work_of_others_in_a_package_is_there_with_its_own_texts(self):
        self.package("pypdf", "License-Expression: BSD-3-Clause", {"LICENSE": MIT})
        found = self.collect()
        self.assertNotIn("Work of others in click", found)   # it's not in this app
        for words in ("Adobe Glyph List", "LettError", "UNICODE LICENSE V3", "Core 14 AFM Files - ReadMe", "empira Software GmbH",
                      "Django Software Foundation", "exiledkingcc"):
            self.assertIn(words, found["Work of others in pypdf"][0])

    def test_loincs_codes_have_its_notice(self):
        for file in ("lab-aliases.json", "condition-presets.json", "lab-test-pages.json", "explanations.json"):
            write(self.at(f"build/python-app/engine/{file}"))
        self.assertIn("LOINC is copyright", self.collect()["LOINC codes"][0])

    def sources(self, name, text, says="License-Expression: MIT", file=None):
        """What the look at the sources says of one file with this text."""
        file = file or f"{name}/a.py"
        self.package(name, says, {"LICENSE": MIT + "\nCopyright (c) 2020 The makers"}, files={file: text})
        return "\n".join(licences.sources(self.root))

    def test_a_notice_that_stands_only_in_a_source_stops_the_build(self):
        for text in ("# Copyright (c) 2001 Somebody Else\n", "x = 1   # taken from there, under its LICENCE\n", "    # license: made up\n",
                     "def f():\n    # © Somebody\n    return 1\n", "# from a program under the GPL\n",
                     '"""A thing.\n\nCopyright 2001 Somebody Else.\n"""\n', "# (c) 2019 Jane Roe, BSD\n", "# (C) Jane Roe\n", "# MIT, by Jane Roe\n",
                     "# from there, BSD\n", '"""A thing.\n\nReleased under the MIT license\n"""\n', '"""A thing.\n\n(c) Jane Roe\n"""\n'):
            with self.subTest(text):
                self.assertIn("new/a.py", self.sources("new", text))

    def test_what_the_list_has_already_does_not(self):
        for text in ("# Copyright (c) 2020   The makers\n", "# (MIT License)\n", "x = 'copyright'\n", "# we commit, to submit(c)\n", '"""It takes a license_info."""\n', "x = 1\n"):
            with self.subTest(text):
                self.assertEqual(self.sources("new", text), "")

    def test_a_name_on_the_line_after_the_copyright_is_read_with_it(self):
        for text in ("# Copyright (c)\n#\n#   Jane Roe\n", '"""A thing.\n\nCopyright 2001-2003,\nJane Roe\n"""\n', "# (c) 2001 by\n# Jane Roe\n"):
            with self.subTest(text):
                self.assertIn("Jane Roe", self.sources("new", text))
        self.assertNotIn("Jane Roe", self.sources("new", "# Copyright 2001 Somebody\n# Jane Roe\n"))

    def test_pythons_own_library_is_looked_at_too(self):
        write(self.at(f"{self.LIBRARY}/thing/a.py"), "# Copyright 2001 Somebody Else\n")
        self.assertIn("thing/a.py", self.sources("new", ""))
        for text in ("# Copyright 2007 Google, Inc.\n# Licensed to PSF under a Contributor Agreement.\n", "# Copyright (c) 2003-2010 Python Software Foundation\n",
                     "# Copyright 2001-2022 by Vinay Sajip. All Rights Reserved.\n", "# license: PSFL\n", "x = '\xa9'   # COPYRIGHT SIGN\n"):
            with self.subTest(text):
                write(self.at(f"{self.LIBRARY}/thing/a.py"), text)
                self.assertEqual(self.sources("new", ""), "")
        self.assertIn("new/a.py", self.sources("new", "# Licensed to PSF under a Contributor Agreement.\n"))   # that's for Python's only

    def test_a_library_of_python_without_sources_is_no_looked_at_one(self):
        os.remove(self.at(f"{self.LIBRARY}/os.py"))
        with self.assertRaises(SystemExit):
            self.sources("new", "")

    def test_no_list_without_the_look_at_the_sources(self):
        with self.assertRaises(SystemExit) as e:
            self.collect(looked=False)
        self.assertIn("--sources", str(e.exception.code))
        self.assertEqual(self.sources("new", "x = 1\n"), "")
        os.rename(self.at("build/python-parts/arm64-v8a/new/a.py"), self.at("build/python-parts/arm64-v8a/new/a.pyc"))
        self.collect(looked=False)   # compiled since then, and still the same packages

    def test_a_look_at_other_packages_or_one_that_found_something_does_not_count(self):
        self.assertEqual(self.sources("new", "x = 1\n"), "")
        self.package("newer", "License-Expression: MIT", {"LICENSE": MIT}, files={"newer/a.py": "# Copyright Somebody Else\n"})
        with self.assertRaises(SystemExit):
            self.collect(looked=False)
        self.collect()
        self.assertNotEqual(licences.sources(self.root), [])
        with self.assertRaises(SystemExit):   # nor does the mark from before it
            self.collect(looked=False)

    def test_packaging_that_stops_leaves_no_list_behind(self):
        """The real scripts/package_python.sh, in a checkout whose engine isn't the one it names."""
        write(self.at("engine.txt"), "one")
        write(self.at("python/engine/commit.txt"), "another")
        write(self.at("scripts/package_python.sh"))
        shutil.copy(os.path.join(ROOT, "scripts", "package_python.sh"), self.at("scripts/package_python.sh"))
        for file in (licences.LIST, licences.LOOKED):
            write(self.at(file), "old")
        done = subprocess.run(["bash", self.at("scripts/package_python.sh"), "Android"], capture_output=True)
        self.assertNotEqual(done.returncode, 0)
        for file in (licences.LIST, licences.LOOKED):
            self.assertFalse(os.path.exists(self.at(file)), file)

    def test_a_package_with_work_of_others_is_looked_at_with_that(self):
        self.assertEqual(self.sources("pypdf", "# Copyright (c) Django Software Foundation and individual contributors.\n"), "")
        self.assertIn("pypdf/a.py", self.sources("pypdf", "# Copyright (c) Somebody Else\n"))

    def test_a_judged_line_is_judged_for_its_own_package_only(self):
        line = "# This file is dual licensed under the terms of the Apache License, Version\n"
        self.assertEqual(self.sources("cryptography", line), "")
        self.assertIn("other/a.py", self.sources("other", line))

    def test_a_source_that_cannot_be_read_or_is_nobodys_stops_the_build(self):
        self.assertIn("new/a.py", self.sources("new", "x = (\n"))
        self.sources("new", "")
        write(self.at("build/python-parts/arm64-v8a/stray.py"), "x = 1\n")
        self.assertIn("stray.py", "\n".join(licences.sources(self.root)))

    def test_sources_that_are_gone_are_not_looked_at_ones(self):   # compiled, a file has no comments any more
        self.package("good_one", "License-Expression: MIT", {"LICENSE": MIT}, files={"good_one/a.pyc": ""})
        with self.assertRaises(SystemExit):
            licences.sources(self.root)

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

    LISTED = [[["Python"], "Python's"],
              [["good_one (Python)", "OpenSSL", "AndroidX", "SQLite", "dart_bridge", "Material Icons (Google)"], "a text"]]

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
                 assets + "assets/fonts/Inter.ttf": "", assets + "assets/fonts/Inter-OFL.txt": "", assets + "fonts/MaterialIcons-Regular.otf": "",
                 "assets/libraries.txt": "androidx.core:core:1.18.0\nio.flutter:flutter_embedding_release:1.0.0-abc\n", **more}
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
        for word, more in {
                "libnew.so": {"lib/arm64-v8a/libnew.so": ""},
                "com.example:thing:1.0": {"assets/libraries.txt": "androidx.core:core:1.18.0\ncom.example:thing:1.0\n"},
                "com.google.mlkit:common:18.0": {"assets/libraries.txt": "androidx.core:core:1.18.0\ncom.google.mlkit:common:18.0\n"},
                "Fancy.ttf": {"assets/flutter_assets/packages/fancy/Fancy.ttf": ""},
                "plain.otf": {"res/font/plain.otf": ""}}.items():
            with self.subTest(word):
                self.assertIn(word, self.check(self.apk(more)))
        self.assertIn("stranger", self.check(self.apk(site={"stranger-2.0.dist-info/METADATA": ""})))
        self.assertIn("new", self.check(self.iphone(["new"])))

    def test_an_android_app_that_does_not_say_its_libraries(self):
        self.assertIn("libraries.txt", self.check(self.apk(without=["assets/libraries.txt"])))

    def test_a_font_whose_licence_is_not_in_the_app(self):
        self.assertIn("Inter-OFL.txt", self.check(self.apk(without=["assets/flutter_assets/assets/fonts/Inter-OFL.txt"])))
        serif = {"assets/flutter_assets/assets/fonts/SourceSerif4.ttf": ""}
        self.assertIn("SourceSerif4-OFL.txt", self.check(self.apk(serif)))
        self.assertEqual(self.check(self.apk({**serif, "assets/flutter_assets/assets/fonts/SourceSerif4-OFL.txt": ""})), "")
        listed = [self.LISTED[0], [["good_one (Python)", "OpenSSL", "AndroidX"], "a text"]]
        self.assertIn("Material Icons", self.check(self.apk(listed=listed)))

    def test_a_part_whose_line_is_gone_from_the_list(self):
        self.assertIn("OpenSSL", self.check(self.apk(listed=[[["Python"], "Python's"], [["good_one (Python)", "AndroidX", "Material Icons (Google)"], "a text"]])))

    def test_another_python_than_the_list_was_made_for(self):
        self.assertIn("Python", self.check(self.apk(listed=[[["Python"], "older"], self.LISTED[1]])))

    def test_a_part_of_pythons_library_nobody_looked_through(self):
        library = self.stored({"LICENSE.txt": "Python's", "math.soref": "libmath.so", "idlelib/a.pyc": ""})
        self.assertIn("idlelib", self.check(self.apk({"assets/stdlib.zip": library})))

    def test_an_app_without_its_list_or_its_own_licence(self):
        for file in ("assets/licences.json", "LICENSE", "LICENSE-EXCEPTION.md"):
            with self.subTest(file):
                self.assertIn(file, self.check(self.apk(without=["assets/flutter_assets/" + file])))


if __name__ == "__main__":
    unittest.main()
