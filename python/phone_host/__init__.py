"""Between the app's screens (Dart) and Sanguity's engine: requests come in as frames (frames.py) over the bridge inside
the process, go to the engine through ASGI (inside.py), and the answers go back (host.py). No port is opened.

What it logs never holds an exception's words, only its type: they can quote a name, a value or a path.
"""
# What a person may read when something goes wrong; the app's screens (Dart) have the same words. They're here so that
# main.py has them even when host.py can't be imported.
BROKE_SAID = ("Something went wrong inside the app. If you were saving something, check whether it's there before you try "
              "again.")
NO_SPACE_SAID = "This phone is out of space, so Sanguity can't open your records. Free some space, then try again."
FAILED_SAID = ("Something in the app went wrong as it opened. Your records haven't been changed. Try again, and if that doesn't "
               "help, restart your phone.")
