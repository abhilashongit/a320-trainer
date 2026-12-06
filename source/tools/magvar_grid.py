"""World Magnetic Model declination on a 5 degree grid, for the display shim (tenths of a degree, east positive)."""
from pygeomag import GeoMag
model = GeoMag()
rows = []
for lat in range(-85, 90, 5):
    rows.append([round(model.calculate(glat=lat, glon=lon, alt=0, time=2026.9, allow_date_outside_lifespan=True).d * 10) for lon in range(-180, 180, 5)])
rows.insert(0, rows[0]); rows.append(rows[-1])
print(','.join(str(v) for row in rows for v in row))
