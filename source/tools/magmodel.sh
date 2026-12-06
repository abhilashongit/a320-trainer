#!/bin/sh
# Adds the World Magnetic Model (python package pygeomag, about 0.25 MB from pypi.org) to the trainer's own
# Python, for navdata.py. Run once. It changes nothing outside the trainer's folder.
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$here
while [ "$root" != / ] && [ ! -x "$root/.venv/bin/python" ]; do root=$(dirname "$root"); done
python="$root/.venv/bin/python"
[ -x "$python" ] || { echo "The trainer's Python environment (.venv) was not found."; exit 1; }
"$python" -m pip install --require-hashes --no-deps --no-cache-dir --disable-pip-version-check -r "$here/magmodel.txt"
"$python" -I - <<'PY'
import datetime
from pygeomag import GeoMag
today = datetime.date.today()
year = min(max(today.year + (today.timetuple().tm_yday - 1) / 365.0, 2025.0), 2029.9)
east = GeoMag(coefficients_file='wmm/WMM_2025.COF').calculate(glat=46.2237, glon=14.4576, alt=0, time=year).d
assert 3.5 < east < 6.5, east
print('Magnetic model ready. Variation at Ljubljana today: %.1f degrees east.' % east)
PY
