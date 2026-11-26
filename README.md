# FLIR flash thermography of perovskite samples and reference substrates

This repository reproduces the paper figures and tables from 24 FLIR display recordings of bare glass, an indium tin oxide (ITO) reference, semitransparent perovskite and opaque perovskite. Each sample type was recorded three times at each of two flash settings. The acquisition log flags an additional recording, FLIR0638, as uncertain. Its manifest row retains the file and its exclusion reason.

## Reproduce the analysis

Use Python 3.12. Install the pinned packages in a virtual environment. Unzip the companion dataset before running the analysis. In the commands below, `dataset` is the extracted directory containing `manifest.csv` and `recordings/`. The dataset is being prepared for a separate Zenodo deposit.

```sh
python -m venv .venv
# Activate the virtual environment for your shell, then run
python -m pip install -r requirements.txt
python analyze.py --data dataset --out reproduced
```

The command decodes the 24 included MP4s. It generates `frame_signals.csv`, `recording_metrics.csv`, `group_summary.csv` and three figures in both PNG and vector PDF. To redraw the figures using the archived tables, run the following command with the extracted dataset. Use a copy of the analysis folder if you want to preserve the archived graphics.

```sh
python figures.py --data dataset --out dataset/analysis
```

## Signal and timing

The files contain the camera's rendered 640 × 480 display. The analysis computes a spatial mean of decoded RGB values and applies luma weights of 0.299, 0.587 and 0.114. The rectangular regions are the intersections of the corresponding regions in the two original flash-analysis workbooks. In zero-based pixels, the sample rectangle starts at (183, 138) and measures 270 × 196. The visible-reference rectangle starts at (19, 142) and measures 123 × 204. Both are fixed for every recording.

Each frame uses its MP4 presentation timestamp. The visible-reference baseline is the median in the first 2 s of the video stream. Time zero is the first frame at or above the midpoint between this baseline and the maximum visible-reference value in that recording. The sample baseline is its median from −1.50 to −0.50 s. The flash-associated peak is the largest baseline-subtracted sample gray level from −0.25 to +0.50 s. The window includes frames before the reference crossing to accommodate timing differences between the visible and false-color regions of the composite display. A second endpoint is the median baseline-subtracted sample gray level from +0.50 to +1.00 s. All endpoint windows include their boundaries. The calculations use original frames without smoothing, interpolation or per-recording peak normalization.

The unit is a decoded display gray level. The 20–50 °C acquisition range is a camera setting. The signal can include reflected flash light as well as sample response. Timing is resolved at the video frame scale. Group means and sample standard deviations describe the three repeated recordings of each condition. Separate device identities and a radiometric calibration are unavailable in the acquisition log.

## Acquisition and original MATLAB material

Configuration 1 used yellow coarse level 8 and green fractional level 1/1. Configuration 2 used yellow 4 and green 1/16, with the sample order reversed. The log specifies a five-minute wait between tests.

The `matlab/` directory contains the two original scripts associated with the configuration-specific legacy CSV exports. `FLIR_Final_Flash_Thermal_Analysis_max_correct.m` uses one manually selected ROI for configuration 1. `untitled3.m` uses configuration selection and per-sample ROIs. Select configuration 2 to inspect the corresponding workflow. Both scripts expect the MP4s in the MATLAB working directory and prompt for ROI selection. The archived ROI tables document the historical selections. The Python workflow above reproduces the new analysis without manual ROI selection.

## Preparing video-only files from the laboratory folder

For maintainers with the original final-test folder, the following command copies the documented configuration exports, experimental log and two primary flash-analysis workbooks. It remuxes the 25 final recordings with video only and checks the H.264 payload and presentation/decode timestamps of every packet against the source. The manifest includes SHA-256 digests for source and released files. Use a fresh destination directory.

```sh
python prepare_dataset.py --source "Final Tests Max and Min Glass ITO ST Opaque" --data dataset
```

## Export all frames and build the Zenodo archive

The release archive includes 10,527 full-resolution RGB PNGs from all 25 final-series videos. The 24 analyzed recordings account for 9,991 frames. The uncertain additional recording contributes 536. The top-level frame index records the original integer presentation timestamp and rational time base, the zero-based frame number, inclusion flag, relative PNG path and SHA-256 checksum. Images are grouped under `frames/config_<number>/<sample>/<repeat_or_uncertain>_<recording_id>/`.

To rebuild the archive from the unpacked dataset, use a new output path. The packager reads the recordings, metadata and analysis, decodes every frame into an RGB PNG and verifies each archived file against its SHA-256 digest. It skips the previously exported frame folders and rebuilds them directly from the MP4s.

```sh
python package_release.py --data dataset --output PSC_FLIR_flash_dataset_v1.1.0.zip
```
