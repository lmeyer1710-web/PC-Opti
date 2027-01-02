#!/usr/bin/env python3
"""Writes scripts/materials.gd, Block City's material registry, from the real engineering data below.

Run from the repo root:  python3 godot/block-city/tools/gen_materials.py

Why a generator: GDScript constants must be literals, but the game's strengths are game units tuned against the
buildings (StructureSolver, FrameSolver). Every material here carries its real, published properties (typical or
characteristic values from the usual public references: EN 1992/1993/1995/1996/1999 and their fire parts, EN 338,
EN 14080, EN 771, ASTM data sheets, manufacturers' typical values), and the game figures of a new material are worked
out from those of an old material of the same family that is already tuned (its "ref"), in proportion to the real
figures: a C60 concrete crushes at twice the load of the game's C30, and so on. The materials the game already had
keep their game figures exactly as they were (they are the calibration), so nothing already built changes.

Units of the real data: density kg/m3; strengths MPa (fc compression, ft tension or bending, fv shear, fy yield for
metals); E and G GPa; elong % at break. Game units: tonnes-force per square metre (1 MPa = 102 t/m2), density t/m3.
"""
import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "scripts", "materials.gd")

# Steel's strength at temperature (EN 1993-1-2 Table 3.1, k_y,theta: carbon steel, all grades), for the steels.
STEEL_FIRE = [[20, 1.0], [400, 1.0], [500, 0.78], [600, 0.47], [700, 0.23], [800, 0.11], [900, 0.06], [1000, 0.04], [1200, 0.0]]
# Stainless 1.4401/1.4404 (EN 1993-1-2 Annex C, k_0.2p,theta).
STAINLESS_FIRE = [[20, 1.0], [100, 0.82], [200, 0.68], [300, 0.64], [400, 0.6], [500, 0.54], [600, 0.49], [700, 0.4], [800, 0.27], [900, 0.14], [1000, 0.06], [1200, 0.0]]
# Aluminium 6063-T6 (EN 1999-1-2 Table 1, k_o,theta).
ALU_FIRE = [[20, 1.0], [100, 0.91], [150, 0.79], [200, 0.65], [250, 0.38], [300, 0.2], [350, 0.11], [550, 0.0]]
# Copper (annealed; strength falls steadily, melts at 1085).
COPPER_FIRE = [[20, 1.0], [200, 0.85], [400, 0.6], [600, 0.3], [800, 0.1], [1085, 0.0]]
# Normal-weight concrete, siliceous aggregate (EN 1992-1-2 Table 3.1, f_c,theta).
CONCRETE_FIRE = [[20, 1.0], [100, 1.0], [200, 0.95], [300, 0.85], [400, 0.75], [500, 0.6], [600, 0.45], [700, 0.3], [800, 0.15], [900, 0.08], [1000, 0.04], [1100, 0.01], [1200, 0.0]]
# Calcareous aggregate holds on longer (same table).
CALC_FIRE = [[20, 1.0], [100, 1.0], [200, 0.97], [300, 0.91], [400, 0.85], [500, 0.74], [600, 0.6], [700, 0.43], [800, 0.27], [900, 0.15], [1000, 0.06], [1100, 0.02], [1200, 0.0]]
# High-strength concrete, class 2 (EN 1992-1-2 Table 6.1N), and prone to spalling.
HSC_FIRE = [[20, 1.0], [50, 1.0], [100, 0.75], [250, 0.75], [300, 0.7], [400, 0.675], [500, 0.6], [600, 0.45], [700, 0.3], [800, 0.15], [900, 0.08], [1000, 0.04], [1200, 0.0]]
# Lightweight aggregate concrete (EN 1992-1-2 4.2.2: as calcareous, a little better).
LWAC_FIRE = [[20, 1.0], [200, 1.0], [400, 0.88], [600, 0.65], [800, 0.3], [1000, 0.07], [1200, 0.0]]
# Fired clay masonry: barely weakens until well past 600 (EN 1996-1-2 Annex D trends).
CLAY_FIRE = [[20, 1.0], [400, 1.0], [600, 0.9], [800, 0.6], [1000, 0.3], [1200, 0.1]]
# Concrete and calcium silicate masonry units.
BLOCK_FIRE = [[20, 1.0], [300, 0.95], [500, 0.75], [700, 0.45], [900, 0.15], [1100, 0.0]]
# Autoclaved aerated concrete: very little loss (its pores insulate it), cracks past about 700.
AAC_FIRE = [[20, 1.0], [400, 1.0], [600, 0.85], [800, 0.5], [1000, 0.2], [1200, 0.0]]
# Limestone and marble calcine (turn to quicklime) from about 600.
LIME_FIRE = [[20, 1.0], [300, 0.95], [500, 0.8], [600, 0.65], [800, 0.3], [900, 0.1], [1000, 0.0]]
# Granite and sandstone: quartz grains jump in size at 573 and the stone cracks.
QUARTZ_FIRE = [[20, 1.0], [300, 0.9], [500, 0.75], [573, 0.5], [800, 0.3], [1000, 0.1]]
# Earth: dries and hardens, then crumbles.
EARTH_FIRE = [[20, 1.0], [400, 1.0], [700, 0.7], [1000, 0.4]]
# Glass panes and blocks: no real loss of strength until it softens, but a pane cracks from the hot edge long before
# (see cracks_c).
GLASS_FIRE = [[20, 1.0], [500, 0.9], [600, 0.5], [720, 0.0]]
# Timber's strength in its remaining section (EN 1995-1-2 Annex B, compression parallel to the grain); the section
# itself shrinks by char_mm_min (a zero-strength layer of 7 mm under the char).
WOOD_FIRE = [[20, 1.0], [100, 0.25], [300, 0.0]]
# Gypsum gives up its water (keeping the room behind it at about 100 C meanwhile), then crumbles and falls.
GYPSUM_FIRE = [[20, 1.0], [100, 0.8], [200, 0.45], [400, 0.25], [700, 0.0]]
CEMENTITIOUS_BOARD_FIRE = [[20, 1.0], [200, 0.85], [400, 0.6], [600, 0.3], [800, 0.0]]
# Plastics and foams soften and melt.
FOAM_FIRE = [[20, 1.0], [80, 0.5], [100, 0.0]]
BITUMEN_FIRE = [[20, 1.0], [60, 0.6], [100, 0.2], [150, 0.0]]
FABRIC_FIRE = [[20, 1.0], [150, 0.5], [250, 0.0]]
STONE_WOOL_FIRE = [[20, 1.0], [600, 0.9], [1000, 0.5], [1100, 0.0]]


