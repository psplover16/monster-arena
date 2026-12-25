#!/usr/bin/env python3
"""Batch A/D: import skill_show idle sprites for all 11 families.

Source: ~/workspace/skill_show/families/<family>/<dir>/atlas-idle-*.png.b64
(384px frames; goblin wolf-tamer is webp 192px frames, goblin gunner has
no idle so its shoot strip is used). Slime has no sprite atlas in
skill_show (programmatic SlimeArt), so its two strips are drawn
programmatically here in the same green palette. Each strip is
downscaled to 128px frames and written to
assets/sprites/<monster_id>.png as a horizontal strip
(frames = width / 128). Re-run after skill_show art updates:

    python3 scripts/import_sprites.py [skill_show_families_dir]
"""
import base64
import io
import json
import os
import sys

from PIL import Image, ImageDraw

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
    # undead
    "ghost": ("undead", "undead-ghost"),
    "skeleton_archer": ("undead", "undead-skeleton-archer"),
    "zombie": ("undead", "undead-zombie"),
    "ghoul": ("undead", "undead-ghoul"),
    "skeleton_swordsman": ("undead", "undead-skeleton-swordsman"),
    "necromancer": ("undead", "undead-necromancer"),
    "undead_knight": ("undead", "undead-knight"),
    "wraith": ("undead", "undead-wraith"),
    "bone_colossus": ("undead", "undead-bone-colossus"),
    "death_knight": ("undead", "undead-death-knight"),
    "lich": ("undead", "undead-lich"),
    # vampire
    "blood_servant": ("vampire", "vamp-servant"),
    "vampire_bat": ("vampire", "vamp-bat"),
    "newborn_vampire": ("vampire", "vamp-newborn"),
    "blood_leech": ("vampire", "vamp-leech"),
    "blood_knight": ("vampire", "vamp-knight"),
    "night_hunter": ("vampire", "vamp-hunter"),
    "blood_mage": ("vampire", "vamp-mage"),
    "blood_priest": ("vampire", "vamp-priest"),
    "countess": ("vampire", "vamp-countess"),
    "blood_beast": ("vampire", "vamp-beast"),
    "vampire_king": ("vampire", "vamp-king"),
    # demon
    "imp": ("demon", "demon-imp"),
    "demon_archer": ("demon", "demon-archer"),
    "hellhound": ("demon", "demon-hellhound"),
    "demon_warlock": ("demon", "demon-warlock"),
    "demon_sniper": ("demon", "demon-sniper"),
    "demon_priest": ("demon", "demon-priest"),
    "succubus": ("demon", "demon-succubus"),
    "demon_cannoneer": ("demon", "demon-cannoneer"),
    "heavy_knight": ("demon", "demon-heavy-knight"),
    "abyss_general": ("demon", "demon-abyss-general"),
    "demon_king": ("demon", "demon-king"),
    # mech
    "bomber_wheel": ("mech", "mech-bomber"),
    "patrol_bot": ("mech", "mech-patrol"),
    "shocker_bot": ("mech", "mech-shocker"),
    "repair_bot": ("mech", "mech-repair"),
    "hover_turret": ("mech", "mech-hover-turret"),
    "magnet_bot": ("mech", "mech-magnet"),
    "hammer_bot": ("mech", "mech-hammer"),
    "missile_bot": ("mech", "mech-missile"),
    "titan_mech": ("mech", "mech-titan"),
    "annihilator": ("mech", "mech-annihilator"),
    "mech_colossus": ("mech", "mech-colossus"),
    # fallen elf
    "elf_scout": ("elf", "elf-scout"),
    "shadow_assassin": ("elf", "elf-assassin"),
    "vine_demon": ("elf", "elf-vine"),
    "night_owl": ("elf", "elf-owl"),
    "elf_swordsman": ("elf", "elf-swordsman"),
    "moon_priest": ("elf", "elf-priest"),
    "thorn_guard": ("elf", "elf-thorn-guard"),
    "shadow_dancer": ("elf", "elf-shadow-dancer"),
    "elf_ranger": ("elf", "elf-ranger"),
    "nightmare_knight": ("elf", "elf-nightmare-knight"),
    "elf_queen": ("elf", "elf-queen"),
    # lava
    "lava_worm": ("lava", "lava-worm"),
    "fire_elemental": ("lava", "lava-fire-elemental"),
    "ash_imp": ("lava", "lava-ash-imp"),
    "lava_bat": ("lava", "lava-bat"),
    "lava_guardian": ("lava", "lava-guardian"),
    "pyromancer": ("lava", "lava-pyromancer"),
    "lava_archer": ("lava", "lava-archer"),
    "obsidian_knight": ("lava", "lava-obsidian-knight"),
    "lava_giant": ("lava", "lava-giant"),
    "flame_general": ("lava", "lava-general"),
    "lava_overlord": ("lava", "lava-overlord"),
    # void
    "void_larva": ("void", "void-larva"),
    "beholder": ("void", "void-beholder"),
    "shadow_bug": ("void", "void-shadow-bug"),
    "void_jellyfish": ("void", "void-jellyfish"),
    "void_walker": ("void", "void-walker"),
    "star_priest": ("void", "void-priest"),
    "void_guardian": ("void", "void-guardian"),
    "rift_archer": ("void", "void-archer"),
    "void_devourer": ("void", "void-devourer"),
    "dark_star_knight": ("void", "void-knight"),
    "void_sovereign": ("void", "void-sovereign"),
}

