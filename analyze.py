"""Reproduce the FLIR display-signal analysis from the release MP4s."""
import argparse
import csv
from pathlib import Path

import av
import numpy as np


# Zero-based (left, top, width, height). Each rectangle is the intersection
# of the two corresponding MATLAB workbook ROIs, converted from one-based.
SAMPLE_ROI = (183, 138, 270, 196)
REFERENCE_ROI = (19, 142, 123, 204)
SAMPLES = ["Glass", "ITO", "Semitransparent PVK", "Opaque PVK"]


def read_rows(path):
    with path.open(encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))


def write_rows(path, rows):
    with path.open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)


def roi_mean(rgb, rect):
    x, y, w, h = rect
    # Average channels before applying the linear luma weights.
    return float(rgb[y:y+h, x:x+w].mean(axis=(0, 1)) @ [0.299, 0.587, 0.114])


def extract(path):
    rows = []
    with av.open(str(path)) as movie:
        stream = movie.streams.video[0]
        if (stream.width, stream.height) != (640, 480):
            raise ValueError(f"{path}: expected the 640 x 480 FLIR display layout")
        for frame in movie.decode(stream):
            rgb = frame.to_ndarray(format="rgb24")
            rows.append((float(frame.pts * frame.time_base), roi_mean(rgb, SAMPLE_ROI),
                         roi_mean(rgb, REFERENCE_ROI)))
    arr = np.asarray(rows)
    if len(arr) < 2 or not np.isfinite(arr).all() or np.any(np.diff(arr[:, 0]) <= 0):
        raise ValueError(f"{path}: invalid video timestamps or signal")
    return arr.T


def measure(time, sample, reference):
    initial = np.median(reference[time < time[0] + 2])
    threshold = initial + 0.5 * (reference.max() - initial)
    trigger = np.flatnonzero(reference >= threshold)[0]
    rel = time - time[trigger]
    base = (rel >= -1.5) & (rel <= -0.5)
    peak = (rel >= -0.25) & (rel <= 0.50)
    late = (rel >= 0.50) & (rel <= 1.00)
    if min(base.sum(), peak.sum(), late.sum()) < 3 or trigger == 0:
        raise ValueError("Insufficient baseline or response window around the reference flash")
    baseline = np.median(sample[base])
    delta = sample - baseline
    peak_index = np.flatnonzero(peak)[np.argmax(delta[peak])]
    metrics = dict(n_frames=len(time), first_pts_s=time[0], last_pts_s=time[-1],
                   mean_fps=(len(time)-1)/(time[-1]-time[0]),
                   trigger_frame_0based=trigger, trigger_pts_s=time[trigger],
                   reference_threshold_gray=threshold, sample_baseline_gray=baseline,
                   peak_delta_gray=delta[peak_index], peak_time_rel_s=rel[peak_index],
                   late_delta_gray=np.median(delta[late]), n_baseline=base.sum(),
                   n_peak_window=peak.sum(), n_late_window=late.sum())
    return rel, delta, metrics


def summarize(metrics):
    rows = []
    for config in ("1", "2"):
        for sample in SAMPLES:
            group = [r for r in metrics if r["configuration"] == config and r["sample"] == sample]
            if sorted(r["repeat"] for r in group) != ["1", "2", "3"]:
                raise ValueError(f"Expected repeats 1, 2, 3 for {config} / {sample}")
            row = dict(configuration=config, sample=sample, n_recordings=len(group))
            for key in ("peak_delta_gray", "late_delta_gray"):
                v = [r[key] for r in group]
                row.update({f"{key}_mean": np.mean(v), f"{key}_sd": np.std(v, ddof=1),
                            f"{key}_min": min(v), f"{key}_max": max(v)})
            rows.append(row)
    return rows


def run(data, out):
    selected = [r for r in read_rows(data / "manifest.csv") if r["include"] == "yes"]
    if len(selected) != 24 or len({r["id"] for r in selected}) != 24:
        raise ValueError("Expected 24 unique included recordings")
    out.mkdir(parents=True, exist_ok=True)
    traces, metrics = [], []
    for r in selected:
        time, sample, reference = extract(data / r["file"])
        rel, delta, m = measure(time, sample, reference)
        metrics.append({k: r[k] for k in ("id", "configuration", "sample", "repeat")} | m)
        for j in range(len(time)):
            traces.append(dict(id=r["id"], frame_0based=j, pts_s=time[j], time_rel_s=rel[j],
                               sample_gray=sample[j], reference_gray=reference[j], delta_gray=delta[j]))
        print(r["id"], r["sample"], f"peak {m['peak_delta_gray']:.3f}", flush=True)
    groups = summarize(metrics)
    write_rows(out / "group_summary.csv", groups)
    write_rows(out / "recording_metrics.csv", metrics)
    write_rows(out / "frame_signals.csv", traces)
    from figures import draw
    draw(data, out)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", required=True, type=Path, help="Unpacked dataset directory")
    parser.add_argument("--out", required=True, type=Path, help="Directory for reproducible outputs")
    args = parser.parse_args()
    run(args.data, args.out)