# name: (peak HRR kW/m2, seconds to peak, seconds of embers), for what burns.
FIRE_BEHAVIOUR = {
    "wood": (180, 90, 600), "glulam": (160, 110, 900), "clt": (160, 110, 900), "lvl": (170, 100, 700),
    "oak": (150, 130, 1200), "plywood": (230, 60, 300), "osb": (210, 70, 300), "shingle": (320, 60, 120),
    "membrane": (380, 60, 60), "fabric": (450, 20, 30), "eps": (550, 15, 0), "fixture": (400, 40, 0),
    "sandwich_panel": (150, 120, 60),
}


def fire(euro, rating, retention, ignition=-1, heat=0.0, char=0.0, loss=0.0, melt=-1, cracks=-1, smoke="none", note=""):
    """euro: Euroclass of reaction to fire (EN 13501-1): A1, A2 non-combustible; B to F combustible, F worst.
    rating: typical fire resistance (minutes, as R / REI) of an ordinary element made of it, unprotected.
    ignition: surface temperature (C) at which it lights from a flame, -1 never. heat: heat of combustion (MJ/kg).
    char: char rate (mm/min, EN 1995-1-2 beta_n). loss: mass burnt off once alight (g/m2/s). melt: melts or softens to
    nothing (C), -1 none. cracks: temperature (C) it cracks, spalls or falls away, -1 none. smoke: none/light/heavy/toxic."""
    burns = euro not in ("A1", "A2")
    # Peak heat release (kW/m2, cone calorimeter at about 50 kW/m2), seconds from ignition to that peak, and seconds
    # it glows as embers after the flames die: typical published figures by kind (timber, panels, foams, bitumen).
    hrr, grow, ember = 0, 0, 0   # filled in by mat() from FIRE_BEHAVIOUR
    return {"euroclass": euro, "combustible": burns, "ignition_c": ignition, "heat_mj_kg": heat,
            "hrr_kw_m2": hrr, "grow_s": grow, "ember_s": ember, "smoke_k": {"none": 0.0, "light": 0.2, "heavy": 0.6, "toxic": 0.9}[smoke],
            "char_mm_min": char, "burn_g_m2_s": loss, "melt_c": melt, "cracks_c": cracks, "smoke": smoke,
            "retention": retention, "rating_min": rating, "note": note}


# Every material. game: the tuned game figures for the old materials (kept exactly). real: published properties.
# ref: the old material a new one is scaled from. look: surface (texture), tint and shader settings copied from
# base (an old material's look). debris: the old material whose broken pieces it borrows (fragments.gd pools).
M = {}


def mat(name, label, family, real, fire_, look, game=None, ref=None, debris=None, breaks="", over=None):
    if fire_["combustible"]:
        fire_["hrr_kw_m2"], fire_["grow_s"], fire_["ember_s"] = FIRE_BEHAVIOUR[name]
    M[name] = {"label": label, "family": family, "real": real, "fire": fire_, "look": look, "game": game, "ref": ref,
               "debris": debris or name, "breaks": breaks, "over": over or {}}


def R(rho, fc, ft, fv, E, G, ductile=0, cracks=0, elong=0.0, fy=0.0, fu=0.0, grade=""):
    return {"rho": rho, "fc": fc, "ft": ft, "fv": fv, "E": E, "G": G, "ductile": ductile, "cracks": cracks,
            "elong": elong, "fy": fy, "fu": fu, "grade": grade}


def L(surface, tint=(1, 1, 1), base=None, **params):
    return {"surface": surface, "tint": tint, "base": base or surface, "params": params}


def G_(span, density, reach, safe, crush, bend, shear, E, Gs, tension, ductile=0, cracks=0):
    return {"span": span, "density": density, "reach": reach, "safe_impact": safe, "crush": crush, "bend": bend,
            "shear": shear, "E": E, "G": Gs, "tension": tension, "ductile": ductile, "cracks": cracks}


# ---------------------------------------------------------------- the materials the game had (calibration)
# Their real figures describe what each stands for in the game (a member's material at the level the solver checks
# it: masonry as masonry, not the single brick), and are what new materials of the family are scaled against.
mat("concrete", "Reinforced concrete (C30/37)", "concrete",
    R(2400, 30, 2.9, 2.9, 33, 13.8, cracks=1, grade="C30/37"),
    fire("A1", 120, CONCRETE_FIRE, cracks=400, note="R120 for a 300 mm column or 150 mm slab with 35 mm cover"),
    L("concrete"), G_(5.0, 2.4, 0.9, 3.5, 1800, 1500, 220, 1.8e6, 7.5e5, 260, cracks=1),
    breaks="crushes and chunks, bars hold the pieces together")
