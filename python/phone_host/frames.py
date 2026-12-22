"""A frame, one message over the bridge: 4 bytes, big-endian, the length of the head; the head, a JSON object in UTF-8;
the rest is the body, as it is. testdata/frames.json holds examples, which Dart's tests read too."""
import json


def pack(head: dict, body: bytes = b"") -> bytes:
    raw = json.dumps(head, ensure_ascii=False, separators=(",", ":")).encode()
    return b"".join((len(raw).to_bytes(4, "big"), raw, body))


def unpack(data: bytes) -> tuple[dict, bytes]:
    """(head, body). ValueError when it isn't a whole frame."""
    end = 4 + int.from_bytes(data[:4], "big")
    if len(data) < 4 or len(data) < end:
        raise ValueError("the frame is cut short")
    head = json.loads(data[4:end].decode())
    if not isinstance(head, dict):
        raise ValueError("the frame's head isn't an object")
    return head, data[end:]
