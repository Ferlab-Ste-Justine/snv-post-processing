#!/usr/bin/env bash
# Converts an Ensembl VEP offline cache into the JSON cache vep-rs reads (vep_rs_cache, used
# with annotation_method vep_rs; BIOINFO-263). vep-rs can't read Ensembl VEP's Storable cache,
# and its own builder can't make a merged (Ensembl + RefSeq) cache, so converting ours is the only way to
# get the same transcripts as Ensembl VEP.
#
# Usage:
#   build_vep_rs_cache.sh STORABLE_CACHE OUTPUT_ROOT [WORK_DIR]
#
#   STORABLE_CACHE  an unpacked Ensembl VEP cache directory, <cache_dir>/<version>_<assembly>,
#                   e.g. <vep_cache>/homo_sapiens_merged/114_GRCh38. The _merged/_refseq suffix
#                   of <cache_dir> must stay: the converter reads the cache flavor from it.
#   OUTPUT_ROOT     the vep_rs_cache root. The cache is written to
#                   OUTPUT_ROOT/<cache_dir>/<version>_<assembly>, which must not exist yet.
#   WORK_DIR        the vep-rs source, the Rust build cache and a temporary symlink copy of the
#                   cache (default: OUTPUT_ROOT/.build; about 2 GB, reused by later runs).
#
# Environment: VEP_RS_VERSION (default 1.1.0, the version of modules/local/vep_rs),
# RUST_IMAGE (default rust:1.89-bookworm), THREADS (default: all cores).
#
# What it does:
#   1. builds tools/vep-storable-to-json of vep-rs VEP_RS_VERSION in a Rust container (the
#      vep-rs image doesn't ship it);
#   2. converts the transcripts and regulatory features, leaving out the variation files:
#      they are three quarters of the cache (24 of 28 GB for the merged 114 GRCh38 cache) and
#      only --check_existing reads them, which the pipeline doesn't pass;
#   3. writes CHECKSUMS.sha256, which the converter doesn't: vep-rs then checks every cache
#      file it reads, and stops warning that the cache carries no checksum manifest.
#
# The merged 114 GRCh38 cache converts in about a minute to 13 GB.
# Docker mounts each path at the same path, so run this where Docker sees the same paths
# (e.g. from /cephfs, not from inside a dev container's /workspaces).
set -euo pipefail

if [[ $# -lt 2 ]]; then
    sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'
    exit 1
fi

VEP_RS_VERSION=${VEP_RS_VERSION:-1.1.0}
RUST_IMAGE=${RUST_IMAGE:-rust:1.89-bookworm}
THREADS=${THREADS:-$(nproc)}

SRC=$(readlink -f "$1")
OUT_ROOT=$(readlink -m "$2")
WORK=$(readlink -m "${3:-$OUT_ROOT/.build}")
[[ -f "$SRC/info.txt" ]] || { echo "ERROR: $SRC holds no info.txt: not an Ensembl VEP cache directory" >&2; exit 1; }
CACHE_DIR=$(basename "$(dirname "$SRC")")   # e.g. homo_sapiens_merged
VERSION_DIR=$(basename "$SRC")              # e.g. 114_GRCh38
OUT="$OUT_ROOT/$CACHE_DIR/$VERSION_DIR"
[[ -e "$OUT" ]] && { echo "ERROR: $OUT already exists; remove it to convert again" >&2; exit 1; }

mkdir -p "$WORK" "$(dirname "$OUT")"
DOCKER=(docker run --rm -u "$(id -u):$(id -g)" -e CARGO_HOME="$WORK/cargo" -v "$SRC:$SRC:ro" -v "$WORK:$WORK" -v "$OUT_ROOT:$OUT_ROOT")

# 1. The converter.
REPO="$WORK/vep-rs-$VEP_RS_VERSION"
BIN="$REPO/tools/vep-storable-to-json/target/release/vep-storable-to-json"
if [[ ! -x "$BIN" ]]; then
    [[ -d "$REPO" ]] || git clone --quiet --depth 1 --branch "v$VEP_RS_VERSION" \
        https://github.com/natera-open-source/vep-rs.git "$REPO"
    echo "Building vep-storable-to-json $VEP_RS_VERSION..."
    "${DOCKER[@]}" -w "$REPO" "$RUST_IMAGE" \
        cargo build --quiet --release --locked --manifest-path tools/vep-storable-to-json/Cargo.toml
fi

# 2. A symlink copy of the cache without its variation files, then the conversion.
NOVAR="$WORK/storable_novar/$CACHE_DIR/$VERSION_DIR"
rm -rf "$NOVAR"
mkdir -p "$NOVAR"
for f in info.txt chr_synonyms.txt; do
    [[ -e "$SRC/$f" ]] && ln -s "$SRC/$f" "$NOVAR/$f"
done
(
    cd "$SRC"
    for d in */; do
        d=${d%/}
        mkdir -p "$NOVAR/$d"
        find "$d" -maxdepth 1 -type f ! -name 'all_vars*' ! -name '*_var.gz' -printf '%f\n' \
            | while read -r f; do ln -s "$SRC/$d/$f" "$NOVAR/$d/$f"; done
    done
)
echo "Converting $SRC to $OUT..."
"${DOCKER[@]}" -e VEP_STORABLE_TO_JSON_THREADS="$THREADS" "$RUST_IMAGE" "$BIN" "$NOVAR" "$OUT"
rm -rf "$WORK/storable_novar"

# 3. The checksum manifest (the command of vep-rs's docs/cache-checksums.md).
(cd "$OUT" && find -L . -type f ! -name CHECKSUMS.sha256 | sort | xargs sha256sum > CHECKSUMS.sha256)

echo "Done: $OUT ($(du -sh "$OUT" | cut -f1)). Pass --vep_rs_cache $OUT_ROOT"