mat("steel", "Structural steel (S275)", "steel",
    R(7850, 275, 275, 159, 210, 81, ductile=1, elong=22, fy=275, fu=430, grade="S275"),
    fire("A1", 15, STEEL_FIRE, note="unprotected member; critical temperature about 550 C"),
    L("steel"), G_(6.0, 4.5, 0.8, 8.0, 6000, 90000, 3600, 1.0e7, 3.9e6, 6000, ductile=1),
    breaks="bends and yields, tears at the joints")
mat("wood", "Sawn softwood (C24)", "wood",
    R(420, 21, 24, 4.0, 11.0, 0.69, grade="C24"),
    fire("D", 30, WOOD_FIRE, ignition=300, heat=18, char=0.8, loss=11, smoke="heavy",
         note="R30 for a 100 x 200 mm beam; chars at 0.8 mm/min"),
    L("wood"), G_(10.0, 0.6, 1.0, 3.0, 450, 3200, 120, 1.0e6, 6.5e4, 360),
    breaks="splinters along the grain")
mat("brick", "Red clay brick masonry", "brick",
    R(1900, 7.0, 0.3, 0.3, 4.9, 2.0, cracks=1, grade="fb 20 units, M4 mortar"),
    fire("A1", 120, CLAY_FIRE, note="REI 120 for a 215 mm wall"),
    L("brick"), G_(1.5, 1.9, 1.15, 2.2, 950, 160, 40, 4.0e5, 1.6e5, 20, cracks=1),
    breaks="shears along the mortar into loose bricks")
mat("stone", "Limestone masonry", "stone",
    R(2400, 6.0, 0.25, 0.2, 12, 5.0, cracks=1, grade="dressed limestone, lime mortar"),
    fire("A1", 180, LIME_FIRE, cracks=600, note="calcines past about 600 C"),
    L("stone"), G_(1.5, 2.4, 1.0, 3.0, 750, 320, 45, 1.2e6, 5.0e5, 22, cracks=1),
    breaks="splits into blocks along the beds")
mat("glass", "Float glass (annealed)", "glass",
    R(2500, 1000, 45, 20, 70, 28, grade="soda-lime, EN 572"),
    fire("A1", 0, GLASS_FIRE, melt=720, cracks=150, note="a pane cracks from its hot edge once the gas reaches about 150-200 C"),
    L("glass"), G_(0.0, 2.5, 2.6, 1.2, 60, 5, 10, 7.0e6, 2.9e6, 5),
    breaks="shatters into shards")
mat("fixture", "Light fitting (steel housing, plastic diffuser)", "fixture",
    R(900, 5, 5, 3, 3, 1.2, grade=""),
    fire("D", 0, FOAM_FIRE, ignition=400, heat=30, loss=15, melt=150, smoke="toxic"),
    L("fixture"), G_(0.0, 0.9, 1.2, 1.0, 40, 4, 5, 1.0e5, 4.0e4, 5),
    breaks="knocked apart")
mat("brick_buff", "Yellow stock brick masonry", "brick",
    R(1800, 5.9, 0.26, 0.26, 4.1, 1.7, cracks=1, grade="soft-fired stock brick"),
    fire("A1", 120, CLAY_FIRE), L("brick_buff"),
    G_(1.5, 1.8, 1.2, 2.0, 800, 140, 34, 3.5e5, 1.4e5, 17, cracks=1), breaks="shears along the mortar into loose bricks")
mat("brick_dark", "Engineering brick masonry (class A)", "brick",
    R(2200, 11.0, 0.42, 0.45, 7.7, 3.1, cracks=1, grade="class A engineering brick, fb 125"),
    fire("A1", 180, CLAY_FIRE), L("brick_dark"),
    G_(1.5, 2.2, 1.0, 3.0, 1500, 220, 60, 6.0e5, 2.4e5, 30, cracks=1), breaks="shears along the mortar into loose bricks")
mat("sandstone", "Sandstone masonry", "stone",
    R(2300, 4.8, 0.2, 0.16, 8.0, 3.3, cracks=1, grade="medium-grained sandstone"),
    fire("A1", 120, QUARTZ_FIRE, cracks=573), L("sandstone"),
    G_(1.5, 2.3, 1.15, 2.6, 600, 260, 36, 8.0e5, 3.2e5, 18, cracks=1), breaks="splits and crumbles")
mat("granite", "Granite masonry", "stone",
    R(2700, 12.8, 0.38, 0.4, 25, 10, cracks=1, grade="granite ashlar"),
    fire("A1", 120, QUARTZ_FIRE, cracks=573, note="quartz expands at 573 C and the stone spalls"), L("granite"),
    G_(1.8, 2.7, 0.8, 4.5, 1600, 480, 90, 2.5e6, 1.0e6, 45, cracks=1), breaks="splits into hard blocks")
mat("precast", "Precast concrete (C40/50)", "concrete",
    R(2450, 40, 3.5, 3.5, 35, 14.6, cracks=1, grade="C40/50, factory cast"),
    fire("A1", 90, CONCRETE_FIRE, cracks=400, note="R90 for a typical precast panel or hollow-core plank"), L("precast"),
    G_(5.0, 2.45, 0.85, 3.8, 2100, 1800, 260, 2.2e6, 9.0e5, 300, cracks=1), breaks="crushes and chunks along its joints")
mat("aluminium", "Aluminium cladding and mullions (6063-T6)", "steel",
    R(2700, 160, 160, 92, 70, 27, ductile=1, elong=8, fy=160, fu=195, grade="EN AW-6063 T6"),
    fire("A1", 5, ALU_FIRE, melt=655, note="loses half its strength by about 250 C"), L("aluminium"),
    G_(4.0, 2.7, 0.9, 5.0, 2500, 30000, 1500, 3.5e6, 1.3e6, 2500, ductile=1), breaks="bends and folds")
