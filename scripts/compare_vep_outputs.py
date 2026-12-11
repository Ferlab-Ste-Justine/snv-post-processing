#!/usr/bin/env python3
"""Compare the CSQ annotations of an Ensembl VEP VCF with a vep-rs VCF.

Both VCFs must come from the same input VCF: run the pipeline twice, with
--annotation_method ensembl_vep and vep_rs. Variants are matched on CHROM, POS,
REF and ALT, and CSQ entries on (Allele, Feature_type, Feature). Prints a
Markdown report:

- how many variants match on every CSQ field, and whether the rest of each
  record (QUAL, FILTER, the other INFO fields, genotypes) is unchanged;
- CSQ entries present on one side only;
- per CSQ field, how many shared entries differ, with examples;
- variants whose PICK=1 entry differs.

Usage:
    compare_vep_outputs.py VEP.vcf.gz VEP_RS.vcf.gz [--tsv DIFFS.tsv] [--examples N]

--tsv writes every differing field of every shared entry, one per line, for review.
"""

import argparse
import gzip
import sys
from collections import Counter, defaultdict

ENTRY_KEY = ("Allele", "Feature_type", "Feature")


def csq_format(header_line):
    """The CSQ field names from its ##INFO header line."""
    return header_line.split("Format: ", 1)[1].rstrip('">\n').split("|")


def read_vcf(path):
    """Returns (CSQ field names, {variant: (rest of record, [CSQ entries as dicts])})."""
    fields, records = None, {}
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rt") as handle:
        for line in handle:
            if line.startswith("##INFO=<ID=CSQ,"):
                fields = csq_format(line)
                continue
            if line.startswith("#"):
                continue
            if fields is None:
                sys.exit(f"{path}: no CSQ header line")
            cols = line.rstrip("\n").split("\t")
            info, csq = [], []
            for item in cols[7].split(";"):
                if item.startswith("CSQ="):
                    csq = [dict(zip(fields, entry.split("|"))) for entry in item[4:].split(",")]
                else:
                    info.append(item)
            rest = tuple(cols[5:7]) + (";".join(info),) + tuple(cols[8:])
            records[(cols[0], int(cols[1]), cols[3], cols[4])] = (rest, csq)
    return fields, records


def keyed(entries):
    """CSQ entries by (Allele, Feature_type, Feature); a repeated key gets a counter."""
    out, seen = {}, Counter()
    for entry in entries:
        key = tuple(entry.get(name, "") for name in ENTRY_KEY)
        seen[key] += 1
        out[key + (seen[key],)] = entry
    return out


def picked(entries):
    return sorted(tuple(e.get(n, "") for n in ENTRY_KEY) for e in entries if e.get("PICK") == "1")


def variant_id(variant):
    chrom, pos, ref, alt = variant
    return f"{chrom}:{pos} {ref[:20]}{'…' if len(ref) > 20 else ''}>{alt[:20]}{'…' if len(alt) > 20 else ''}"


def pct(part, whole):
    return f"{100 * part / whole:.2f} %" if whole else "n/a"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("vep", help="Ensembl VEP VCF")
    parser.add_argument("vep_rs", help="vep-rs VCF")
    parser.add_argument("--tsv", help="write every differing field of the shared entries here")
    parser.add_argument("--examples", type=int, default=5, help="examples listed per field (default: 5)")
    args = parser.parse_args()

    fields_a, vep = read_vcf(args.vep)
    fields_b, rs = read_vcf(args.vep_rs)
    shared = sorted(vep.keys() & rs.keys())
    compared = [f for f in fields_a if f in fields_b]

    identical = rest_changed = 0
    only_vep_entries = only_rs_entries = 0
    field_diffs = Counter()
    examples = defaultdict(list)
    pick_diffs = []
    tsv_rows = []
    for variant in shared:
        rest_a, csq_a = vep[variant]
        rest_b, csq_b = rs[variant]
        if rest_a != rest_b:
            rest_changed += 1
        entries_a, entries_b = keyed(csq_a), keyed(csq_b)
        only_vep_entries += len(entries_a.keys() - entries_b.keys())
        only_rs_entries += len(entries_b.keys() - entries_a.keys())
        same = entries_a.keys() == entries_b.keys()
        for key in sorted(entries_a.keys() & entries_b.keys()):
            for name in compared:
                value_a, value_b = entries_a[key].get(name, ""), entries_b[key].get(name, "")
                if value_a == value_b:
                    continue
                same = False
                field_diffs[name] += 1
                if len(examples[name]) < args.examples:
                    examples[name].append((variant, key, value_a, value_b))
                tsv_rows.append((*variant, *key[:3], name, value_a, value_b))
        if same:
            identical += 1
        if picked(csq_a) != picked(csq_b):
            pick_diffs.append((variant, picked(csq_a), picked(csq_b)))

    out = sys.stdout
    out.write("## Ensembl VEP vs vep-rs\n\n")
    out.write(f"- Ensembl VEP: `{args.vep}`\n- vep-rs: `{args.vep_rs}`\n\n")
    if fields_a != fields_b:
        out.write(f"**The CSQ formats differ.** Ensembl VEP only: {sorted(set(fields_a) - set(fields_b))}; "
                  f"vep-rs only: {sorted(set(fields_b) - set(fields_a))}; order differs: {fields_a != fields_b}. "
                  "Only the shared fields are compared.\n\n")
    out.write("| | Count |\n| --- | --- |\n")
    out.write(f"| Variants (Ensembl VEP / vep-rs) | {len(vep)} / {len(rs)} |\n")
    out.write(f"| Variants on one side only | {len(vep.keys() - rs.keys())} / {len(rs.keys() - vep.keys())} |\n")
    out.write(f"| Variants identical on every CSQ field | {identical} ({pct(identical, len(shared))}) |\n")
    out.write(f"| Variants whose QUAL, FILTER, other INFO or genotypes differ | {rest_changed} |\n")
    out.write(f"| CSQ entries on one side only (Ensembl VEP / vep-rs) | {only_vep_entries} / {only_rs_entries} |\n")
    out.write(f"| Variants whose PICK=1 entry differs | {len(pick_diffs)} |\n\n")

    out.write("### Differing entries per CSQ field\n\n")
    out.write("Counts are CSQ entries present on both sides whose value differs.\n\n")
    out.write("| Field | Entries |\n| --- | --- |\n")
    for name in compared:
        out.write(f"| {name} | {field_diffs[name]} |\n")
    for name in compared:
        if not examples[name]:
            continue
        out.write(f"\n#### {name}\n\n| Variant | Allele | Feature | Ensembl VEP | vep-rs |\n| --- | --- | --- | --- | --- |\n")
        for variant, key, value_a, value_b in examples[name]:
            out.write(f"| {variant_id(variant)} | {key[0]} | {key[2] or key[1]} | `{value_a}` | `{value_b}` |\n")
    if pick_diffs:
        out.write("\n### PICK differences\n\n| Variant | Ensembl VEP | vep-rs |\n| --- | --- | --- |\n")
        for variant, a, b in pick_diffs[: args.examples]:
            out.write(f"| {variant_id(variant)} | {', '.join(k[2] or k[1] for k in a)} | {', '.join(k[2] or k[1] for k in b)} |\n")

    if args.tsv:
        with open(args.tsv, "w") as handle:
            handle.write("chrom\tpos\tref\talt\tallele\tfeature_type\tfeature\tfield\tensembl_vep\tvep_rs\n")
            for row in tsv_rows:
                handle.write("\t".join(str(v) for v in row) + "\n")


if __name__ == "__main__":
    main()
