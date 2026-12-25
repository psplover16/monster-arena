#!/usr/bin/env python3
"""Batch D: build data/monsters.json for all 11 families (112 species).

Sources (planning docs, not in repo):
  ~/workspace/your_files/monster-arena/怪物數值表-其餘八家族.md (stats)
  ~/workspace/your_files/monster-arena/怪物平衡校準報告.md   (calibrated costs)
Existing 33 Demo monsters are preserved verbatim (stats + individual
skills), except ancient_dragon cost 55 -> 60 (SDD 16.7: four strongest
bosses take the 60 cap). New monsters get role-template individual
skills (name/shape/CD below; the stat tables do not list them).

Rulings applied:
  - lesser unit_cost clamped to 4-7 (balance adjustment 9 / SDD 16.7)
  - boss unit_cost 45-60, four strongest bosses = 60
  - recruit_price = cost x20 (weak/lesser) / x25 (strong) / x30 (boss)
  - small slime HP60 / atk6 / cost1 (individual weakening ruling)
  - knight speed one tier down x120/140, dodge kept: heavy_knight
    140->120, dark_star_knight 147->126, nightmare_knight 175->150,
    void_walker 136->117 (dragon_knight already 120)
"""
import json
import os
import re
import sys

DOCS = os.path.expanduser("~/workspace/your_files/monster-arena")
HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.dirname(HERE)

