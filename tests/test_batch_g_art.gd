extends RefCounted
## Batch G art: every facility background/icon/chest/card/broker asset
## exists, loads, and backgrounds are exactly 1280x720.

const BACKGROUNDS := ["bg_town", "bg_arena", "bg_farm", "bg_fishing",
	"bg_mine", "bg_shop", "bg_bank", "bg_temple", "bg_barracks",
	"bg_recruit", "bg_banker"]
const ICONS := ["icon_arena", "icon_banker", "icon_bank", "icon_temple",
	"icon_shop", "icon_barracks", "icon_farm", "icon_fishing",
	"icon_mine", "icon_recruit", "icon_zone_gamble", "icon_zone_life",
	"icon_zone_work", "chest_small", "chest_mid", "chest_high",
	"chest_special", "card_attack", "card_crit_rate", "card_crit_damage",
	"card_move_speed", "card_accuracy", "card_defense", "card_tenacity",
	"card_special_heal", "card_special_cd", "card_special_delay",
	"card_special_chests", "card_special_weather", "card_special_reset",
	"card_dice", "broker_old_chen", "broker_madam_lan", "broker_one_eye",
	"broker_twins_sister", "broker_skinny_monkey", "broker_gold_tooth"]

func run(h) -> void:
	for art_name in BACKGROUNDS:
		var tex: Texture2D = load("res://assets/art/" + art_name + ".png")
		h.check(tex != null, "background loads: " + art_name)
		if tex != null:
			h.check(tex.get_width() == 1280 and tex.get_height() == 720,
				"background 1280x720: " + art_name)
	for art_name in ICONS:
		var tex: Texture2D = load("res://assets/art/" + art_name + ".png")
		h.check(tex != null and tex.get_width() > 0,
			"icon/card/avatar loads: " + art_name)
