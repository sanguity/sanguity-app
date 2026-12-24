"""Between the app's screens (Dart) and Sanguity's engine: requests come in as frames (frames.py) over the bridge inside
the process, go to the engine through ASGI (inside.py), and the answers go back (host.py). Opening the engine, bringing
a backup back and forgetting what was shown are the host's own part (opening.py). No port is opened.

What it logs never holds an exception's words: they can quote a name, a value or a path. Only what raised says of it.
"""
import itertools, traceback


def raised(error):
    """An exception for the log: its type, and the functions and lines it went through, the innermost first. A module is
    called by its name, as a file's holds a path."""
    frames = [f"{frame.f_globals.get('__name__', '?')}.{frame.f_code.co_name}:{line}"
              for frame, line in traceback.walk_tb(error.__traceback__)]
    lines = " < ".join(itertools.islice((f for f in reversed(frames) if not f.startswith("importlib.")), 8))
    return type(error).__name__ + (f", at {lines}" if lines else "")


# What a person may read when something goes wrong. They're here so that main.py has them even when host.py can't be
# imported. The app's screens (Dart) have the same words, but for the restore's, which only come with an answer.
BROKE_SAID = ("Something went wrong inside the app. If you were saving something, check whether it's there before you try "
              "again.")
NO_SPACE_SAID = "This phone is out of space, so Sanguity can't open your records. Free some space, then try again."
DAMAGED_SAID = ("The records on this phone are damaged, so Sanguity can't open them. Nothing was changed. Try again, and if that "
                "doesn't help, bring back a backup.")
FAILED_SAID = ("Something in the app went wrong as it opened. Your records haven't been changed. Try again, and if that doesn't "
               "help, restart your phone.")
NO_KEY_SAID = "The key to these records isn't on this phone."
NEWER_RECORDS_SAID = "These records were made by a newer version of Sanguity. Update the app to open them."
OPEN_RECORDS_SAID = "This phone already has records, so a backup can't be brought back here."
RESTORE_BUSY_SAID = "Sanguity is still busy with your records. Wait a moment, then try again."
NO_ROOM_SAID = "There isn't enough space on this phone. Free some space and try again."
NOT_RESTORED_SAID = ("The backup couldn't be brought back. Nothing on this phone was changed. Try again, and if that doesn't "
                     "help, restart your phone.")
