"""Exercise the native desktop video fixture's protocol reader on fragmented pipes."""
import io
import struct
import unittest

from fixtures.device_video_pipe import read_response


class Fragmented(io.BytesIO):
    """Simulate arbitrary OS pipe fragmentation at protocol and access-unit boundaries."""
    def read(self, size=-1):
        """Return at most three bytes so decoding cannot depend on complete pipe reads."""
        return super().read(min(size, 3) if size >= 0 else 3)


class DeviceVideoPipeTests(unittest.TestCase):
    def setUp(self):
        payload = bytes(range(256))
        packet = (struct.pack("<IIQII", 1920, 1080, 2**63, 0, 1)
                  + struct.pack("<QQII", 2**64 - 1, 2**60, 1, len(payload)) + payload)
        error = '{"error":"native encoder 中文"}'.encode("utf-8")
        self.wire = (struct.pack("<4sII", b"ODV2", 1, len(packet)) + packet
                     + struct.pack("<4sII", b"ODV2", 0, len(error)) + error)

    def test_binary_packet_and_utf8_error(self):
        """Preserve all payload bytes, uint64 timestamps, epoch and native encoder diagnostics."""
        source = Fragmented(self.wire)
        result = read_response(source)["result"]
        self.assertEqual(result, dict(sourceWidth=1920, sourceHeight=1080, epoch=2**63, thermalStatus=0,
            packets=[dict(data=bytes(range(256)), sequence=2**64-1, ptsUs=2**60, keyFrame=True)]))
        self.assertEqual(read_response(source), dict(error="native encoder 中文"))
        self.assertEqual(source.read(), b"")

    def test_truncated_packet_is_rejected(self):
        """Reject truncation in the native header and encoded access unit rather than hanging."""
        for length in (0, 3, 11, 12, 35, 59, 60, 100):
            with self.subTest(length=length), self.assertRaises(EOFError):
                read_response(Fragmented(self.wire[:length]))


if __name__ == "__main__":
    unittest.main()
