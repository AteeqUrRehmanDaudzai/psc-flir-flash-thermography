"""Generate the three paper figures from recording-level and frame-level outputs."""
import argparse
from pathlib import Path

import av
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D
from matplotlib.patches import Rectangle
import numpy as np

from analyze import read_rows, REFERENCE_ROI, SAMPLE_ROI, SAMPLES

COLORS = ("#00728c", "#cf5b26")
LABELS = ("High setting", "Low setting")
REPEAT_STYLES = ("-", "--", ":")


def save(fig, folder, name):
    fig.savefig(folder / (name + ".png"), dpi=320, bbox_inches="tight", facecolor="white")
    fig.savefig(folder / (name + ".pdf"), bbox_inches="tight", facecolor="white",
                metadata={"CreationDate": None, "ModDate": None})
    plt.close(fig)


def frame_examples(data, folder, metrics, traces):
    fig, axes = plt.subplots(2, 2, figsize=(6.9, 4.8), layout="constrained")
    for row, file_id in enumerate(("FLIR0626", "FLIR0648")):
        m = next(r for r in metrics if r["id"] == file_id)
        rel = np.array([float(r["time_rel_s"]) for r in traces[file_id]])
        targets = [int(np.argmin(abs(rel + 1))), int(np.argmin(abs(rel - float(m["peak_time_rel_s"]))))]
        with av.open(str(data / "recordings" / (file_id + ".mp4"))) as c:
            for i, frame in enumerate(c.decode(video=0)):
                if i in targets:
                    col = targets.index(i)
                    ax = axes[row, col]
                    ax.imshow(frame.to_ndarray(format="rgb24"))
                    for rect, color, style in ((REFERENCE_ROI, "#ffffff", "--"), (SAMPLE_ROI, "#00ff9d", "-")):
                        x, y, w, h = rect
                        ax.add_patch(Rectangle((x-0.5, y-0.5), w, h, fill=False, edgecolor=color,
                                               lw=1.5, linestyle=style))
                    phase = "Pre-flash" if col == 0 else "Sample peak"
                    ax.set_title(f"{LABELS[row]}  /  {phase}  ({rel[i]:+.2f} s)", fontsize=10)
                    ax.set_axis_off()
                if i >= max(targets):
                    break
    save(fig, folder, "figure_1_video_regions")


def signal_curves(folder, metrics, traces):
    fig, axes = plt.subplots(2, 4, sharex=True, sharey="row", figsize=(9, 4.4), layout="constrained")
    for m in metrics:
        i, j = int(m["configuration"]) - 1, SAMPLES.index(m["sample"])
        rows = traces[m["id"]]
        xy = np.array([(float(r["time_rel_s"]), float(r["delta_gray"])) for r in rows])
        xy = xy[(xy[:, 0] >= -0.65) & (xy[:, 0] <= 1.55)]
        axes[i, j].plot(*xy.T, color=COLORS[i], ls=REPEAT_STYLES[int(m["repeat"])-1], lw=1.25)
    for i in range(2):
        for j, ax in enumerate(axes[i]):
            ax.axvline(0, color="#6b7479", lw=0.7, zorder=0)
            ax.axhline(0, color="#c1c7ca", lw=0.6, zorder=0)
            ax.set_xlim(-0.55, 1.5)
            ax.set_xticks([-0.5, 0, 0.5, 1, 1.5])
            if i == 0:
                ax.set_title(SAMPLES[j], fontsize=10, weight="bold")
        axes[i, 0].set_ylabel(LABELS[i] + "\nΔ gray level")
    fig.supxlabel("Time from visible-reference crossing (s)", fontsize=10)
    fig.legend(handles=[Line2D([], [], color="#26343a", ls=style, label=f"Repeat {n}")
                        for n, style in enumerate(REPEAT_STYLES, 1)],
               loc="outside upper center", ncol=3, frameon=False, fontsize=8.5)
    save(fig, folder, "figure_2_aligned_signals")


def recording_comparison(folder, metrics):
    fig, axes = plt.subplots(1, 2, figsize=(8.1, 3.25), layout="constrained")
    for ax, key, title in zip(axes, ("peak_delta_gray", "late_delta_gray"),
                              ("A   Flash-associated peak", "B   Median at 0.50–1.00 s")):
        for j, name in enumerate(SAMPLES):
            for i, marker in enumerate(("o", "^")):
                rows = sorted((r for r in metrics if r["sample"] == name and int(r["configuration"]) == i+1),
                              key=lambda r: int(r["repeat"]))
                values = [float(r[key]) for r in rows]
                center = j + (-0.16 if i == 0 else 0.16)
                ax.scatter(center + np.array([-0.045, 0, 0.045]), values, c=COLORS[i],
                           marker=marker, s=29, zorder=3, edgecolors="white", linewidths=0.45)
                ax.hlines(np.mean(values), center-0.11, center+0.11, color=COLORS[i], lw=1.7)
        ax.set_title(title, fontsize=10, loc="left", weight="bold")
        ax.set_xticks(range(4), ["Glass", "ITO", "Semi-\ntransparent", "Opaque"])
        ax.set_xlim(-0.45, 3.45)
        ax.set_ylabel("Δ gray level")
        ax.axhline(0, color="#8a979b", lw=0.65)
    fig.legend(handles=[Line2D([], [], color=c, marker=m, ls="none", label=l)
                        for c, m, l in zip(COLORS, ("o", "^"), LABELS)],
               loc="outside upper center", ncol=2, frameon=False, fontsize=9)
    save(fig, folder, "figure_3_recording_comparison")


def draw(data, out):
    plt.rcParams.update({"font.size": 9, "axes.spines.right": False, "axes.spines.top": False,
                         "axes.edgecolor": "#637078", "axes.labelcolor": "#24333b",
                         "xtick.color": "#34434a", "ytick.color": "#34434a", "pdf.fonttype": 42})
    metrics = read_rows(out / "recording_metrics.csv")
    traces = {r["id"]: [] for r in metrics}
    for r in read_rows(out / "frame_signals.csv"):
        traces[r["id"]].append(r)
    folder = out / "figures"
    folder.mkdir(exist_ok=True)
    frame_examples(data, folder, metrics, traces)
    signal_curves(folder, metrics, traces)
    recording_comparison(folder, metrics)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    draw(args.data, args.out)
