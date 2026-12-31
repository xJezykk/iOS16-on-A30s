import struct
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import mkadt


def find_node(root, name):
    if root.name == name:
        return root
    for child in root.children:
        found = find_node(child, name)
        if found:
            return found
    return None


class A30sADTTests(unittest.TestCase):
    def test_keeps_confirmed_memory_storage_and_display(self):
        root = mkadt.build(seed=bytes(64))
        chosen = find_node(root, "chosen")
        framebuffer = find_node(root, "sweet-fbcon")

        self.assertEqual(struct.unpack("<Q", chosen.prop("dram-base"))[0], 0x880000000)
        self.assertEqual(struct.unpack("<Q", chosen.prop("dram-size"))[0], 0x80000000)
        self.assertEqual(struct.unpack("<2Q", framebuffer.prop("reg")),
                         (0xEC000000, 0x1400000))
        self.assertEqual(struct.unpack("<I", framebuffer.prop("width"))[0], 720)
        self.assertEqual(struct.unpack("<I", framebuffer.prop("height"))[0], 1560)
        self.assertEqual(struct.unpack("<I", framebuffer.prop("stride"))[0], 2880)
        self.assertEqual(struct.unpack("<QI", framebuffer.prop("trigger")),
                         (0x14860070, 0x1281))
        self.assertEqual(struct.unpack("<2Q", find_node(root, "a40-mmc").prop("reg")),
                         (0x13500000, 0x2000))

    def test_keeps_dts_confirmed_keys_and_omits_a40_touch(self):
        root = mkadt.build(seed=bytes(64))
        keys = find_node(root, "a40-keys")

        self.assertIsNotNone(keys)
        self.assertEqual(struct.unpack("<2Q", keys.prop("reg")),
                         (0x11CB0060, 0x20))
        self.assertIsNone(find_node(root, "a40-touch"))


if __name__ == "__main__":
    unittest.main()
