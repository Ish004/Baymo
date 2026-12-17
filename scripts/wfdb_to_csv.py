#!/usr/bin/env python3
"""Converts WFDB records (e.g. the ZZU pECG dataset) to the CSV the app reads.

Needs the wfdb package, which lives in a virtual environment outside the repo:
  python3 -m venv ~/Datasets/ZZU-pECG/.venv && ~/Datasets/ZZU-pECG/.venv/bin/pip install wfdb

Leads I, II and V1 are kept unless --leads says otherwise (--leads all keeps every lead).
Channels whose units are not mV are skipped with a warning.

Examples:
  # Every record of every patient with a congenital heart disease code (Q2x), repeats included:
  ~/Datasets/ZZU-pECG/.venv/bin/python scripts/wfdb_to_csv.py \
    --records ~/Datasets/ZZU-pECG/records --out ~/Datasets/ZZU-pECG/csv/chd \
    --attributes ~/Datasets/ZZU-pECG/AttributesDictionary.csv --icd-prefix Q2

  # 300 records, sampled at random, with no I (circulatory) or Q2 (heart malformation) code:
  ~/Datasets/ZZU-pECG/.venv/bin/python scripts/wfdb_to_csv.py \
    --records ~/Datasets/ZZU-pECG/records --out ~/Datasets/ZZU-pECG/csv/none \
    --attributes ~/Datasets/ZZU-pECG/AttributesDictionary.csv --no-cardio --limit 300 --seed 1

--limit samples records, not patients, so don't combine it with --icd-prefix:
a sample would drop some patients' first recordings, which the dataset run uses as baselines.
"""
import argparse
import csv
import math
import random
import re
import sys
from pathlib import Path


def clean(value):
    return (value or "").strip().strip("'").strip('"').strip()


def split_codes(value):
    return [c for c in (clean(part) for part in clean(value).replace(",", ";").split(";")) if c]


def normalise_code(code):
    return re.sub(r"^\(\w+\)\s*", "", clean(code))


def read_attributes(path):
    """Returns {ECG_ID: {patient, age_days, sex, codes}}."""
    attributes = {}
    with open(path, newline="", encoding="utf-8-sig") as handle:
        for row in csv.DictReader(handle):
            row = {clean(k): clean(v) for k, v in row.items() if k}
            ecg_id = row.get("ECG_ID") or Path(row.get("Filename", "")).name
            if not ecg_id:
                continue
            age = re.match(r"(\d+)\s*d", row.get("Age", ""))
            attributes[ecg_id] = {
                "patient": row.get("Patient_ID", ""),
                "age_days": age.group(1) if age else "",
                "sex": row.get("Gender", ""),
                "codes": [normalise_code(c) for c in split_codes(row.get("ICD-10 code", ""))],
            }
    return attributes


def read_cardio_codes(attributes_path):
    path = Path(attributes_path).parent / "DiseaseCode.csv"
    codes = set()
    with open(path, newline="", encoding="utf-8-sig") as handle:
        for row in csv.DictReader(handle):
            row = {clean(k): clean(v) for k, v in row.items() if k}
            for code in split_codes(row.get("ICD-10 Code", "")):
                codes.add(normalise_code(code))
    return codes


# ICD-10 chapter I (circulatory system) and Q20-Q28 (heart and great vessel malformations).
CARDIO_PREFIXES = ("I", "Q2")


def is_cardio(code, listed):
    return code in listed or code.upper().startswith(CARDIO_PREFIXES)


def select(records, attributes, args):
    """records: list of header paths. Applies --icd-prefix, --no-cardio, then --limit (a sample of records)."""
    def codes_of(path):
        return attributes.get(path.stem, {}).get("codes", [])

    if args.icd_prefix:
        patients = {attributes[p.stem]["patient"] for p in records
                    if p.stem in attributes and any(c.startswith(tuple(args.icd_prefix)) for c in codes_of(p))}
        records = [p for p in records if p.stem in attributes and attributes[p.stem]["patient"] in patients]
    if args.no_cardio:
        cardio = read_cardio_codes(args.attributes)
        records = [p for p in records if p.stem in attributes and not any(is_cardio(c, cardio) for c in codes_of(p))]
    if args.limit is not None and len(records) > args.limit:
        records = random.Random(args.seed).sample(records, args.limit)
    return sorted(records)


