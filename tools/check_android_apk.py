"""Reject partially populated Android ABIs before shipping a universal Flutter APK."""
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

# ELF class and e_machine for little-endian Android targets.
TARGETS = {"armeabi-v7a": (1, 40), "arm64-v8a": (2, 183), "x86_64": (2, 62)}


def check(apk):
    problems = []
    with zipfile.ZipFile(apk) as archive, tempfile.TemporaryDirectory() as directory:
        libs = {abi: set() for abi in TARGETS}
        path = Path(directory) / "native.so"
        for entry in archive.namelist():
            if not entry.startswith("lib/") or not entry.endswith(".so"):
                continue
            _, abi, name = entry.split("/")
            if abi not in TARGETS:
                problems.append(f"unexpected ABI {abi}")
                continue
            libs[abi].add(name)
            data = archive.read(entry)
            if (data[:4] != b"\x7fELF" or len(data) < 20 or data[5] != 1
                    or (data[4], int.from_bytes(data[18:20], "little")) != TARGETS[abi]):
                problems.append(f"{entry}: wrong native architecture")
                continue
            if abi == "armeabi-v7a":
                continue
            path.write_bytes(data)
            headers = subprocess.check_output(["readelf", "-lW", path], text=True)
            alignments = [int(line.split()[-1], 16) for line in headers.splitlines()
                          if line.strip().startswith("LOAD ")]
            if not alignments or min(alignments) < 16384:
                problems.append(f"{entry}: incompatible with 16 KiB pages")
        for abi, names in libs.items():
            missing = {"libflutter.so", "libapp.so", "libdatastore_shared_counter.so"} - names
            if missing:
                problems.append(f"{abi}: missing {', '.join(sorted(missing))}")
    for message in problems:
        print(f"{apk}: {message}", file=sys.stderr)
    if not problems:
        print(f"{apk}: complete native libraries for {', '.join(TARGETS)}")
    return not problems


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("Expected at least one APK")
    sys.exit(0 if all([check(apk) for apk in sys.argv[1:]]) else 1)