mat("plaster", "Plasterboard on light studs", "plaster",
    R(700, 3.5, 6.0, 1.5, 2.5, 1.0, grade="12.5 mm gypsum board, EN 520 type A"),
    fire("A2", 30, GYPSUM_FIRE, cracks=600, smoke="light", note="EI 30 for one layer each side of 70 mm studs"), L("plaster"),
    G_(3.0, 0.3, 1.6, 1.4, 120, 60, 12, 1.5e5, 6.0e4, 10), breaks="snaps into flat pale lumps and white dust")
mat("ceiling_tile", "Mineral fibre ceiling tile", "ceiling_tile",
    R(300, 0.5, 0.4, 0.2, 0.3, 0.12, grade="suspended mineral fibre tile"),
    fire("A2", 30, STONE_WOOL_FIRE, cracks=700), L("ceiling_tile"),
    G_(0.6, 0.3, 1.8, 0.8, 8, 1.5, 1.0, 2.0e4, 8.0e3, 1.0), breaks="crumbles to dust")
mat("fabric", "Upholstery: fabric over polyurethane foam", "fabric",
    R(30, 0.1, 0.12, 0.05, 0.005, 0.002, grade="PU foam, 30 kg/m3"),
    fire("E", 0, FABRIC_FIRE, ignition=300, heat=26, loss=25, melt=250, smoke="toxic"), L("fabric"),
    G_(0.3, 0.15, 1.3, 1.5, 30, 3, 4, 1.0e3, 4.0e2, 4), breaks="tears into fibres")
mat("roof_tile", "Clay roof tiles", "brick",
    R(1900, 25, 10, 5, 15, 6, cracks=1, grade="EN 1304 clay tile"),
    fire("A1", 30, CLAY_FIRE, note="Broof(t4) covering; the roof's rating is its timbers'"), L("roof_tile"),
    G_(1.2, 1.9, 1.25, 1.8, 400, 120, 30, 4.0e5, 1.6e5, 15), breaks="snaps into sharp shards")
mat("shingle", "Asphalt shingles on boarding", "wood",
    R(1100, 8, 6, 2, 3, 1.2, grade="glass-fibre asphalt shingle"),
    fire("E", 0, BITUMEN_FIRE, ignition=300, heat=35, loss=20, melt=150, smoke="heavy"), L("shingle"),
    G_(2.0, 1.1, 1.1, 3.0, 200, 400, 40, 4.0e5, 1.6e5, 40), breaks="tears and burns")
mat("corrugated", "Corrugated galvanised steel sheet", "steel",
    R(7850, 280, 280, 162, 210, 81, ductile=1, elong=16, fy=280, fu=360, grade="S280GD+Z, 0.7 mm"),
    fire("A1", 0, STEEL_FIRE, note="cladding only, no fire separation"), L("corrugated"),
    G_(3.0, 0.25, 0.9, 6.0, 900, 6000, 400, 5.0e6, 1.9e6, 900, ductile=1), breaks="bends and tears")

# ---------------------------------------------------------------- new: steels and other metals
mat("steel_s355", "High-strength structural steel (S355)", "steel",
    R(7850, 355, 355, 205, 210, 81, ductile=1, elong=20, fy=355, fu=510, grade="S355JR, EN 10025-2 (A992 Gr 50 is similar)"),
    fire("A1", 15, STEEL_FIRE, note="unprotected; the same loss with heat as S275"),
    L("steel", tint=(0.92, 0.95, 1.0)), ref="steel", debris="steel", breaks="bends and yields, tears at the joints")
mat("steel_s460", "Very high-strength steel (S460)", "steel",
    R(7850, 460, 460, 266, 210, 81, ductile=1, elong=17, fy=460, fu=570, grade="S460M, EN 10025-4"),
    fire("A1", 15, STEEL_FIRE), L("steel", tint=(0.85, 0.88, 0.94)), ref="steel", debris="steel",
    breaks="bends and yields, less ductile than mild steel")
mat("steel_hss", "Hollow section steel tube (S355H)", "steel",
    R(7850, 355, 355, 205, 210, 81, ductile=1, elong=20, fy=355, fu=510, grade="S355J2H, EN 10219 (HSS)"),
    fire("A1", 15, STEEL_FIRE, note="unprotected tube; a filled tube does far better"),
    L("steel", tint=(0.78, 0.8, 0.84), edge_metal=0.65), ref="steel", debris="steel",
    breaks="buckles in a kink when pushed, yields and tears at its ends when pulled")
mat("weathering_steel", "Weathering steel (S355J2W)", "steel",
    R(7850, 355, 355, 205, 210, 81, ductile=1, elong=20, fy=355, fu=510, grade="S355J2W, EN 10025-5 (Corten)"),
    fire("A1", 15, STEEL_FIRE), L("weathering_steel", base="steel", metallic=0.15, edge_metal=0.2), ref="steel", debris="steel",
    breaks="bends and yields; its rust skin flakes")
mat("stainless", "Stainless steel (1.4401 / 316)", "steel",
    R(8000, 220, 220, 127, 200, 77, ductile=1, elong=40, fy=220, fu=530, grade="1.4401, EN 10088"),
    fire("A1", 30, STAINLESS_FIRE, note="keeps more of its strength when hot than carbon steel"),
    L("stainless", base="aluminium", metallic=0.95, edge_metal=0.4), ref="steel", debris="steel",
    breaks="stretches a long way before it tears")
mat("copper", "Copper roofing sheet", "steel",
    R(8940, 200, 200, 115, 117, 45, ductile=1, elong=30, fy=200, fu=250, grade="Cu-DHP R240 half-hard, 0.6 mm"),
    fire("A1", 0, COPPER_FIRE, melt=1085, note="roof covering"), L("copper", base="corrugated", metallic=0.6),
    ref="corrugated", debris="corrugated", breaks="folds and tears")
