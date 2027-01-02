# Block City materials

Written by `tools/gen_materials.py` with `scripts/materials.gd` (the registry the game reads). Real figures are
typical or characteristic published values; game figures of the new materials are scaled from a tuned material
of the same family in proportion to them. Fire: Euroclass of reaction to fire (EN 13501-1), the fire resistance
of an ordinary unprotected element in minutes, ignition temperature, char rate and the share of strength kept at
600 C (Eurocode fire parts).

| Material | Family | Density kg/m3 | Compression MPa | Tension/bending MPa | E GPa | Breaks | Euroclass | Fire rating min | Ignites C | Char mm/min | Strength at 600 C |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Reinforced concrete (C30/37) (`concrete`) | concrete | 2400 | 30 | 2.9 | 33 | crushes and chunks, bars hold the pieces together | A1 | 120 | - | - | 0.45 |
| Structural steel (S275) (`steel`) | steel | 7850 | 275 | 430 | 210 | bends and yields, tears at the joints | A1 | 15 | - | - | 0.47 |
| Sawn softwood (C24) (`wood`) | wood | 420 | 21 | 24 | 11 | splinters along the grain | D | 30 | 300 | 0.8 | 0.00 |
| Red clay brick masonry (`brick`) | brick | 1900 | 7 | 0.3 | 4.9 | shears along the mortar into loose bricks | A1 | 120 | - | - | 0.90 |
| Limestone masonry (`stone`) | stone | 2400 | 6 | 0.25 | 12 | splits into blocks along the beds | A1 | 180 | - | - | 0.65 |
| Float glass (annealed) (`glass`) | glass | 2500 | 1000 | 45 | 70 | shatters into shards | A1 | 0 | - | - | 0.50 |
| Light fitting (steel housing, plastic diffuser) (`fixture`) | fixture | 900 | 5 | 5 | 3 | knocked apart | D | 0 | 400 | - | 0.00 |
| Yellow stock brick masonry (`brick_buff`) | brick | 1800 | 5.9 | 0.26 | 4.1 | shears along the mortar into loose bricks | A1 | 120 | - | - | 0.90 |
| Engineering brick masonry (class A) (`brick_dark`) | brick | 2200 | 11 | 0.42 | 7.7 | shears along the mortar into loose bricks | A1 | 180 | - | - | 0.90 |
| Sandstone masonry (`sandstone`) | stone | 2300 | 4.8 | 0.2 | 8 | splits and crumbles | A1 | 120 | - | - | 0.48 |
| Granite masonry (`granite`) | stone | 2700 | 12.8 | 0.38 | 25 | splits into hard blocks | A1 | 120 | - | - | 0.48 |
| Precast concrete (C40/50) (`precast`) | concrete | 2450 | 40 | 3.5 | 35 | crushes and chunks along its joints | A1 | 90 | - | - | 0.45 |
| Aluminium cladding and mullions (6063-T6) (`aluminium`) | steel | 2700 | 160 | 195 | 70 | bends and folds | A1 | 5 | - | - | 0.00 |
| Plasterboard on light studs (`plaster`) | plaster | 700 | 3.5 | 6 | 2.5 | snaps into flat pale lumps and white dust | A2 | 30 | - | - | 0.08 |
| Mineral fibre ceiling tile (`ceiling_tile`) | ceiling_tile | 300 | 0.5 | 0.4 | 0.3 | crumbles to dust | A2 | 30 | - | - | 0.90 |
| Upholstery: fabric over polyurethane foam (`fabric`) | fabric | 30 | 0.1 | 0.12 | 0.005 | tears into fibres | E | 0 | 300 | - | 0.00 |
| Clay roof tiles (`roof_tile`) | brick | 1900 | 25 | 10 | 15 | snaps into sharp shards | A1 | 30 | - | - | 0.90 |
| Asphalt shingles on boarding (`shingle`) | wood | 1100 | 8 | 6 | 3 | tears and burns | E | 0 | 300 | - | 0.00 |
| Corrugated galvanised steel sheet (`corrugated`) | steel | 7850 | 280 | 360 | 210 | bends and tears | A1 | 0 | - | - | 0.47 |
| High-strength structural steel (S355) (`steel_s355`) | steel | 7850 | 355 | 510 | 210 | bends and yields, tears at the joints | A1 | 15 | - | - | 0.47 |
| Very high-strength steel (S460) (`steel_s460`) | steel | 7850 | 460 | 570 | 210 | bends and yields, less ductile than mild steel | A1 | 15 | - | - | 0.47 |
| Hollow section steel tube (S355H) (`steel_hss`) | steel | 7850 | 355 | 510 | 210 | buckles in a kink when pushed, yields and tears at its ends when pulled | A1 | 15 | - | - | 0.47 |
| Weathering steel (S355J2W) (`weathering_steel`) | steel | 7850 | 355 | 510 | 210 | bends and yields; its rust skin flakes | A1 | 15 | - | - | 0.47 |
| Stainless steel (1.4401 / 316) (`stainless`) | steel | 8000 | 220 | 530 | 200 | stretches a long way before it tears | A1 | 30 | - | - | 0.49 |
| Copper roofing sheet (`copper`) | steel | 8940 | 200 | 250 | 117 | folds and tears | A1 | 0 | - | - | 0.30 |
| Insulated sandwich panel (steel skins, PIR core) (`sandwich_panel`) | steel | 7850 | 280 | 360 | 210 | skins buckle and peel off the foam | B | 15 | 400 | - | 0.47 |
| High-strength concrete (C60/75) (`concrete_hs`) | concrete | 2450 | 60 | 4.4 | 39 | crushes suddenly, spalls | A1 | 90 | - | - | 0.45 |
| Ultra-high-performance fibre concrete (UHPC) (`concrete_uhpc`) | concrete | 2500 | 150 | 8 | 50 | fibres hold it in cracked slabs | A1 | 60 | - | - | 0.45 |
| Lightweight aggregate concrete (LC25/28) (`concrete_light`) | concrete | 1800 | 25 | 2.2 | 18 | crushes into lighter, pitted chunks | A1 | 120 | - | - | 0.65 |
| Fibre cement board (`fibre_cement`) | plaster | 1600 | 40 | 18 | 9 | snaps into flat brittle plates | A2 | 30 | - | - | 0.30 |
| Hollow concrete block masonry (CMU) (`cinder_block`) | stone | 1350 | 5 | 0.2 | 5 | cracks through the webs, blocks split | A1 | 90 | - | - | 0.60 |
| Autoclaved aerated concrete block (`aac`) | stone | 500 | 2.8 | 0.15 | 1.75 | crumbles into soft pale chunks | A1 | 240 | - | - | 0.85 |
| Hollow fired clay block (perforated) (`clay_block`) | brick | 800 | 4 | 0.15 | 4 | shatters along its perforations | A1 | 120 | - | - | 0.90 |
| Calcium silicate (sand-lime) brick masonry (`calcium_silicate`) | brick | 1900 | 9 | 0.35 | 7.2 | shears along the mortar | A1 | 120 | - | - | 0.60 |
| Architectural terracotta (`terracotta`) | brick | 1900 | 10 | 0.4 | 7 | cracks into curved shards | A1 | 60 | - | - | 0.90 |
| Glazed brick and ceramic tile facing (`glazed_tile`) | brick | 2000 | 12 | 0.45 | 8.4 | shatters into glossy shards | A1 | 60 | - | - | 0.90 |
| Stabilised rammed earth (`rammed_earth`) | stone | 1950 | 3 | 0.3 | 3 | crumbles into lumps and a lot of dust | A1 | 180 | - | - | 0.80 |
| Marble cladding and masonry (`marble`) | stone | 2700 | 12 | 0.6 | 50 | splits into hard white blocks | A1 | 120 | - | - | 0.65 |
| Glass block (`glass_block`) | glass | 1800 | 7 | 0.25 | 20 | cracks and shatters block by block | A1 | 30 | - | - | 0.50 |
| Glued laminated timber (GL24h) (`glulam`) | wood | 420 | 24 | 24 | 11.5 | splinters and splits along its glue lines | D | 60 | 300 | 0.65 | 0.00 |
| Cross-laminated timber panels (CLT) (`clt`) | wood | 470 | 21 | 21 | 10 | splits into layered boards | D | 90 | 300 | 0.65 | 0.00 |
| Laminated veneer lumber (LVL) (`lvl`) | wood | 510 | 35 | 44 | 13.8 | splinters into thin veneers | D | 60 | 300 | 0.65 | 0.00 |
| Oak hardwood (D40) (`oak`) | wood | 700 | 26 | 40 | 13 | tough, splinters in long fibres | D | 60 | 320 | 0.55 | 0.00 |
| Structural plywood (`plywood`) | wood | 550 | 20 | 30 | 8 | tears into plies | D | 15 | 290 | 1.0 | 0.00 |
| Oriented strand board (OSB/3) (`osb`) | wood | 620 | 15 | 18 | 4.9 | crumbles into strands | D | 15 | 280 | 0.9 | 0.00 |
| Natural slate roofing (`slate`) | brick | 2800 | 100 | 60 | 80 | splits into thin plates | A1 | 30 | - | - | 0.65 |
| Bituminous roofing membrane (`membrane`) | wood | 1100 | 5 | 8 | 0.5 | tears and sags | E | 0 | 300 | - | 0.00 |
| Stone wool insulation (`mineral_wool`) | fabric | 100 | 0.04 | 0.01 | 0.001 | tears into fibrous lumps | A1 | 0 | - | - | 0.90 |
| Expanded polystyrene insulation (EPS) (`eps`) | fabric | 20 | 0.1 | 0.15 | 0.005 | crumbles into beads | E | 0 | 350 | - | 0.00 |
