# Airport generator (Ljubljana, LJLJ)

Python makes the meshes, light and pictures; Godot turns them into `app/data/airport`.

1. `geo.py` reads the OpenStreetMap extract (`osm.json.gz`; unpack to `/tmp/osm.json`).
2. `terminal.py`, `stand.py`, `plant.py` build the meshes with `kit.py`; `bake.py` works out sun, sky, lamp and rain exposure (needs `embreex`).
3. `paint.py`, `inside.py`, `treegen.py` + `trees.c`, `skyline_*.py` + `skyline_pano.c` make the pictures.
4. `build_airport.gd` (run with Godot, headless) packs everything into `.res` files.

The scripts still use the working paths `/tmp/ap`, `/tmp/dem` and `/tmp/osm.json`. Textures (ambientCG, CC0) and
elevation tiles are fetched separately: Concrete034, Asphalt031, Rust007, Metal027, Metal009, Concrete042A, Grass004, Gravel022.