mat("sandwich_panel", "Insulated sandwich panel (steel skins, PIR core)", "steel",
    R(7850, 280, 280, 162, 210, 81, ductile=1, elong=16, fy=280, fu=360, grade="2 x 0.5 mm steel skins, 100 mm PIR"),
    fire("B", 15, STEEL_FIRE, ignition=400, heat=24, loss=8, smoke="toxic",
         note="B-s2,d0; the PIR core chars and smokes; E 30 at best"),
    L("sandwich_panel", base="corrugated", metallic=0.5), ref="corrugated", debris="corrugated",
    breaks="skins buckle and peel off the foam", over={"density": 0.12, "span": 4.0})

# ---------------------------------------------------------------- new: concretes and cement-based
mat("concrete_hs", "High-strength concrete (C60/75)", "concrete",
    R(2450, 60, 4.4, 4.4, 39, 16.3, cracks=1, grade="C60/75"),
    fire("A1", 90, HSC_FIRE, cracks=300, note="dense paste spalls explosively when wet and heated fast"),
    L("concrete", tint=(0.93, 0.93, 0.95)), ref="concrete", debris="concrete", breaks="crushes suddenly, spalls")
mat("concrete_uhpc", "Ultra-high-performance fibre concrete (UHPC)", "concrete",
    R(2500, 150, 8.0, 8.0, 50, 20.8, cracks=1, grade="UHPFRC, steel fibres, 150 MPa"),
    fire("A1", 60, HSC_FIRE, cracks=250, note="needs polypropylene fibres or it spalls"),
    L("precast", tint=(0.98, 0.98, 1.0)), ref="concrete", debris="precast", breaks="fibres hold it in cracked slabs")
mat("concrete_light", "Lightweight aggregate concrete (LC25/28)", "concrete",
    R(1800, 25, 2.2, 2.2, 18, 7.5, cracks=1, grade="LC25/28, D1.8, expanded clay aggregate"),
    fire("A1", 120, LWAC_FIRE, note="its porous aggregate makes it better in fire than normal concrete"),
    L("concrete", tint=(0.9, 0.86, 0.8)), ref="concrete", debris="concrete", breaks="crushes into lighter, pitted chunks")
mat("fibre_cement", "Fibre cement board", "plaster",
    R(1600, 40, 18, 4, 9, 3.6, grade="EN 12467 class 4"),
    fire("A2", 30, CEMENTITIOUS_BOARD_FIRE, cracks=400, note="A2-s1,d0"),
    L("fibre_cement", base="plaster", macro_strength=0.06), ref="plaster", debris="plaster",
    breaks="snaps into flat brittle plates")

# ---------------------------------------------------------------- new: masonry units
mat("cinder_block", "Hollow concrete block masonry (CMU)", "stone",
    R(1350, 5.0, 0.2, 0.2, 5.0, 2.0, cracks=1, grade="440 x 215 x 215 hollow dense block, 7.3 MPa units"),
    fire("A1", 90, BLOCK_FIRE, note="REI 90 for a 140 mm hollow block wall"),
    L("cinder_block", base="concrete", parallax_depth=0.025), ref="stone", debris="stone", breaks="cracks through the webs, blocks split")
mat("aac", "Autoclaved aerated concrete block", "stone",
    R(500, 2.8, 0.15, 0.15, 1.75, 0.7, cracks=1, grade="AAC 3.5/500, thin-bed mortar"),
    fire("A1", 240, AAC_FIRE, note="EI 240 for a 100 mm wall: one of the best in fire"),
    L("aac", base="plaster", macro_strength=0.05), ref="stone", debris="stone", breaks="crumbles into soft pale chunks")
mat("clay_block", "Hollow fired clay block (perforated)", "brick",
    R(800, 4.0, 0.15, 0.2, 4.0, 1.6, cracks=1, grade="vertically perforated clay block, 10 MPa units"),
    fire("A1", 120, CLAY_FIRE), L("clay_block", base="brick_buff"), ref="brick", debris="brick",
    breaks="shatters along its perforations")
mat("calcium_silicate", "Calcium silicate (sand-lime) brick masonry", "brick",
    R(1900, 9.0, 0.35, 0.3, 7.2, 2.9, cracks=1, grade="EN 771-2, 20 MPa units"),
    fire("A1", 120, BLOCK_FIRE, note="EI 120 for a 100 mm wall"),
    L("calcium_silicate", base="brick_buff"), ref="brick", debris="brick", breaks="shears along the mortar")
mat("terracotta", "Architectural terracotta", "brick",
    R(1900, 10, 0.4, 0.35, 7, 2.8, cracks=1, grade="hollow fired-clay facing units, 30 MPa units"),
    fire("A1", 60, CLAY_FIRE, note="its hollow units crack from the steel fixings expanding"),
    L("terracotta", base="roof_tile"), ref="brick", debris="brick", breaks="cracks into curved shards")
mat("glazed_tile", "Glazed brick and ceramic tile facing", "brick",
    R(2000, 12, 0.45, 0.4, 8.4, 3.4, cracks=1, grade="glazed facing brick / EN 14411 tile, 40 MPa units"),
    fire("A1", 60, CLAY_FIRE, cracks=600, note="the glaze crazes and spalls off from about 600 C"),
    L("glazed_tile", base="brick_dark", metallic=0.0), ref="brick", debris="brick", breaks="shatters into glossy shards")
mat("rammed_earth", "Stabilised rammed earth", "stone",
    R(1950, 3.0, 0.3, 0.25, 3.0, 1.2, cracks=1, grade="6% cement-stabilised, 300 mm walls"),
    fire("A1", 180, EARTH_FIRE), L("rammed_earth", base="sandstone"), ref="stone", debris="sandstone",
    breaks="crumbles into lumps and a lot of dust")
