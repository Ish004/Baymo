#!/usr/bin/env python3
"""Export real pediatric ECG strips for the vest simulator.

These are the same recordings the ecg-test vest simulator looped (P00001, P01091,
P01245), plus a normal tracing and other rhythm types from the same dataset.
Each file is a calibrated vest CSV: Lead_*_raw columns in millivolts, with the
sample rate in the header, so VestExport reads the amplitude as given.

The waveform files stay outside the app. Point --records at the extracted
Child_ecg tree (pediatric_ecg_tools/data/Child_ecg).
"""

import argparse
import array
import csv
import re
from pathlib import Path

LEADS = ["I", "II", "III", "AVR", "AVL", "AVF", "V1"]
COLUMN = {
    "I": "Lead_I_raw",
    "II": "Lead_II_raw",
    "III": "Lead_III_raw",
    "AVR": "Lead_aVR_raw",
    "AVL": "Lead_aVL_raw",
    "AVF": "Lead_aVF_raw",
    "V1": "Lead_V1_raw",
}

# (output filename stem, record id, short label shown as the device)
CATALOG = [
    ("Normal ECG", "P00011_E01", "Normal ECG"),
    ("Sinus arrhythmia", "P00023_E01", "Otherwise normal ECG, sinus arrhythmia"),
    ("Sinus bradycardia", "P00014_E01", "Sinus bradycardia"),
    ("First-degree AV block", "P00005_E01", "First-degree AV block"),
    ("Atrial fibrillation", "P00376_E02", "Atrial fibrillation"),
    ("Atrial flutter", "P00915_E01", "Atrial flutter"),
    ("Supraventricular tachycardia", "P00149_E02", "Supraventricular tachycardia"),
    ("Ventricular premature complexes", "P00029_E01", "Ventricular premature complexes"),
    ("Ventricular tachycardia", "P00008_E02", "Ventricular tachycardia"),
    # The three strips bundled with ecg-test/vest-sim.
    ("P00001 ventricular septal defect", "P00001_E01", "Ventricular septal defect"),
    ("P01091 abnormal Q wave", "P01091_E01", "Abnormal Q wave, sinus tachycardia"),
    ("P01245 acute myocarditis", "P01245_E01", "Acute myocarditis, sinus tachycardia"),
]

GAIN_RE = re.compile(r"^([+-]?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)(?:\(([+-]?\d+)\))?/(.+)$")


def parse_header(path: Path):
    lines = [line.strip() for line in path.read_text(encoding="utf-8", errors="replace").splitlines() if line.strip()]
    record, nsig, rate, count = lines[0].split()[:4]
    signals = []
    comments = []
    for line in lines[1:]:
        if line.startswith("#"):
            comments.append(line[1:].strip())
            continue
        parts = line.split()
        filename, fmt, gain_field = parts[0], int(parts[1]), parts[2]
        match = GAIN_RE.match(gain_field)
        if match is None:
            raise ValueError(f"{path.name}: cannot read gain {gain_field!r}")
        gain = float(match.group(1))
        baseline = int(match.group(2)) if match.group(2) is not None else 0
        # filename fmt gain resolution zero initial checksum block description
        initial = int(parts[5])
        checksum = int(parts[6])
        signals.append({
            "file": filename,
            "format": fmt,
            "gain": gain,
            "baseline": baseline,
            "initial": initial,
            "checksum": checksum,
            "lead": parts[-1].upper(),
        })
    if len(signals) != int(nsig):
        raise ValueError(f"{path.name}: expected {nsig} signals, found {len(signals)}")
    return {
        "id": record,
        "rate": float(rate),
        "count": int(count),
        "signals": signals,
        "comments": comments,
    }


def read_digital(header_path: Path, header: dict) -> dict[str, list[int]]:
    by_file: dict[str, list[dict]] = {}
    for signal in header["signals"]:
        by_file.setdefault(signal["file"], []).append(signal)
    digital: dict[str, list[int]] = {}
    for filename, group in by_file.items():
        if any(signal["format"] != 16 for signal in group):
            raise ValueError(f"{header['id']}: only 16-bit WFDB files are exported")
        raw = array.array("h")
        raw.frombytes((header_path.parent / filename).read_bytes())
        width = len(group)
        frames = len(raw) // width
        if frames < header["count"]:
            raise ValueError(f"{header['id']}: {filename} has {frames} frames, header says {header['count']}")
        for offset, signal in enumerate(group):
            samples = raw[offset:header["count"] * width:width]
            if samples[0] != signal["initial"]:
                raise ValueError(f"{header['id']} {signal['lead']}: first sample {samples[0]} != {signal['initial']}")
            total = sum(samples) & 0xFFFF
            if total >= 32768:
                total -= 65536
            expected = signal["checksum"]
            if expected < 0:
                expected += 65536
            if (total & 0xFFFF) != (expected & 0xFFFF):
                raise ValueError(f"{header['id']} {signal['lead']}: checksum {total} != {signal['checksum']}")
            digital[signal["lead"]] = list(samples)
    return digital


def find_header(root: Path, record_id: str) -> Path:
    matches = list(root.rglob(f"{record_id}.hea"))
    if len(matches) != 1:
        raise FileNotFoundError(f"{record_id}: found {len(matches)} headers under {root}")
    return matches[0]


def export_one(root: Path, out_dir: Path, stem: str, record_id: str, label: str) -> None:
    header_path = find_header(root, record_id)
    header = parse_header(header_path)
    digital = read_digital(header_path, header)
    missing = [lead for lead in ("I", "II", "V1") if lead not in digital]
    if missing:
        raise ValueError(f"{record_id}: missing {missing}")
    present = [lead for lead in LEADS if lead in digital]
    specs = {signal["lead"]: signal for signal in header["signals"]}
    columns = []
    for lead in present:
        spec = specs[lead]
        columns.append([(sample - spec["baseline"]) / spec["gain"] for sample in digital[lead]])
    destination = out_dir / f"{stem}.csv"
    age_sex = header["comments"][0] if header["comments"] else ""
    diagnosis = header["comments"][1] if len(header["comments"]) > 1 else ""
    with destination.open("w", encoding="utf-8", newline="") as handle:
        handle.write(f"# sampleRate={header['rate']:g}\n")
        handle.write("# units=mV\n")
        handle.write(f"# device=Pediatric ECG · {label} · {record_id}\n")
        handle.write(f"# record={record_id}\n")
        if age_sex:
            handle.write(f"# subject={age_sex}\n")
        if diagnosis:
            handle.write(f"# diagnosis={diagnosis}\n")
        writer = csv.writer(handle)
        writer.writerow([COLUMN[lead] for lead in present])
        for row in zip(*columns):
            writer.writerow([f"{value:.6f}" for value in row])
    print(f"wrote {destination.name}: {header['count']} samples @ {header['rate']:g} Hz, leads={','.join(present)}")


def main() -> int:
    here = Path(__file__).resolve()
    default_records = here.parents[3] / "pediatric_ecg_tools" / "data" / "Child_ecg"
    default_out = here.parents[1] / "VestLink" / "Strips"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--records", type=Path, default=default_records)
    parser.add_argument("--out", type=Path, default=default_out)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    for stem, record_id, label in CATALOG:
        export_one(args.records, args.out, stem, record_id, label)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
