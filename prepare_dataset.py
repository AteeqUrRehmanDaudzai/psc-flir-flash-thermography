"""Curate video-only copies of the final series from the acquisition folder."""
import argparse
import hashlib
from itertools import zip_longest
from pathlib import Path
import shutil

import av

from analyze import SAMPLES, write_rows


def identity(number):
    if number <= 638:
        group = min((number - 626) // 3, 3)
        return 1, SAMPLES[group], (number - 626) % 3 + 1 if number < 638 else ""
    return 2, SAMPLES[3 - (number - 639) // 3], (number - 639) % 3 + 1


def packet_identity(container):
    video = container.streams.video[0]
    for packet in container.demux(video):
        if packet.size:
            yield (packet.pts * packet.time_base, packet.dts * packet.time_base,
                   hashlib.sha256(bytes(packet)).digest())


def video_only(source, target):
    with av.open(str(source)) as src, av.open(str(target), "w") as dest:
        video = src.streams.video[0]
        out = dest.add_stream_from_template(video)
        for packet in src.demux(video):
            if packet.dts is not None:
                packet.stream = out
                dest.mux(packet)
    with av.open(str(source)) as src, av.open(str(target)) as dest:
        if len(dest.streams) != 1 or any(a != b for a, b in zip_longest(
                packet_identity(src), packet_identity(dest))):
            raise ValueError(f"Video payload or timing mismatch: {source}")


def sha256(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def prepare(source, data):
    recordings = data / "recordings"
    recordings.mkdir(parents=True, exist_ok=True)
    rows = []
    for number in range(626, 651):
        stem = f"FLIR{number:04d}"
        src = source / (stem + ".mp4")
        dest = recordings / src.name
        if src.resolve() == dest.resolve():
            raise ValueError("Choose a separate output directory")
        video_only(src, dest)
        cfg, sample, repeat = identity(number)
        rows.append(dict(id=stem, configuration=cfg, sample=sample, repeat=repeat,
                         yellow_setting=8 if cfg == 1 else 4, green_setting="1/1" if cfg == 1 else "1/16",
                         include="no" if number == 638 else "yes",
                         reason="Optional / uncertain in acquisition log" if number == 638 else "Logged repetition",
                         file=f"recordings/{dest.name}", source_sha256=sha256(src),
                         release_sha256=sha256(dest)))
    write_rows(data / "manifest.csv", rows)
    original = data / "original"
    original.mkdir(exist_ok=True)
    shutil.copyfile(source / "Experimental Setup.docx", original / "Experimental Setup.docx")
    for cfg in (1, 2):
        folder = f"results_config_{cfg}"
        (original / folder).mkdir(exist_ok=True)
        for path in sorted((source / folder).glob("*.csv")):
            shutil.copyfile(path, original / folder / path.name)
        book_folder = "results_frame_rate_flash" if cfg == 1 else "results_frame_rate_flash2"
        (original / book_folder).mkdir(exist_ok=True)
        book = Path(book_folder) / "config1_frame_rate_flash_results.xlsx"
        shutil.copyfile(source / book, original / book)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--data", required=True, type=Path)
    args = parser.parse_args()
    prepare(args.source, args.data)