mat("marble", "Marble cladding and masonry", "stone",
    R(2700, 12.0, 0.6, 0.35, 50, 20, cracks=1, grade="Carrara-type marble"),
    fire("A1", 120, LIME_FIRE, cracks=500, note="bows and calcines; thin cladding cracks first"),
    L("marble", base="granite"), ref="granite", debris="granite", breaks="splits into hard white blocks")
mat("glass_block", "Glass block", "glass",
    R(1800, 7.0, 0.25, 0.3, 20, 8, grade="190 x 190 x 80 hollow pressed glass blocks"),
    fire("A1", 30, GLASS_FIRE, melt=720, cracks=400, note="E 30 to EI 60 for fire-rated panels"),
    L("glass_block", base="granite", metallic=0.0, macro_strength=0.02), ref="granite", debris="glass",
    breaks="cracks and shatters block by block", over={"span": 0.6})

# ---------------------------------------------------------------- new: timber and wood-based
mat("glulam", "Glued laminated timber (GL24h)", "wood",
    R(420, 24, 24, 3.5, 11.5, 0.65, grade="GL24h, EN 14080"),
    fire("D", 60, WOOD_FIRE, ignition=300, heat=18, char=0.65, loss=10, smoke="heavy",
         note="R60 for a 140 x 400 mm beam; chars at 0.65 mm/min"),
    L("glulam", base="wood"), ref="wood", debris="wood", breaks="splinters and splits along its glue lines")
mat("clt", "Cross-laminated timber panels (CLT)", "wood",
    R(470, 21, 21, 2.0, 10, 0.5, grade="5-layer CLT, C24 lamellae"),
    fire("D", 90, WOOD_FIRE, ignition=300, heat=18, char=0.65, loss=10, cracks=300, smoke="heavy",
         note="REI 90 for a 160 mm floor; charred layers can fall off and the char rate jumps"),
    L("clt", base="wood"), ref="wood", debris="wood", breaks="splits into layered boards")
mat("lvl", "Laminated veneer lumber (LVL)", "wood",
    R(510, 35, 44, 4.1, 13.8, 0.6, grade="Kerto-S type LVL"),
    fire("D", 60, WOOD_FIRE, ignition=300, heat=18, char=0.65, loss=10, smoke="heavy"),
    L("lvl", base="wood"), ref="wood", debris="wood", breaks="splinters into thin veneers")
mat("oak", "Oak hardwood (D40)", "wood",
    R(700, 26, 40, 4.0, 13, 0.81, grade="D40, EN 338"),
    fire("D", 60, WOOD_FIRE, ignition=320, heat=17, char=0.55, loss=9, smoke="heavy",
         note="hardwood chars more slowly (0.55 mm/min)"),
    L("oak", base="wood", tint=(0.9, 0.85, 0.78)), ref="wood", debris="wood", breaks="tough, splinters in long fibres")
mat("plywood", "Structural plywood", "wood",
    R(550, 20, 30, 3.0, 8.0, 0.5, grade="EN 636-2, 18 mm"),
    fire("D", 15, WOOD_FIRE, ignition=290, heat=17, char=1.0, loss=12, smoke="heavy",
         note="thin sheets: 18 mm lasts about 15 minutes"),
    L("plywood", base="wood"), ref="wood", debris="wood", breaks="tears into plies")
mat("osb", "Oriented strand board (OSB/3)", "wood",
    R(620, 15, 18, 3.0, 4.9, 0.05, grade="OSB/3, EN 300"),
    fire("D", 15, WOOD_FIRE, ignition=280, heat=18, char=0.9, loss=12, smoke="heavy"),
    L("osb", base="wood"), ref="wood", debris="wood", breaks="crumbles into strands")

# ---------------------------------------------------------------- new: roofs, membranes, insulation
mat("slate", "Natural slate roofing", "brick",
    R(2800, 100, 60, 15, 80, 32, cracks=1, grade="EN 12326, 5 mm slates"),
    fire("A1", 30, LIME_FIRE, cracks=600, note="Broof(t4); slates split and fall in heat"),
    L("slate", base="roof_tile", metallic=0.05), ref="roof_tile", debris="roof_tile", breaks="splits into thin plates")
mat("membrane", "Bituminous roofing membrane", "wood",
    R(1100, 5, 8, 2, 0.5, 0.2, grade="SBS modified bitumen, 2 layers"),
    fire("E", 0, BITUMEN_FIRE, ignition=300, heat=38, loss=22, melt=120, smoke="heavy",
         note="softens and runs; burns with thick smoke"),
    L("membrane", base="shingle"), ref="shingle", debris="shingle", breaks="tears and sags")
mat("mineral_wool", "Stone wool insulation", "fabric",
    R(100, 0.04, 0.01, 0.01, 0.001, 0.0004, grade="facade slab, 100 kg/m3"),
    fire("A1", 0, STONE_WOOL_FIRE, melt=1000, note="non-combustible; protects what it covers"),
    L("mineral_wool", base="fabric"), ref="fabric", debris="plaster", breaks="tears into fibrous lumps", over={"density": 0.12})
mat("eps", "Expanded polystyrene insulation (EPS)", "fabric",
    R(20, 0.1, 0.15, 0.08, 0.005, 0.002, grade="EPS 100"),
    fire("E", 0, FOAM_FIRE, ignition=350, heat=40, loss=30, melt=100, smoke="toxic",
         note="shrinks away from heat at 100 C, then melts and burns with drips"),
    L("eps", base="plaster", macro_strength=0.02), ref="fabric", debris="plaster", breaks="crumbles into beads", over={"density": 0.03})


