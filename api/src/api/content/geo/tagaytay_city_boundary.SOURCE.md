# Tagaytay City boundary — provenance

The backend's authoritative supported area is the Tagaytay City administrative boundary checked in as
`tagaytay_city_boundary.geojson`. It is used for point-in-polygon scope checks; it is not a search
radius and must never be described as one.

## Source

| Field | Value |
|---|---|
| Source | OpenStreetMap (ODbL 1.0) |
| OSM object | relation [1491134](https://www.openstreetmap.org/relation/1491134) |
| OSM object version | 42, last edited 2026-08-30T11:43:17Z as returned by the OSM API |
| OSM tags | `boundary=administrative`, `admin_level=6`, `official_name=City of Tagaytay`, `ref=0402119000` (as tagged in OSM; not independently verified against PSA/PSGC) |
| Retrieved | 2026-11-29 |
| Retrieval route | Nominatim search `Tagaytay City, Cavite, Philippines` with `polygon_geojson=1`; OSM tags confirmed via `https://api.openstreetmap.org/api/0.6/relation/1491134.json` |
| Geometry | 1 `Polygon`, 1 exterior ring, 579 positions, ring closed, no holes |
| Licence | ODbL 1.0 — attribution "© OpenStreetMap contributors" required when the data is shown |
| Simplification | None; full OSM fidelity (≈14.7 KB) |

## Validation performed on retrieval (2026-11-29)

Coordinates were obtained from Nominatim for real places and then tested against the polygon locally.

| Place | Source object | Coordinates (lat, lon) | Expected | Result |
|---|---|---|---|---|
| People's Park in the Sky | OSM way 34688952 | 14.1420861, 121.0218262 | inside | inside |
| Olivarez Plaza | OSM relation 19073230 | 14.1175347, 120.9619564 | inside | inside |
| Picnic Grove | OSM way 34658002 | 14.1247707, 120.9986630 | inside | inside |
| Alfonso town centre | OSM relation 1491415 | 14.1380464, 120.8554205 | outside | outside |
| Talisay (Batangas) town centre | OSM relation 6939785 | 14.0936564, 121.0205863 | outside | outside |

The polygon's bounding box (lon 120.8841843–121.0498374, lat 14.0762697–14.1669300) matches the
bounding box Nominatim reports for the same relation.

## Known limitations

- An OSM administrative boundary is community-maintained and may not match the official legal
  municipal boundary exactly; it may lag real-world boundary changes. Re-verify before relying on it
  for anything beyond this class project.
- This is the boundary used for **our** decisions. Geoapify's data is also OSM-derived, which keeps
  the two consistent. Provider-side filtering was subsequently implemented as a polygon filter, but
  the backend check remains the authoritative rule; the provider filter is only an optimization.
- The `ref` tag is reproduced from OSM, not confirmed as a PSGC code.
- Scope decisions are made on the WGS84 coordinates as stored; no projected coordinate system,
  geodesic buffer, or antimeridian handling is applied.

## How to refresh

1. Re-fetch relation 1491134 (or a deliberately chosen replacement source) and record the new
   object version and retrieval date here.
2. Re-run the landmark validation table above; update coordinates and results.
3. Run `uv run pytest` — `tests/test_scope.py` pins the validated points.
4. Update `docs/DECISIONS.md` D-013 if the source itself changes.
