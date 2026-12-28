#!/usr/bin/env python3
"""Checks in a built libcef.so (arm64, with its symbol table) that the patches
of patches/ are compiled in.

    check-patches.py <libcef.so> <name.patch>...

Each patch has a check below, on which functions the patched function calls. A
patch without a check, a function that is not found or calls that are not as
expected all fail: when a new Chromium changes the code around a patch, look at
the function and update the check rather than drop it.
"""

import mmap
import os
import struct
import sys

SHT_SYMTAB = 2
STT_FUNC = 2
EM_AARCH64 = 183


class Library:
    def __init__(self, data):
        self.data = data
        if data[:6] != b"\x7fELF\x02\x01" or struct.unpack_from("<H", data, 18)[0] != EM_AARCH64:
            sys.exit("Not a little-endian AArch64 ELF file.")
        offset, = struct.unpack_from("<Q", data, 0x28)
        size, count = struct.unpack_from("<HH", data, 0x3A)
        # name, type, flags, addr, offset, size, link, info, addralign, entsize
        self.sections = [struct.unpack_from("<IIQQQQIIQQ", data, offset + i * size) for i in range(count)]
        self.functions = []  # (name, address, size, section)
        self.names = {}  # address: names
        for section in self.sections:
            if section[1] == SHT_SYMTAB:
                self.read_symbols(section)
        if not self.functions:
            sys.exit("No symbol table: nothing can be checked.")

    def read_symbols(self, table):
        strings = self.sections[table[6]][4]
        raw = self.data[table[4]:table[4] + table[5]]
        for name, info, _, section, address, size in struct.iter_unpack("<IBBHQQ", raw):
            if info & 15 != STT_FUNC or not section:
                continue
            start = strings + name
            text = self.data[start:self.data.find(b"\0", start)].decode("ascii", "replace")
            self.functions.append((text, address, size, section))
            self.names.setdefault(address, []).append(text)

    def calls(self, prefix):
        """The names of what the one function whose name starts so calls (bl, b)."""
        found = [f for f in self.functions if f[0].startswith(prefix)]
        if len(found) != 1:
            sys.exit("::error::%d functions %s*, expected one." % (len(found), prefix))
        _, address, size, index = found[0]
        section = self.sections[index]
        start = section[4] + address - section[3]
        called = []
        for i, (word,) in enumerate(struct.iter_unpack("<I", self.data[start:start + size])):
            if word & 0x7C000000 != 0x14000000:
                continue
            jump = word & 0x3FFFFFF
            if jump & 0x2000000:
                jump -= 0x4000000
            target = address + 4 * (i + jump)
            if not address <= target < address + size:
                called.append(" ".join(self.names.get(target, ["?"])))
        return called


def bt709(library):
    # Unpatched, it asks for the range twice: before it picks BT.709, which the
    # patch removes, and to set the range itself.
    calls = library.calls("_ZN2ui22NativePixmapEGLBinding26InitializeFromNativePixmapE")
    count = sum("_ZNK3gfx10ColorSpace10GetRangeIDEv" in c for c in calls)
    return count == 1, "InitializeFromNativePixmap calls GetRangeID %d time(s), expected 1" % count


def folder_upload(library):
    # Patched, the dialog is unreachable and the files go straight on.
    calls = library.calls("_ZN16FileSelectHelper10OnListDoneE")
    dialog = sum("CreateConfirmationDialog" in c or "ShowTabModal" in c for c in calls)
    direct = sum("PerformContentAnalysisIfNeeded" in c for c in calls)
    return dialog == 0 and direct > 0, (
        "OnListDone calls the dialog %d time(s), expected 0, and PerformContentAnalysisIfNeeded %d, expected 1 or more"
        % (dialog, direct))


CHECKS = {"bt709.patch": bt709, "folder-upload.patch": folder_upload}


def main(argv):
    if len(argv) < 3:
        sys.exit("usage: check-patches.py <libcef.so> <name.patch>...")
    failed = False
    with open(argv[1], "rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data:
        library = Library(data)
        for name in map(os.path.basename, argv[2:]):
            if name not in CHECKS:
                print("::error::%s has no check in scripts/check-patches.py." % name)
                failed = True
                continue
            good, why = CHECKS[name](library)
            print("%s%s: %s." % ("In libcef.so: " if good else "::error::Not in libcef.so: ", name, why))
            failed |= not good
    return failed


if __name__ == "__main__":
    sys.exit(main(sys.argv))