# ---------------------------------------------------------------- deriving game figures
GAME_KEYS = ["span", "density", "reach", "safe_impact", "crush", "bend", "shear", "E", "G", "tension", "ductile", "cracks"]


def derive(name):
    m = M[name]
    if m["game"] is not None:
        return m["game"]
    ref = M[m["ref"]]
    g0, r0, r = ref["game"], ref["real"], m["real"]
    strong = (lambda x: x["fy"]) if r["fy"] > 0 and r0["fy"] > 0 else (lambda x: x["fc"])
    bendf = (lambda x: x["fy"]) if r["fy"] > 0 and r0["fy"] > 0 else (lambda x: x["ft"])
    k_rho = r["rho"] / r0["rho"]
    specific = (bendf(r) / r["rho"]) / (bendf(r0) / r0["rho"])
    g = {
        "density": g0["density"] * k_rho,
        "crush": g0["crush"] * strong(r) / strong(r0),
        "bend": g0["bend"] * bendf(r) / bendf(r0),
        "shear": g0["shear"] * r["fv"] / r0["fv"],
        "tension": g0["tension"] * bendf(r) / bendf(r0),
        "E": g0["E"] * r["E"] / r0["E"],
        "G": g0["G"] * r["G"] / r0["G"],
        # Reach out from a support: grows with strength for its weight, gently.
        "span": g0["span"] * min(max(math.sqrt(specific), 0.5), 1.6),
        # A blast carries further through what is lighter and weaker.
        "reach": g0["reach"] * min(max(math.sqrt((strong(r0) * r0["rho"]) / (strong(r) * r["rho"])) ** 0.5, 0.7), 1.8),
        # A knock it takes unhurt: with its toughness, roughly the square root of its strength in pull.
        "safe_impact": g0["safe_impact"] * min(max(math.sqrt(bendf(r) / bendf(r0)), 0.4), 2.5),
        "ductile": r["ductile"],
        "cracks": r["cracks"],
    }
    if g0["span"] == 0.0:
        g["span"] = 0.0
    g.update(m["over"])
    return g


def gd(v, ind=0):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        if v != 0 and (abs(v) >= 1e5 or abs(v) < 1e-3):
            return "%.4g" % v
        s = ("%.4f" % v).rstrip("0")
        return s + "0" if s.endswith(".") else s
    if isinstance(v, str):
        return '"%s"' % v.replace('"', '\\"')
    if isinstance(v, (list, tuple)):
        return "[" + ", ".join(gd(x) for x in v) + "]"
    if isinstance(v, dict):
        return "{" + ", ".join('"%s": %s' % (k, gd(x)) for k, x in v.items()) + "}"
    raise TypeError(v)


def rnd(x):
    if isinstance(x, float):
        if x == 0:
            return 0.0
        d = max(0, 3 - int(math.floor(math.log10(abs(x)))))
        return round(x, d) if d > 0 else float(round(x, -int(math.floor(math.log10(abs(x)))) + 2))
    return x


ORDER = list(M.keys())
OLD = [n for n in ORDER if M[n]["game"] is not None]
NEW = [n for n in ORDER if M[n]["game"] is None]
# The solver's material index order: the old ones first in their old order (StructureSolver.GLASS is 5), new after.
SOLVER_ORDER = ["concrete", "steel", "wood", "brick", "stone", "glass", "fixture", "brick_buff", "brick_dark", "sandstone",
                "granite", "precast", "aluminium", "plaster", "ceiling_tile", "fabric", "roof_tile", "shingle", "corrugated"]
assert sorted(SOLVER_ORDER) == sorted(OLD), set(OLD) ^ set(SOLVER_ORDER)
NAMES = SOLVER_ORDER + NEW

lines = []
w = lines.append
w("class_name MaterialLib")
w("extends RefCounted")
w("## Block City's materials, all in one place: what each weighs, how strong and stiff it is, how it breaks, how it")
w("## burns and how it looks. Written by tools/gen_materials.py from real published engineering data; edit that and")
w("## run it again (python3 godot/block-city/tools/gen_materials.py), not this file.")
w("##")
w("## Each entry of LIB holds:")
w("##   label, family (how it breaks, sparks and throws dust: Structure.family), breaks (in words), debris (the material")
w("##     whose broken pieces it borrows in fragments.gd), surface (its texture in textures/), base (the material whose")
w("##     shader settings its look starts from), tint (Color), look (shader settings over base's).")
w("##   Game figures, as the solvers read them (tonnes-force per square metre, t/m3): span, density, reach, safe_impact")
w("##     (Structure.MATERIALS), crush, bend, shear (StructureSolver.STRENGTH), E, G, tension, ductile, cracks")
w("##     (FrameSolver.STIFF). The materials the game had keep their tuned figures; new ones are scaled from one of them")
w("##     (ref) in proportion to the real figures below.")
w("##   real: the published properties: rho (kg/m3), fc, ft, fv, fy, fu (MPa: compression, tension or bending, shear,")
w("##     yield, ultimate), E, G (GPa), elong (% at break), ductile, cracks, grade.")
w("##   fire: euroclass (EN 13501-1 reaction to fire: A1 and A2 do not burn, B to F do, F worst), combustible,")
w("##     ignition_c (surface temperature it lights at from a flame, -1 never), heat_mj_kg (heat of combustion), char_mm_min")
w("##     (char rate, EN 1995-1-2), burn_g_m2_s (mass burnt off once alight), melt_c (melts or softens away, -1 never),")
w("##     cracks_c (cracks, spalls or falls away, -1 never), smoke (none/light/heavy/toxic) and smoke_k (0 to 1, how sooty),")
w("##     hrr_kw_m2 (peak heat release, cone calorimeter), grow_s (seconds from ignition to that peak), ember_s (seconds it")
w("##     glows after its flames die), retention ([[temperature C, share of strength kept],")
w("##     ...], from the Eurocode fire parts), rating_min (fire resistance of an ordinary unprotected element in minutes,")
w("##     as R or REI), note.")
w("## Read fire data with fire(m) and strength at a temperature with strength_at(m, celsius).")
w("")
w("## Every material, in the solvers' index order: the first 19 never move (StructureSolver.GLASS is 5).")
w("const NAMES := %s" % gd(NAMES))
w("")
w("## The materials added on Dec 29 (all of NAMES after the first 19).")
w("const ADDED := %s" % gd(NEW))
w("")
fams = {n: M[n]["family"] for n in NAMES if M[n]["family"] != n}
w("## How each breaks, burns, sparks and throws dust: as its family does (Structure.family).")
w("const FAMILY := %s" % gd(fams))
w("")
w("const LIB := {")
for n in NAMES:
    m = M[n]
    g = derive(n)
    e = {"label": m["label"], "family": m["family"], "breaks": m["breaks"], "debris": m["debris"],
         "surface": m["look"]["surface"], "base": m["look"]["base"],
         "tint": "TINT", "look": m["look"]["params"]}
    if m["ref"]:
        e["ref"] = m["ref"]
    for k in GAME_KEYS:
        v = g[k]
        e[k] = int(v) if k in ("ductile", "cracks") else float(rnd(float(v)))
    e["real"] = {k: (rnd(float(v)) if isinstance(v, (int, float)) and k not in ("ductile", "cracks") else v) for k, v in m["real"].items()}
    f = dict(m["fire"])
    f["retention"] = [[int(t), float(k)] for t, k in f["retention"]]
    e["fire"] = f
    s = gd(e).replace('"tint": "TINT"', '"tint": Color(%s)' % ", ".join(gd(float(x)) for x in m["look"]["tint"]))
    w('\t"%s": %s,' % (n, s))