def convert(header, attributes, wanted_leads, out_dir, wfdb):
    """Returns (status, detail). status is 'written', 'nan', 'missing_leads' or 'units'."""
    record = wfdb.rdrecord(str(header.with_suffix("")))
    units = record.units or [""] * len(record.sig_name)
    names, not_mv = {}, {}
    for index, (name, unit) in enumerate(zip(record.sig_name, units)):
        if (unit or "").strip().lower() == "mv":
            names[name.upper()] = index
        else:
            not_mv[name.upper()] = unit or "?"
    for name, unit in not_mv.items():
        print(f"  warning: {header.stem} lead {name} is in {unit}, not mV; skipped", file=sys.stderr)
    leads = wanted_leads or list(names)
    unusable = [f"{lead} ({not_mv[lead]})" for lead in leads if lead in not_mv]
    if unusable:
        return "units", ",".join(unusable)
    missing = [lead for lead in leads if lead not in names]
    if missing or not leads:
        return "missing_leads", ",".join(missing)
    signal = record.p_signal
    columns = [names[lead] for lead in leads]
    for lead, column in zip(leads, columns):
        if any(math.isnan(value) for value in signal[:, column]):
            return "nan", lead

    meta = attributes.get(header.stem, {})
    fs = record.fs
    lines = [
        f"# sampleRate={int(fs) if float(fs).is_integer() else fs}",
        "# units=mV",
        f"# device=ZZU pECG {header.stem}",
    ]
    if meta:
        lines += [
            f"# patient={meta['patient']}",
            f"# ageDays={meta['age_days']}",
            f"# sex={meta['sex']}",
            f"# icd10={';'.join(meta['codes'])}",
        ]
    lines.append(",".join(leads))
    for row in signal:
        lines.append(",".join(f"{row[column]:.4f}" for column in columns))
    (out_dir / f"{header.stem}.csv").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return "written", ""


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--records", required=True, type=Path, help="folder searched recursively for *.hea")
    parser.add_argument("--out", required=True, type=Path, help="folder for the CSV files")
    parser.add_argument("--attributes", type=Path, help="AttributesDictionary.csv")
    parser.add_argument("--leads", default="I,II,V1", help="comma-separated leads to keep (default: I,II,V1), or 'all'")
    parser.add_argument("--icd-prefix", action="append", default=[], help="keep patients with a code starting with this (repeatable)")
    parser.add_argument("--no-cardio", action="store_true",
                        help="keep records with no I or Q2 code and none of the codes in DiseaseCode.csv")
    parser.add_argument("--limit", type=int, help="a random sample of this many records (not patients)")
    parser.add_argument("--seed", type=int, default=1, help="seed for the --limit sample")
    args = parser.parse_args()

    if (args.icd_prefix or args.no_cardio) and not args.attributes:
        parser.error("--icd-prefix and --no-cardio need --attributes")
    if args.icd_prefix and args.limit is not None:
        print("warning: --limit samples records, so some patients lose the first recording used as their baseline",
              file=sys.stderr)
    try:
        import wfdb
    except ImportError:
        sys.exit("wfdb is not installed; use the virtual environment described at the top of this script")

    attributes = read_attributes(args.attributes) if args.attributes else {}
    found = sorted(args.records.expanduser().rglob("*.hea"))
    chosen = select(found, attributes, args)
    wanted = None if args.leads.strip().lower() == "all" else [lead.strip().upper() for lead in args.leads.split(",") if lead.strip()]
    out_dir = args.out.expanduser()
    out_dir.mkdir(parents=True, exist_ok=True)

    written, skipped = 0, []
    for header in chosen:
        try:
            status, detail = convert(header, attributes, wanted, out_dir, wfdb)
        except Exception as error:  # a damaged record shouldn't stop the batch
            status, detail = "error", str(error)
        if status == "written":
            written += 1
        else:
            skipped.append((header.stem, status, detail))

    print(f"Found {len(found)} records, selected {len(chosen)}, wrote {written}, skipped {len(skipped)}")
    for name, status, detail in skipped:
        print(f"  skipped {name}: {status} {detail}".rstrip())


if __name__ == "__main__":
    main()
