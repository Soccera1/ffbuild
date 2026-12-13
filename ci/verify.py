"""Inspect packaged binaries without executing them on the release runner."""

import struct
import sys
import tarfile
import zipfile
from pathlib import Path


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_elf(stream, machine):
    header = stream.read(20)
    require(header[:4] == b"\x7fELF" and header[5] == 1, "Expected little-endian ELF")
    require(int.from_bytes(header[18:20], "little") == machine, "Wrong ELF CPU")


def check_pe(stream, machine):
    header = stream.read(65536)
    offset = struct.unpack_from("<I", header, 60)[0]
    require(header[offset:offset + 4] == b"PE\0\0", "Missing PE header")
    require(struct.unpack_from("<H", header, offset + 4)[0] == machine, "Wrong PE CPU")
    optional = offset + 24
    require(struct.unpack_from("<H", header, optional)[0] == 0x20B, "Expected PE32+")
    # IMAGE_DIRECTORY_ENTRY_SECURITY is the fifth PE32+ data directory.
    certificate = struct.unpack_from("<II", header, optional + 112 + 4 * 8)
    require(certificate == (0, 0), "Unexpected Authenticode certificate")


def check_ios(archive):
    require(not any("/_CodeSignature/" in path for path in archive.namelist()),
            "Unexpected app signature")
    with archive.open("Payload/Client.app/Client") as stream:
        magic, cpu, _, _, count, _, _, _ = struct.unpack("<8I", stream.read(32))
        require((magic, cpu) == (0xFEEDFACF, 0x100000C), "Expected arm64 Mach-O")
        for _ in range(count):
            command, size = struct.unpack("<II", stream.read(8))
            require(command != 0x1D, "Unexpected Mach-O signature")
            require(size >= 8, "Invalid Mach-O load command")
            stream.read(size - 8)


def verify(path):
    platform, arch = path.name.split(".", 1)[0].split("-", 2)[1:]
    if platform == "linux":
        with tarfile.open(path, "r|xz") as archive:
            for member in archive:
                if member.isfile() and member.name.endswith("/firefox"):
                    check_elf(archive.extractfile(member), {"amd64": 62, "aarch64": 183}[arch])
                    return
        raise ValueError("Missing Firefox executable")
    if platform == "macos":
        # The macOS builder checks the app with lipo and otool before imaging.
        with path.open("rb") as stream:
            stream.seek(-512, 2)
            require(stream.read(4) == b"koly", "Expected a UDIF disk image")
        return
    with zipfile.ZipFile(path) as archive:
        if platform == "windows":
            for binary in ("firefox.exe", "xul.dll"):
                with archive.open("firefox/" + binary) as stream:
                    check_pe(stream, {"amd64": 0x8664, "aarch64": 0xAA64}[arch])
        elif platform == "android":
            with archive.open(f"lib/{arch}/libxul.so") as stream:
                check_elf(stream, {"arm64-v8a": 183, "armeabi-v7a": 40, "x86_64": 62}[arch])
            require(not any(name.upper().endswith((".RSA", ".DSA", ".EC", ".SF"))
                            for name in archive.namelist() if name.startswith("META-INF/")),
                    "Unexpected JAR signature")
            with path.open("rb") as stream:
                stream.seek(archive.start_dir - 16)
                require(stream.read(16) != b"APK Sig Block 42", "Unexpected APK signature")
        elif platform == "ios":
            check_ios(archive)
        else:
            raise ValueError(f"Unknown platform {platform}")


if __name__ == "__main__":
    for filename in sys.argv[1:]:
        verify(Path(filename))
        print(f"Verified {filename}")