w("}")
w("")
w("")
w("## The fire data of material m (see LIB): an empty dictionary for an unknown material.")
w("static func fire(m: String) -> Dictionary:")
w("\treturn LIB[m].fire if LIB.has(m) else {}")
w("")
w("")
w("## The share of its strength (0 to 1) material m keeps at a temperature (C), from its retention curve.")
w("static func strength_at(m: String, celsius: float) -> float:")
w("\tif not LIB.has(m):")
w("\t\treturn 1.0")
w("\tvar r: Array = LIB[m].fire.retention")
w("\tif celsius <= float(r[0][0]):")
w("\t\treturn float(r[0][1])")
w("\tfor k in range(1, r.size()):")
w("\t\tif celsius <= float(r[k][0]):")
w("\t\t\tvar t := (celsius - float(r[k - 1][0])) / maxf(float(r[k][0]) - float(r[k - 1][0]), 1e-6)")
w("\t\t\treturn lerpf(float(r[k - 1][1]), float(r[k][1]), t)")
w("\treturn float(r[r.size() - 1][1])")
w("")
w("")
w("## Whether material m burns at all (Euroclass B to F).")
w("static func combustible(m: String) -> bool:")
w("\treturn LIB.has(m) and bool(LIB[m].fire.combustible)")
w("")
w("")
w("## The material whose broken pieces m borrows (fragments.gd keeps pools for the old materials only).")
w("static func debris(m: String) -> String:")
w("\treturn String(LIB[m].debris) if LIB.has(m) else m")
w("")

with open(OUT, "w") as fh:
    fh.write("\n".join(lines))
print("wrote", OUT, len(NAMES), "materials,", len(NEW), "new")
for n in NEW:
    g = derive(n)
    print("%-18s dens %.3g crush %.4g bend %.4g shear %.4g E %.3g span %.2f reach %.2f safe %.2f" % (
        n, g["density"], g["crush"], g["bend"], g["shear"], g["E"], g["span"], g["reach"], g["safe_impact"]))

# ---------------------------------------------------------------- the table for people (docs/materials.md)
DOC = os.path.join(HERE, "..", "docs", "materials.md")
d = ["# Block City materials", "",
     "Written by `tools/gen_materials.py` with `scripts/materials.gd` (the registry the game reads). Real figures are",
     "typical or characteristic published values; game figures of the new materials are scaled from a tuned material",
     "of the same family in proportion to them. Fire: Euroclass of reaction to fire (EN 13501-1), the fire resistance",
     "of an ordinary unprotected element in minutes, ignition temperature, char rate and the share of strength kept at",
     "600 C (Eurocode fire parts).", "",
     "| Material | Family | Density kg/m3 | Compression MPa | Tension/bending MPa | E GPa | Breaks | Euroclass | Fire rating min | Ignites C | Char mm/min | Strength at 600 C |",
     "|---|---|---|---|---|---|---|---|---|---|---|---|"]
def at(ret, t):
    for k in range(1, len(ret)):
        if t <= ret[k][0]:
            a, b = ret[k - 1], ret[k]
            return a[1] + (b[1] - a[1]) * (t - a[0]) / (b[0] - a[0])
    return ret[-1][1]
for n in NAMES:
    m = M[n]; r = m["real"]; f = m["fire"]
    comp = r["fy"] if r["fy"] else r["fc"]
    ten = r["fu"] if r["fu"] else r["ft"]
    d.append("| %s (`%s`) | %s | %g | %g | %g | %g | %s | %s | %s | %s | %s | %.2f |" % (
        m["label"], n, m["family"], r["rho"], comp, ten, r["E"], m["breaks"], f["euroclass"], f["rating_min"],
        f["ignition_c"] if f["ignition_c"] > 0 else "-", f["char_mm_min"] or "-", at(f["retention"], 600)))
with open(DOC, "w") as fh:
    fh.write("\n".join(d) + "\n")
print("wrote", DOC)
