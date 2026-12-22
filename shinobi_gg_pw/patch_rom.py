#!/usr/bin/env python3
"""Apply an IPS patch to The G.G. Shinobi (World) (Rev 1).

Easiest use: keep this file in the same folder as the clean ROM (.gg or .zip)
and GGShinobi.ips, then double-click it, or run:

    python patch_rom.py

You can also name the files yourself:

    python patch_rom.py "my rom.gg" "my patch.ips" -o "patched.gg"

The original ROM is never changed. The patched game is saved as a new file.
Needs Python 3.8 or newer and nothing else.
"""

import argparse
import os
import sys
import zipfile
import zlib
from pathlib import Path

CLEAN_CRC = 0x30F1C984    # The G.G. Shinobi (World) (Rev 1), unmodified
PATCHED_CRC = 0xC99D51AD  # GGShinobi.gg, as made by "make build"
DEFAULT_IPS = "GGShinobi.ips"
ROM_TYPES = (".gg", ".sms")
MAX_ROM_SIZE = 16 * 1024 * 1024   # the most an IPS patch can address


class PatchError(Exception):
    """A problem to explain to the user in plain words."""


def crc32(data):
    return zlib.crc32(data) & 0xFFFFFFFF


def read_roms(path):
    """Return [(name, bytes)] for a ROM file, or for each ROM inside a zip."""
    if path.suffix.lower() != ".zip":
        return [(path.name, path.read_bytes())]
    try:
        with zipfile.ZipFile(path) as archive:
            return [
                (f"{info.filename} (inside {path.name})", archive.read(info))
                for info in archive.infolist()
                if info.filename.lower().endswith(ROM_TYPES)
                and info.file_size <= MAX_ROM_SIZE
            ]
    except (zipfile.BadZipFile, RuntimeError, NotImplementedError, zlib.error) as err:
        raise PatchError(f"Could not read {path.name}: {err}") from err


def find_clean_rom(folder):
    """Find the clean ROM by its contents, whatever the file is called."""
    files = sorted(p for p in folder.iterdir() if p.is_file())
    for wanted in (ROM_TYPES, (".zip",)):
        for path in files:
            if path.suffix.lower() not in wanted:
                continue
            try:
                roms = read_roms(path)
            except (PatchError, OSError):
                continue  # an unrelated or damaged file; keep looking
            for name, data in roms:
                if crc32(data) == CLEAN_CRC:
                    return path, name, data
    raise PatchError(
        f"No clean Rev 1 ROM found in {folder}\n"
        "Put the original .gg or .zip in that folder and try again."
    )


def load_rom(path, check):
    """Load the ROM the user named, making sure it is the right one."""
    roms = read_roms(path)
    if not roms:
        raise PatchError(f"There is no .gg or .sms ROM inside {path.name}.")
    for name, data in roms:
        if crc32(data) == CLEAN_CRC:
            return name, data
    if len(roms) > 1:
        raise PatchError(f"{path.name} holds several ROMs, and none is the clean Rev 1 ROM.")
    name, data = roms[0]
    if check:
        if crc32(data) == PATCHED_CRC:
            raise PatchError(f"{name} is already patched. Just open it in your emulator.")
        raise PatchError(
            f"{name} is not the clean Rev 1 ROM, so the patch would break it.\n"
            f"  Its CRC32:  {crc32(data):08X}\n"
            f"  Expected:   {CLEAN_CRC:08X}\n"
            "To patch it anyway, add --no-check."
        )
    return name, data


def apply_ips(rom, patch):
    """Return a patched copy of rom.

    An IPS file is "PATCH", then records, then "EOF". Each record is a 3-byte
    offset, a 2-byte size and that many new bytes. A size of 0 means a run:
    a 2-byte count and one byte to repeat. Numbers are big-endian.
    """
    if patch[:5] != b"PATCH":
        raise PatchError("That is not an IPS patch (it doesn't start with PATCH).")
    out = bytearray(rom)
    pos = 5

    def take(count):
        nonlocal pos
        chunk = patch[pos:pos + count]
        if len(chunk) != count:
            raise PatchError("The IPS file is cut short. Get a fresh copy of it.")
        pos += count
        return chunk

    while True:
        marker = take(3)
        # "EOF" is also a valid offset, so it only ends the patch when nothing
        # follows it except an optional 3-byte final size.
        if marker == b"EOF" and len(patch) - pos in (0, 3):
            break
        offset = int.from_bytes(marker, "big")
        size = int.from_bytes(take(2), "big")
        if size:
            data = take(size)
        else:
            count = int.from_bytes(take(2), "big")
            data = take(1) * count
        if offset > len(out):
            out.extend(bytes(offset - len(out)))
        out[offset:offset + len(data)] = data

    if len(patch) - pos == 3:
        del out[int.from_bytes(take(3), "big"):]
    return bytes(out)


def run(argv):
    parser = argparse.ArgumentParser(description="Apply an IPS patch to The G.G. Shinobi (Rev 1).")
    parser.add_argument("files", nargs="*", type=Path, metavar="FILE",
                        help="the ROM (.gg, .sms or .zip) and/or the .ips patch, in any order")
    parser.add_argument("-o", "--output", type=Path, help="where to save the patched ROM")
    parser.add_argument("--no-check", action="store_true",
                        help="allow a ROM other than the clean Rev 1 one")
    args = parser.parse_args(argv)

    folder = Path(__file__).resolve().parent
    patches = [p for p in args.files if p.suffix.lower() == ".ips"]
    roms = [p for p in args.files if p.suffix.lower() != ".ips"]
    if len(patches) > 1 or len(roms) > 1:
        raise PatchError("Give at most one ROM and one .ips file. Put quotes around names with spaces.")

    ips_path = patches[0] if patches else folder / DEFAULT_IPS
    patch = ips_path.read_bytes()
    if roms:
        rom_path = roms[0]
        rom_name, rom = load_rom(rom_path, not args.no_check)
    else:
        rom_path, rom_name, rom = find_clean_rom(folder)

    out_path = args.output or rom_path.with_name(f"{ips_path.stem} (patched).gg")
    if out_path.resolve() in (rom_path.resolve(), ips_path.resolve()):
        raise PatchError("The output can't replace the original ROM or the patch. Pick another name.")

    result = apply_ips(rom, patch)
    if result == rom:
        raise PatchError("The patch didn't change anything, so no file was saved.")
    out_path.write_bytes(result)

    print(f"ROM:    {rom_name}")
    print(f"Patch:  {ips_path.name}")
    print(f"Saved:  {out_path.resolve()}")
    if crc32(result) == PATCHED_CRC:
        print("Check:  OK, identical to the known good GGShinobi.gg build")
    else:
        print(f"Check:  CRC32 {crc32(result):08X}, not the known good build "
              f"({PATCHED_CRC:08X}).\n        That is normal if you changed the patch.")


def main():
    status = 0
    try:
        run(sys.argv[1:])
    except FileNotFoundError as err:
        print(f"File not found: {err.filename}")
        status = 1
    except (PatchError, OSError) as err:
        print(err)
        status = 1
    # Keep the window open after a double-click or drag and drop on Windows.
    if os.name == "nt" and "PROMPT" not in os.environ and sys.stdin and sys.stdin.isatty():
        input("\nPress Enter to close.")
    return status


if __name__ == "__main__":
    sys.exit(main())
