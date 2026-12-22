"""Frames: the shared examples, and damaged ones."""
import json, os, sys, unittest
from base64 import b64decode

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))

from phone_host.frames import pack, unpack   # noqa: E402

with open(os.path.join(HERE, "..", "..", "testdata", "frames.json"), encoding="utf-8") as f:
    EXAMPLES = json.load(f)


class Frames(unittest.TestCase):
    def test_the_shared_examples(self):   # Dart's test reads the same file
        self.assertTrue(EXAMPLES)
        for x in EXAMPLES:
            self.assertEqual(unpack(b64decode(x["frame"])), (x["head"], b64decode(x["body"])), x["name"])
            self.assertEqual(unpack(pack(x["head"], b64decode(x["body"]))), (x["head"], b64decode(x["body"])), x["name"])

    def test_the_length_is_the_heads_in_bytes(self):
        self.assertEqual(pack({"a": "é"}, b"xy"), b"\0\0\0\x0a" + '{"a":"é"}'.encode() + b"xy")

    def test_damaged_frames_are_refused(self):
        for bad in (b"", b"\0\0", b"\0\0\0\x09{}", b"\0\0\0\x02[]", b"\0\0\0\x02{{", b"\0\0\0\0", b"\0\0\0\x02\xff\xff"):
            with self.assertRaises(ValueError, msg=bad):
                unpack(bad)


if __name__ == "__main__":
    unittest.main()