# Slime: no atlas in skill_show (programmatic SlimeArt, green
# #6fce5e palette); drawn here as an 8-frame squash idle strip.
SLIME = {
    "small_slime": ("slime", "slime-small"),
    "slime_king": ("slime", "slime-king"),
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


def draw_slime(king=False):
    """8-frame 128px squash idle strip, SlimeArt green palette."""
    frames = 8
    img = Image.new("RGBA", (frames * FRAME, FRAME), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    body = (111, 206, 94, 255) if not king else (84, 184, 74, 255)
    dark = (52, 128, 46, 255)
    light = (168, 232, 140, 255)
    for i in range(frames):
        # squash cycle: wide/flat <-> narrow/tall
        t = [0, 0.5, 1, 0.5, 0, -0.5, -1, -0.5][i]
        w = (92 if king else 76) + t * 10
        h = (84 if king else 62) - t * 10
        cx = i * FRAME + FRAME / 2
        base = 112
        d.ellipse([cx - w / 2, base - h, cx + w / 2, base],
                  fill=body, outline=dark, width=3)
        d.ellipse([cx - w / 4, base - h + 8, cx - w / 4 + 18,
                   base - h + 24], fill=light)
        ey = base - h * 0.45
        for ex in (-14, 14):
            d.ellipse([cx + ex - 5, ey - 7, cx + ex + 5, ey + 7],
                      fill=(30, 50, 28, 255))
            d.ellipse([cx + ex - 2, ey - 5, cx + ex + 2, ey - 1],
                      fill=(255, 255, 255, 255))
        d.arc([cx - 10, ey + 4, cx + 10, ey + 18], 15, 165,
              fill=dark, width=3)
        if king:  # crown
            top = base - h
            d.polygon([(cx - 22, top + 6), (cx - 22, top - 14),
                       (cx - 11, top - 2), (cx, top - 18),
                       (cx + 11, top - 2), (cx + 22, top - 14),
                       (cx + 22, top + 6)],
                      fill=(245, 197, 66, 255), outline=(160, 110, 20, 255))
    return img


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    project = os.path.dirname(here)
    families = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser(
        "~/workspace/skill_show/families")
    out_dir = os.path.join(project, "assets", "sprites")
    os.makedirs(out_dir, exist_ok=True)

    # Cross-check mapping against game data (112 monsters, name match).
    with open(os.path.join(project, "data", "monsters.json"),
              encoding="utf-8") as fh:
        monsters = json.load(fh)["monsters"]
    game_ids = [m["id"] for m in monsters]
    assert sorted(game_ids) == sorted(list(MAPPING) + list(SLIME)), (
        set(game_ids) ^ set(list(MAPPING) + list(SLIME)))

    total = 0
    manifest = {}
    for m in monsters:
        mid, name = m["id"], m["name"]
        family, subdir = MAPPING.get(mid) or SLIME[mid]
        monster_dir = os.path.join(families, family, subdir)
        with open(os.path.join(monster_dir, "monster.json"),
                  encoding="utf-8") as fh:
            src_name = json.load(fh)["name"]
        assert src_name == name, (mid, name, src_name)
        if mid in SLIME:
            out = draw_slime(king=(mid == "slime_king"))
            frames = out.width // FRAME
            atlas = "programmatic-slime"
        else:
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
