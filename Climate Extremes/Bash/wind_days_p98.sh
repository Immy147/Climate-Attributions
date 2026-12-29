#!/usr/bin/env bash
# Windy Days P98: two-argument version for existing indicator runners.
# Usage: ./wind_days.sh INPUT_DAILY.nc OUTPUT.nc
# P98 is calculated per grid cell from 1981-2010 in INPUT_DAILY.nc,
# then applied to all timesteps in that input file.

set -euo pipefail

if [[ $# -lt 2 ]]; then
infile="$1"
outfile="$2"
shift 2
    echo "Usage: $0 input_daily.nc output.nc" >&2
    exit 1
fi

infile="$1"
outfile="$2"
BASE_START="${BASE_START:-1981}"
BASE_END="${BASE_END:-2010}"

[[ -f "$infile" && -s "$infile" ]] || {
    echo "ERROR: Missing or empty input file: $infile" >&2
    exit 1
}
command -v cdo >/dev/null 2>&1 || {
    echo "ERROR: CDO not found in PATH." >&2
    exit 1
}

names="$(cdo -s showname "$infile")"
grep -qw "sfcWind" <<< "$names" || {
    echo "ERROR: sfcWind not found. Variables: $names" >&2
    exit 1
}

mkdir -p "$(dirname "$outfile")"
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

baseline="$tmpdir/baseline.nc"
p98="$tmpdir/p98.nc"
flags="$tmpdir/flags.nc"
meta_out="${outfile}.meta.tmp"

echo "Input: $infile"
echo "Output: $outfile"
echo "P98 reference period: ${BASE_START}-${BASE_END}"

# Extract reference-period daily sfcWind.
cdo -O -selyear,"${BASE_START}/${BASE_END}" \
    -selname,sfcWind "$infile" "$baseline"

nbase="$(cdo -s ntime "$baseline" | tr -d ' ')"
if [[ -z "$nbase" ]] || (( nbase == 0 )); then
    echo "ERROR: No data found in baseline ${BASE_START}-${BASE_END}." >&2
    exit 1
fi

# Calculate temporal 98th percentile independently at each grid cell.
cdo -O -timpctl,98 \
    "$baseline" \
    -timmin "$baseline" \
    -timmax "$baseline" \
    "$p98"

# Create daily 0/1 flags using the fixed baseline threshold.
cdo -O -ge \
    -selname,sfcWind "$infile" \
    "$p98" \
    "$flags"

# Sum flags by calendar year.
cdo -O -yearsum "$flags" "$outfile"

# Set output variable metadata, writing to a temporary metadata file first.
cdo -O -setattribute,\
sfcWind@long_name="Annual number of days with daily mean wind speed greater than or equal to baseline P98",\
sfcWind@units="days" \
"$outfile" "$meta_out"

mv -f "$meta_out" "$outfile"

echo "SUCCESS: $outfile"
