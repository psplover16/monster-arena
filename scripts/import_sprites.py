#!/usr/bin/env python3
"""Batch A: import skill_show Demo 3-family idle sprites into the game.

Source: ~/workspace/skill_show/families/<family>/<dir>/atlas-idle-*.png.b64
(384px frames; goblin wolf-tamer is webp 192px frames, goblin gunner has
no idle so its shoot strip is used). Each strip is decoded, downscaled to
128px frames and written to assets/sprites/<monster_id>.png as a horizontal
strip (frames = width / 128). Re-run after skill_show art updates:

    python3 scripts/import_sprites.py [skill_show_families_dir]
"""
import base64
import io
import json
import os
import sys

from PIL import Image

FRAME = 128  # output frame size (px, square)

# game monster id -> (family, skill_show dir, preferred atlas globs in order)
MAPPING = {
    # dragon
    "young_dragon": ("dragon", "dragon-young"),
    "dragon_scout": ("dragon", "dragon-scout"),
    "lava_lizard": ("dragon", "dragon-lava-lizard"),
    "wyvern_bat": ("dragon", "dragon-wing-bat"),
    "dragon_lancer": ("dragon", "dragon-spearman"),
    "dragon_mage": ("dragon", "dragon-mage"),
    "dragon_guard": ("dragon", "dragon-scale-guard"),
    "wyvern": ("dragon", "dragon-wyvern"),
    "adult_dragon": ("dragon", "dragon-adult"),
    "dragon_knight": ("dragon", "dragon-blood-knight"),
    "ancient_dragon": ("dragon", "dragon-ancient"),
    # deepsea
    "murloc": ("deepsea", "deepsea-fishman"),
    "jellyfish": ("deepsea", "deepsea-jellyfish"),
    "hermit_crab": ("deepsea", "deepsea-hermit-crab"),
    "sea_snake": ("deepsea", "deepsea-sea-serpent"),
    "murloc_hunter": ("deepsea", "deepsea-fishman-hunter"),
    "sea_witch": ("deepsea", "deepsea-witch"),
    "giant_crab": ("deepsea", "deepsea-giant-crab"),
    "electric_eel": ("deepsea", "deepsea-electric-eel"),
    "orca_warrior": ("deepsea", "deepsea-tiger-shark"),
    "kraken_young": ("deepsea", "deepsea-kraken"),
    "abyss_lord": ("deepsea", "deepsea-overlord"),
    # goblin
    "goblin_spearman": ("goblin", "goblin-gunner-sheet"),  # 哥布林槍手
    "goblin_slinger": ("goblin", "goblin-slinger-sheet"),
    "goblin_thief": ("goblin", "goblin-thief-sheet"),
    "goblin_blowgunner": ("goblin", "goblin-blowgun-sheet"),
    "goblin_blade": ("goblin", "goblin-knife-sheet"),
    "goblin_shield": ("goblin", "goblin-shield-sheet"),
    "goblin_wolf_rider": ("goblin", "goblin-wolf-tamer"),
    "goblin_shaman": ("goblin", "goblin-shaman-sheet"),
    "goblin_berserker": ("goblin", "goblin-berserk-sheet"),
    "goblin_assassin": ("goblin", "goblin-assassin-sheet"),
    "goblin_warlord": ("goblin", "goblin-warlord-sheet"),
}

# Atlas preference: idle first (8-frame 3072 strip), then static, then the
# gunner's shoot strip (only action strip it has besides rally).
ATLAS_PREFS = [
    "atlas-idle-3072x384.png.b64",
    "atlas-idle-2688x384.png.b64",
    "atlas-idle-2304x384.png.b64",
    "atlas-idle-1920x384.png.b64",
    "atlas-static-1536x192.webp.b64",
    "atlas-shoot-3072x384.png.b64",
]


def pick_atlas(monster_dir):
    for name in ATLAS_PREFS:
        path = os.path.join(monster_dir, name)
        if os.path.exists(path):
            return path
    # Fallback: any atlas-idle* / atlas-static* file.
    for name in sorted(os.listdir(monster_dir)):
        if name.startswith(("atlas-idle", "atlas-static")) and name.endswith(".b64"):
            return os.path.join(monster_dir, name)
    return None


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    project = os.path.dirname(here)
    families = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser(
        "~/workspace/skill_show/families")
    out_dir = os.path.join(project, "assets", "sprites")
    os.makedirs(out_dir, exist_ok=True)

    # Cross-check mapping against game data (33 monsters, name match).
    with open(os.path.join(project, "data", "monsters.json"),
              encoding="utf-8") as fh:
        monsters = json.load(fh)["monsters"]
    game_ids = [m["id"] for m in monsters]
    assert sorted(game_ids) == sorted(MAPPING), (
        set(game_ids) ^ set(MAPPING))

    total = 0
    manifest = {}
    for m in monsters:
        mid, name = m["id"], m["name"]
        family, subdir = MAPPING[mid]
        monster_dir = os.path.join(families, family, subdir)
        with open(os.path.join(monster_dir, "monster.json"),
                  encoding="utf-8") as fh:
            src_name = json.load(fh)["name"]
        assert src_name == name, (mid, name, src_name)
        atlas = pick_atlas(monster_dir)
        assert atlas, mid
        with open(atlas, "rb") as fh:
            raw = base64.b64decode(fh.read())
        img = Image.open(io.BytesIO(raw)).convert("RGBA")
        w, h = img.size
        assert w % h == 0, (mid, img.size)
        frames = w // h
        out = img.resize((frames * FRAME, FRAME), Image.LANCZOS)
        out_path = os.path.join(out_dir, mid + ".png")
        out.save(out_path, optimize=True)
        size = os.path.getsize(out_path)
        total += size
        manifest[mid] = {"frames": frames, "source": os.path.basename(atlas)}
        print(f"{mid:18s} {name:8s} {os.path.basename(atlas):36s} "
              f"frames={frames} {size/1024:.1f}KB")
    with open(os.path.join(out_dir, "manifest.json"), "w",
              encoding="utf-8") as fh:
        json.dump(manifest, fh, ensure_ascii=False, indent=1, sort_keys=True)
    print(f"TOTAL {len(manifest)} monsters, {total/1024/1024:.2f} MB")


if __name__ == "__main__":
    main()
