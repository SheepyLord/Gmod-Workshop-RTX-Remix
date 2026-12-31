# 0770. Close views of broad water faces

- **Status** Proposed 31 December 2026.
- **Scope** The runtime's primary G-buffer and its
  [water optics tests](../../runtime/patches/0269-Keep-fine-detail-on-broad-water-faces.patch).
  Extends the [merged water mesh](0543-rtx-waters-core-the-same-waves-for-less.md).

## Evidence

Just under the sea, the edge of a highlight could advance in steps over ten pixels high.
At rest the water's native core merges 128 tiles of 64 units into one face along an edge.
The renderer packs the two triangle coordinates into 16 bits each in `utility/packing.slangh`.
On an 8,192-unit edge the distance between reconstructed points is about 0.125 units.
The texture lookup also uses that position on the triangle.

With the eye 1.747 units below the surface in a 1920 × 1080 coast view, the spacing inferred
from the strongest horizontal edges was 0.12484 units. Projecting the 16-bit grid through the
camera predicted thirteen consecutive steps with a mean error of 0.66 pixels and a maximum
of 1.22. The lateral edges independently matched a width of 70 tiles.

## Decision

The correction runs in the primary G-buffer ray queries that sample simulated water, including
the package default. Separate TraceRay hit shaders and the PSR passes keep their previous code.
At a close hit on broad, level, animated open water, recover the horizontal position
from the current ray origin, direction and distance. Use the existing tangent basis to move the
texture coordinates by the same amount. Keep the original height, normals of the mesh, and
camera medium. The calculation works from either side and needs no division by the angle
to the plane.

The triangle must be larger in area than a water tile. Glass, sprites, sludge, covered water,
protected pools, slopes and vertical faces keep their original hits. Reject a nonfinite
correction or a discrepancy greater than 0.25 units horizontally or 1/64 vertically.
Once the ray cone radius exceeds 0.125 units the correction fades to zero by 0.5.

This adds arithmetic and a lookup in the existing tile buffer for qualifying near hits.
It leaves ray packing, meshes, texture samples, other passes and settings unchanged.

## Alternatives considered

In a projection of 480,000 rays through the measured view, 93.4% of horizontally adjacent
hits shared their position. Limiting merged quads to 1,024 units still gave 71.3%, and
256 units gave 2.6%. For a compact sea of 53,424 tiles, a 256-unit cap would take about
0.9 MiB of vertices and indices before acceleration structures. Changing the limits with
camera distance would also rebuild static geometry.

In the same arithmetic test, reconstructing the hit from the ray reduced the 95th percentile
of the position error from 0.0749 to 0.00023 units and left each adjacent hit distinct.
The corresponding error for the swell texture was 0.00071 units. The runtime test exercises
the shared bounds and both directions of view. The
[package checks](../../tools/tests/test_runtime_water_precision.py.md) cover the pass and
material exclusions.
