extends RefCounted
## Seed RNG split into independent streams (SDD 0.3 / 2.3).
## Same master seed -> identical sequences per stream; consuming one
## stream never affects another.

const STREAM_NAMES: Array = [
	"team_gen", "battle", "chest_drop", "chest_content", "beggar", "weather",
]

var master_seed: int
var _streams: Dictionary = {}

func _init(p_master_seed: int) -> void:
	master_seed = p_master_seed
	for stream_name in STREAM_NAMES:
		var rng := RandomNumberGenerator.new()
		# Derive per-stream seed from master seed + stream name (deterministic).
		rng.seed = int(hash("%d:%s" % [p_master_seed, stream_name]))
		_streams[stream_name] = rng

func rng(stream_name: String) -> RandomNumberGenerator:
	return _streams[stream_name]

func randf(stream_name: String) -> float:
	return (_streams[stream_name] as RandomNumberGenerator).randf()

func randf_range(stream_name: String, from_v: float, to_v: float) -> float:
	return (_streams[stream_name] as RandomNumberGenerator).randf_range(from_v, to_v)

func randi_range(stream_name: String, from_v: int, to_v: int) -> int:
	return (_streams[stream_name] as RandomNumberGenerator).randi_range(from_v, to_v)