# name -> (id, family, element, skill name, shape, cd, status)
NEW = {
    # undead (earth) - rebirth
    "幽靈": ("ghost", "undead", "earth", "幽魂尖嘯", "single", 9, "slow"),
    "骷髏弓手": ("skeleton_archer", "undead", "earth", "骨箭", "single", 7, "none"),
    "殭屍": ("zombie", "undead", "earth", "屍毒爪", "single", 8, "slow"),
    "食屍鬼": ("ghoul", "undead", "earth", "撲咬", "line", 10, "none"),
    "骷髏劍士": ("skeleton_swordsman", "undead", "earth", "骨刃連斬", "single", 9, "none"),
    "亡靈法師": ("necromancer", "undead", "earth", "亡者新星", "circle_medium", 13, "none"),
    "亡靈騎士": ("undead_knight", "undead", "earth", "死亡衝鋒", "line", 12, "none"),
    "怨靈": ("wraith", "undead", "earth", "怨念詛咒", "single", 10, "slow"),
    "骸骨巨像": ("bone_colossus", "undead", "earth", "骸骨重擊", "fan", 14, "none"),
    "死亡騎士": ("death_knight", "undead", "earth", "死亡一擊", "single", 13, "none"),
    "巫妖": ("lich", "undead", "earth", "賦予重生", "ally_rebirth", 30, "none"),
    # vampire (earth) - lifesteal
    "血僕": ("blood_servant", "vampire", "earth", "血爪", "single", 8, "none"),
    "蝙蝠眷屬": ("vampire_bat", "vampire", "earth", "超音波", "single", 8, "slow"),
    "新生吸血鬼": ("newborn_vampire", "vampire", "earth", "血彈", "single", 7, "none"),
    "血蛭魔": ("blood_leech", "vampire", "earth", "吸血觸手", "single", 8, "none"),
    "血騎士": ("blood_knight", "vampire", "earth", "血刃", "single", 9, "none"),
    "夜行獵手": ("night_hunter", "vampire", "earth", "夜襲", "single", 11, "none"),
    "血法師": ("blood_mage", "vampire", "earth", "血爆", "circle_medium", 13, "none"),
    "血之祭司": ("blood_priest", "vampire", "earth", "血之祝福", "single_ally", 10, "none"),
    "伯爵夫人": ("countess", "vampire", "earth", "猩紅鞭笞", "single", 12, "none"),
    "血獸": ("blood_beast", "vampire", "earth", "血獸撲咬", "single", 12, "none"),
    "吸血鬼君王": ("vampire_king", "vampire", "earth", "血之領域", "team_blood", 30, "none"),
    # demon (metal) - hellfire ground
    "小惡魔": ("imp", "demon", "metal", "魔爪", "single", 8, "none"),
    "惡魔弓手": ("demon_archer", "demon", "metal", "火矢", "single", 7, "none"),
    "地獄犬": ("hellhound", "demon", "metal", "地獄撲咬", "line", 10, "none"),
    "惡魔術士": ("demon_warlock", "demon", "metal", "暗影箭", "single", 9, "none"),
    "狙擊惡魔": ("demon_sniper", "demon", "metal", "狙擊", "single", 12, "none"),
    "惡魔祭司": ("demon_priest", "demon", "metal", "邪能治療", "single_ally", 10, "none"),
    "魅魔": ("succubus", "demon", "metal", "魅惑治療", "single_ally", 10, "none"),
    "惡魔炮手": ("demon_cannoneer", "demon", "metal", "魔能炮", "circle_small", 11, "none"),
    "重裝騎士": ("heavy_knight", "demon", "metal", "重裝衝鋒", "line", 13, "none"),
    "深淵魔將": ("abyss_general", "demon", "metal", "深淵重擊", "fan", 14, "none"),
    "惡魔君王": ("demon_king", "demon", "metal", "地獄烈焰", "circle_large", 18, "none"),
    # mech (metal) - overload
    "自爆滾輪": ("bomber_wheel", "mech", "metal", "自爆", "circle_small", 0, "none"),
    "巡邏機": ("patrol_bot", "mech", "metal", "電擊棍", "single", 9, "stun"),
    "電擊機": ("shocker_bot", "mech", "metal", "電弧", "single", 10, "stun"),
    "維修機": ("repair_bot", "mech", "metal", "修復", "single_ally", 10, "none"),
    "懸浮炮塔機": ("hover_turret", "mech", "metal", "連射炮", "single", 9, "none"),
    "磁力機": ("magnet_bot", "mech", "metal", "磁力脈衝", "circle_medium", 13, "slow"),
    "重錘機": ("hammer_bot", "mech", "metal", "重錘", "fan", 12, "none"),
    "導彈機": ("missile_bot", "mech", "metal", "導彈齊射", "circle_medium", 14, "none"),
    "泰坦機甲": ("titan_mech", "mech", "metal", "泰坦重擊", "fan", 15, "none"),
    "殲滅者": ("annihilator", "mech", "metal", "殲滅衝鋒", "line", 13, "none"),
    "鋼鐵巨像": ("mech_colossus", "mech", "metal", "毀滅炮擊", "circle_large", 18, "none"),
    # fallen elf (wood) - moon shield / thorn reflect
    "墮落斥候": ("elf_scout", "elf", "wood", "暗箭", "single", 7, "none"),
    "暗影刺客": ("shadow_assassin", "elf", "wood", "背刺", "single", 11, "none"),
    "毒藤妖": ("vine_demon", "elf", "wood", "毒藤纏繞", "single", 9, "slow"),
    "夜梟": ("night_owl", "elf", "wood", "夜梟撲擊", "single", 8, "none"),
    "墮落劍士": ("elf_swordsman", "elf", "wood", "暗月劍舞", "single", 9, "none"),
    "暗月祭司": ("moon_priest", "elf", "wood", "暗月治療", "single_ally", 10, "none"),
    "荊棘守衛": ("thorn_guard", "elf", "wood", "荊棘牆", "self", 16, "none"),
    "影舞者": ("shadow_dancer", "elf", "wood", "影舞連斬", "single", 11, "none"),
    "墮落遊俠": ("elf_ranger", "elf", "wood", "致命狙擊", "single", 14, "none"),
    "夢魘騎士": ("nightmare_knight", "elf", "wood", "夢魘衝鋒", "line", 13, "none"),
    "墮落精靈女王": ("elf_queen", "elf", "wood", "暗月隕落", "circle_large", 18, "none"),
    # lava (fire) - armor + aura
    "熔岩蟲": ("lava_worm", "lava", "fire", "自爆", "circle_small", 0, "none"),
    "火元素": ("fire_elemental", "lava", "fire", "火球", "single", 7, "none"),
    "灰燼小鬼": ("ash_imp", "lava", "fire", "灰燼爪", "single", 8, "none"),
    "熔岩蝙蝠": ("lava_bat", "lava", "fire", "熔岩俯衝", "line", 10, "none"),
    "熔岩衛士": ("lava_guardian", "lava", "fire", "熔岩壁壘", "self", 16, "none"),
    "火焰術士": ("pyromancer", "lava", "fire", "烈焰爆發", "circle_medium", 13, "none"),
    "熔火射手": ("lava_archer", "lava", "fire", "熔火狙擊", "single", 12, "none"),
    "黑曜騎士": ("obsidian_knight", "lava", "fire", "黑曜衝鋒", "line", 12, "none"),
    "熔岩巨人": ("lava_giant", "lava", "fire", "熔岩重擊", "fan", 15, "none"),
    "炎魔將軍": ("flame_general", "lava", "fire", "炎魔斬", "fan", 14, "none"),
    "熔岩魔神": ("lava_overlord", "lava", "fire", "熔岩爆發", "circle_large", 18, "none"),
    # void (water) - rift + star mark
    "虛空幼體": ("void_larva", "void", "water", "虛空啃咬", "single", 8, "none"),
    "眼魔": ("beholder", "void", "water", "眼魔射線", "single", 7, "none"),
    "影子蟲": ("shadow_bug", "void", "water", "影襲", "single", 11, "none"),
    "虛空水母": ("void_jellyfish", "void", "water", "虛空觸手", "single", 9, "slow"),
    "虛空行者": ("void_walker", "void", "water", "虛空背刺", "single", 11, "none"),
    "星界祭司": ("star_priest", "void", "water", "星光治療", "single_ally", 10, "none"),
    "虛空守衛": ("void_guardian", "void", "water", "虛空屏障", "self", 16, "none"),
    "裂隙射手": ("rift_archer", "void", "water", "裂隙狙擊", "single", 12, "none"),
    "虛空吞噬者": ("void_devourer", "void", "water", "虛空吞噬", "fan", 14, "none"),
    "暗星騎士": ("dark_star_knight", "void", "water", "暗星衝鋒", "line", 13, "none"),
    "虛空君王": ("void_sovereign", "void", "water", "虛空崩塌", "circle_large", 18, "slow"),
    # slime (neutral) - split + mucus slow; king summons (passive)
    "小史萊姆": ("small_slime", "slime", "neutral", "黏液噴吐", "single", 8, "slow"),
    "史萊姆王": ("slime_king", "slime", "neutral", "黏液重壓", "fan_large", 16, "slow"),
}

