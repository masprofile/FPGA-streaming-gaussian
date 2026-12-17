"""Generate reference frames, run the HDL regression, and export demo pixels."""

import argparse
from pathlib import Path
import random
import shutil
import struct
import subprocess
import zlib


ROOT = Path(__file__).resolve().parents[1]
KERNEL = ((1, 2, 1), (2, 4, 2), (1, 2, 1))


def frames(width, height):
    rng = random.Random(2028)
    shapes = []
    for y in range(height):
        for x in range(width):
            u, v = x / width, y / height
            if 0.12 < u < 0.43 and 0.22 < v < 0.76:
                level = 168
            elif (u - 0.71) ** 2 + (v - 0.50) ** 2 < 0.15 ** 2:
                level = 222
            else:
                level = 52
            shapes.append(max(0, min(255, level + rng.randint(-65, 65))))

    size = width * height
    impulse = [0] * size
    impulse[(height // 2) * width + width // 2] = 255
    checkerboard = [255 * ((x + y) % 2) for y in range(height) for x in range(width)]
    noise = [rng.randrange(256) for _ in range(size)]
    return [shapes, [0] * size, [255] * size, impulse, checkerboard, noise]


def gaussian(frame, width, height):
    return [
        (sum(
            KERNEL[ky][kx] * frame[(y + ky - 1) * width + x + kx - 1]
            for ky in range(3)
            for kx in range(3)
        ) + 8) // 16
        for y in range(1, height - 1)
        for x in range(1, width - 1)
    ]


def write_hex(path, values):
    path.write_text("".join(f"{value:02x}\n" for value in values), encoding="ascii")


def write_gray_png(path, pixels, width, height, scale=6):
    def chunk(kind, data):
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data)))

    scanlines = bytearray()
    for y in range(height):
        row = pixels[y * width:(y + 1) * width]
        expanded = bytes(value for value in row for _ in range(scale))
        scanlines.extend((b"\0" + expanded) * scale)
    header = struct.pack(">IIBBBBB", width * scale, height * scale, 8, 0, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
                     + chunk(b"IDAT", zlib.compress(scanlines)) + chunk(b"IEND", b""))


def run_simulation(width, height, tools, trace):
    iverilog, vvp = tools
    work = ROOT / "build" / f"{width}x{height}"
    work.mkdir(parents=True, exist_ok=True)
    inputs = frames(width, height)
    write_hex(work / "stimulus.hex", (p for frame in inputs for p in frame))
    write_hex(work / "golden.hex", (
        p for frame in inputs for p in gaussian(frame, width, height)
    ))

    subprocess.run([
        iverilog, "-g2012", "-Wall", "-s", "tb_gaussian",
        f"-Ptb_gaussian.WIDTH={width}", f"-Ptb_gaussian.HEIGHT={height}",
        "-o", "sim.vvp", str(ROOT / "rtl" / "gaussian_stream.v"),
        str(ROOT / "tb" / "tb_gaussian.sv"),
    ], cwd=work, check=True)
    subprocess.run([vvp, "sim.vvp", *(["+vcd"] if trace else [])], cwd=work, check=True)
    output = (work / "demo_output.hex").read_text(encoding="ascii").splitlines()
    write_gray_png(work / "input.png", inputs[0], width, height)
    write_gray_png(work / "filtered.png", [int(p, 16) for p in output],
                   width - 2, height - 2)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--vcd", action="store_true", help="also write VCD waveforms")
    args = parser.parse_args()
    tools = (shutil.which("iverilog"), shutil.which("vvp"))
    if not all(tools):
        parser.error("Icarus Verilog (iverilog and vvp) must be on PATH")
    for width, height in ((48, 32), (11, 7), (3, 3)):
        run_simulation(width, height, tools, args.vcd)


if __name__ == "__main__":
    main()
