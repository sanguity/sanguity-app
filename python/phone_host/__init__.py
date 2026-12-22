"""Between the app's screens (Dart) and Sanguity's engine: requests come in as frames (frames.py) over the bridge inside
the process, go to the engine through ASGI (inside.py), and the answers go back (host.py). No port is opened.

What it logs never holds an exception's words, only its type: they can quote a name, a value or a path.
"""
