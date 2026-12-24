"""The app's Python as it's on a phone: compiled, without a source, and only the packages of requirements.txt. scripts/package_python.sh
does it so for the app; there's no phone here to run that on."""
import compileall, importlib.metadata, os, re, shutil

PYTHON = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def pack(folder):
    """Both parts, put in folder: (the app's own, the packages)."""
    app, packages = os.path.join(folder, "app"), os.path.join(folder, "packages")
    shutil.copytree(PYTHON, app, ignore=shutil.ignore_patterns("tests", "__pycache__"))
    with open(os.path.join(PYTHON, "requirements.txt"), encoding="utf-8") as f:
        names = re.findall(r"^([\w.-]+)==", f.read(), re.M)
    for name in names:
        for file in importlib.metadata.distribution(name).files:
            if ".." in file.parts or "__pycache__" in file.parts or "tests" in file.parts:   # a command, or what nobody packs
                continue
            to = os.path.join(packages, file)
            os.makedirs(os.path.dirname(to), exist_ok=True)
            shutil.copy(file.locate(), to)
    for part in (app, packages):
        compileall.compile_dir(part, quiet=2, legacy=True, workers=4)
        for top, _, files in os.walk(part):
            for name in files:
                if name.endswith(".py"):
                    os.remove(os.path.join(top, name))
    return app, packages
