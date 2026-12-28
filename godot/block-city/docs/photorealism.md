# Block City: photorealism pass

How the photorealism spec (Block-City-Photorealism-Graphics-Spec.md, Dec 26) has been applied, on Godot 4.8 with
Jolt. Everything runs at the spec's High values for now; the Low and Medium presets exist (scripts/quality.gd,
`--preset`, F2) but haven't had their own tuning pass yet.

## In place

| Area | What the game does now |
|---|---|
| Renderer, physics | Forward+, Jolt (Godot 4.8, Jolt 5.6) |
| Anti-aliasing | 4x MSAA + SMAA, debanding on, no TAA |
| Shadows | 8192 directional shadow map, soft-high filtering, 4 splits with blending, 0.5° sun disc for soft edges |
| Contact shadows | On (Godot 4.8), so rubble and kerbs sit on the ground |
| Tone mapping | AgX, white 6.5, contrast 1.05 |
| Ambient occlusion | SSAO radius 0.8, intensity 1.8, power 1.5, plus a painted occlusion map in every texture (blue channel of the roughness map) |
| Indirect light | SDFGI: 4 cascades, 0.15 m cells, 75% Y scale, occlusion on, bounce 0.5, energy 1.0; SSIL on |
| Reflections | SSR at 128 steps, plus one reflection probe over the square that redraws after a rebuild and after a collapse settles |
| Glow | Soft-light glow |
| Textures | Albedo kept within 0.04–0.85, mipmaps on (they were missing), texture streaming with a 2.5 GB budget (room for higher-resolution textures on a 10 GB card), every texture tiles (tools/check_seams.py) |
| Close-up detail | A finer copy of the surface's own bumps on brick, concrete, wood and stone, fading out by 9 m |
| Damage | Per-instance damage drives cracks, spall, darker albedo and higher roughness in the shader; no material swaps |
| Particles | Budget from the preset (8000 at High); emission eases to 60% past 20 ms a frame and 30% past 33 ms, never zero |
| Dust | Keeps sifting from a landed section for about 2 s; a ground-hugging surge rolls out when a building comes down |
| Trails | Trail3D dust streaks behind the fastest chunks a blast throws (16 at a time) |
| Decals | Pool of 40 |
| Physics | Linear damping 0.06 on loose pieces and chunks; continuous collision for pieces under 0.25 m |
| Run records | Every bench run writes its preset, machine and results to user://runs/; tools/compare_runs.py only compares like with like |

## Where the game differs from the spec, and why

- **Haze density, colour and length.** The spec's lit-haze density (0.02 at High), warm-grey colour and 64 m length
  turned this already-hazy block grey and flat, so the game keeps its own. Since Dec 28 that is thinner and
  clearer still (0.0014 at High, pale blue-grey, 120 m). Compare in block-city-godot/photoreal-1/look-variants.jpg.
- **Sun colour and sky.** The painted sky stays (it keeps the clouds), but since Dec 28 it is a clear blue with a
  tight glow round the sun, and the sun is stronger and whiter, with crisper shadows.
- **Exposure and saturation.** AgX sits darker and washes warm light out compared with the old tone curve. The spec
  says to tune against it: exposure 1.2 and saturation 1.08 bring the look back.
- **Glow 0.25 rather than 0.12** at High, for the same reason.
- **Steel metallic 0.3, not 0.9–1.0.** The steel here is painted and rusted, and paint and rust aren't metal; fully
  metallic beams read as chrome.
- **Masses** stay clamped between 0.25 and 10 rather than density × volume: bigger mass ratios between touching bodies
  make stacks jitter in the solver.
- **Active body cap (100/200/300).** Not applied: a collapse keeps more than a thousand pieces moving at once, and a
  cap would freeze rubble in mid-air. The particle budget and chunk limit do that job instead.
- **Collision margins.** Jolt's default (a fraction of each shape's size, which rounds corners without making shapes
  bigger) is still on while it is measured against zero.

## Not available in Godot 4.8's official build

Write-ups of 4.8 mention multi-bounce ambient occlusion and animated decals; neither shows in the 4.8 API (no new
Environment occlusion setting, no animation on Decal). Spreading scorch and spall marks can still be done by fading
decals over time.
