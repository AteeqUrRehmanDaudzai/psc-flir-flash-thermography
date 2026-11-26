"""Package every decoded RGB frame and its timestamp with the Zenodo dataset."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import io
from pathlib import Path
import tempfile
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile

import av
from PIL import Image

from analyze import read_rows
from prepare_dataset import sha256


def encode_frame(rgb):
    out = io.BytesIO()
    Image.fromarray(rgb).save(out, format="PNG", compress_level=2)
    return out.getvalue()


def frame_batches(stream, size):
    batch = []
    for number, frame in enumerate(stream):
        if frame.pts is None:
            raise ValueError("A decoded frame has no presentation timestamp")
        batch.append((number, frame.pts, frame.time_base, frame.to_ndarray(format="rgb24")))
        if len(batch) == size:
            yield batch
            batch = []
    if batch:
        yield batch


def add_frames(archive, root, row, index, checksums, pool, workers):
    sample = row["sample"].lower().replace(" ", "_")
    repeat = f"repeat_{int(row['repeat']):02d}" if row["repeat"] else "uncertain"
    prefix = f"frames/config_{row['configuration']}/{sample}/{repeat}_{row['id']}"
    count = 0
    with av.open(str(root / row["file"])) as video:
        stream = video.streams.video[0]
        for batch in frame_batches(video.decode(stream), workers * 2):
            pngs = pool.map(encode_frame, (entry[3] for entry in batch))
            for (i, pts, base, _), png in zip(batch, pngs, strict=True):
                path = f"{prefix}/frame_{i:05d}.png"
                digest = hashlib.sha256(png).hexdigest()
                archive.writestr(path, png, compress_type=ZIP_STORED)
                checksums.append((path, digest))
                index.writerow([row["id"], row["configuration"], row["sample"], row["repeat"],
                                row["include"], i, pts, base.numerator, base.denominator,
                                f"{float(pts * base):.9f}", path, digest])
                count += 1
        if not count or (stream.frames and count != stream.frames):
            raise ValueError(f"Decoded frame count mismatch for {row['id']}")
    print(f"{row['id']}: {count} PNG frames", flush=True)
    return count


def package(data, output, workers):
    manifest = read_rows(data / "manifest.csv")
    files = [data / "README.md", data / "manifest.csv"]
    files.extend(data / r["file"] for r in manifest)
    for dirname in ("original", "analysis"):
        files.extend(sorted(p for p in (data / dirname).rglob("*") if p.is_file()))
    if not (data / "analysis" / "recording_metrics.csv").is_file():
        raise ValueError("Run the analysis before packaging the dataset")
    if output.exists():
        raise FileExistsError(f"Choose a new archive path: {output}")
    output.parent.mkdir(parents=True, exist_ok=True)
    index_stream = io.StringIO(newline="")
    index = csv.writer(index_stream)
    index.writerow(["id", "configuration", "sample", "repeat", "include", "frame_0based",
                    "pts", "time_base_num", "time_base_den", "pts_s", "png_path", "png_sha256"])
    checksums = []
    total = 0
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        pending = Path(tmp) / "dataset.zip"
        with ZipFile(pending, "w", allowZip64=True) as archive, ThreadPoolExecutor(workers) as pool:
            for p in files:
                name = p.relative_to(data).as_posix()
                archive.write(p, name, compress_type=ZIP_DEFLATED if p.suffix in (".csv", ".md") else ZIP_STORED)
                checksums.append((name, sha256(p)))
            for row in manifest:
                total += add_frames(archive, data, row, index, checksums, pool, workers)
            content = index_stream.getvalue().encode("utf-8")
            archive.writestr("frame_index.csv", content, compress_type=ZIP_DEFLATED)
            checksums.append(("frame_index.csv", hashlib.sha256(content).hexdigest()))
            sums = "".join(f"{digest}  {name}\n" for name, digest in sorted(checksums))
            archive.writestr("SHA256SUMS.txt", sums.encode("utf-8"), compress_type=ZIP_DEFLATED)
        with ZipFile(pending) as archive:
            if len(archive.namelist()) != len(checksums) + 1:
                raise ValueError("Unexpected member count")
            for name, digest in checksums:
                with archive.open(name) as stream:
                    if hashlib.file_digest(stream, "sha256").hexdigest() != digest:
                        raise ValueError(f"Archive checksum mismatch: {name}")
        pending.rename(output)
    print(f"{total} verified frames in {output}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--workers", type=int, default=4)
    args = parser.parse_args()
    if args.workers < 1:
        parser.error("--workers must be at least 1")
    package(args.data, args.output, args.workers)