SPEED_DOWN = {"heavy_knight": 120, "dark_star_knight": 126,
              "nightmare_knight": 150, "void_walker": 117}
BOSS_COST_60 = {"ancient_dragon", "demon_king", "lava_overlord",
                "void_sovereign"}
RANGED_ROLES = {"ranged", "mage", "healer", "sniper", "turret"}
CHEST_RATE = {"weak": 0.2, "lesser": 0.35, "strong": 0.6, "boss": 0.9}
RECRUIT_MULT = {"weak": 20, "lesser": 20, "strong": 25, "boss": 30}


def parse_stats(path):
    """name -> dict from the 其餘八家族 stat tables."""
    out = {}
    for line in open(path, encoding="utf-8"):
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) != 12 or cells[0] in ("種類", "---") or \
                cells[0].startswith("-"):
            continue
        name = cells[0]
        out[name] = {
            "role": cells[1], "tier": cells[2],
            "hp": int(cells[3]), "atk": int(cells[4]),
            "def": int(cells[5]), "speed": int(cells[6]),
            "crit_rate_pct": int(cells[7].rstrip("%")),
            "hit_pct": int(cells[8].rstrip("%")),
            "dodge_pct": int(cells[9].rstrip("%")),
            "tenacity_pct": int(cells[10].rstrip("%")),
        }
    return out


def parse_costs(path):
    """name -> calibrated unit cost from the calibration report tables."""
    out = {}
    for line in open(path, encoding="utf-8"):
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        # | name | tier | effective | raw | calibrated | per-point | price |
        if len(cells) == 7 and cells[1] in ("弱小", "中等", "菁英", "Boss"):
            out[cells[0]] = float(cells[4])
    return out


def main():
    stats = parse_stats(os.path.join(DOCS, "怪物數值表-其餘八家族.md"))
    costs = parse_costs(os.path.join(DOCS, "怪物平衡校準報告.md"))
    assert set(stats) == set(NEW), set(stats) ^ set(NEW)
    assert set(NEW) <= set(costs), set(NEW) - set(costs)

    with open(os.path.join(PROJECT, "data", "monsters.json"),
              encoding="utf-8") as fh:
        existing = json.load(fh)["monsters"]
    existing = [m for m in existing
                if m["family"] in ("dragon", "deepsea", "goblin")]
    assert len(existing) == 33, len(existing)
    for m in existing:
        if m["id"] in BOSS_COST_60:
            m["unit_cost"] = 60
            m["recruit_price"] = 60 * RECRUIT_MULT[m["tier"]]

    monsters = list(existing)
    for name, (mid, family, element, skill, shape, cd, status) in \
            NEW.items():
        s = dict(stats[name])
        cost = costs[name]
        if s["tier"] == "lesser":
            cost = min(7.0, max(4.0, cost))
        if mid in BOSS_COST_60:
            cost = 60
        if mid == "small_slime":  # individual weakening ruling
            s["hp"], s["atk"], cost = 60, 6, 1
        if mid in SPEED_DOWN:
            s["speed"] = SPEED_DOWN[mid]
        monsters.append({
            "id": mid, "name": name, "family": family,
            "element": element, "role": s["role"], "tier": s["tier"],
            "hp": s["hp"], "atk": s["atk"], "def": s["def"],
            "speed": s["speed"],
            "crit_rate_pct": s["crit_rate_pct"],
            "crit_damage_pct": 150,
            "hit_pct": s["hit_pct"], "dodge_pct": s["dodge_pct"],
            "tenacity_pct": s["tenacity_pct"],
            "attack_range": 3.5 if s["role"] in RANGED_ROLES else 1.0,
            "attack_interval": 0.65,
            "chest_drop_rate": CHEST_RATE[s["tier"]],
            "unit_cost": cost,
            "recruit_price": cost * RECRUIT_MULT[s["tier"]],
            "skill": {"name": skill, "cd": cd, "shape": shape,
                      "status": status},
        })
    assert len(monsters) == 112, len(monsters)
    ids = [m["id"] for m in monsters]
    assert len(set(ids)) == 112
    data = {"version": 2,
            "source": "SDD 16.7: 11 families 112 species; Demo 33 + "
                      "其餘八家族數值表; calibrated costs (lesser 4-7, "
                      "boss 45-60)",
            "monsters": monsters}
    out_path = os.path.join(PROJECT, "data", "monsters.json")
    with open(out_path, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)
        fh.write("\n")
    from collections import Counter
    print("families:", dict(Counter(m["family"] for m in monsters)))
    print("total:", len(monsters), "->", out_path)


if __name__ == "__main__":
    main()
