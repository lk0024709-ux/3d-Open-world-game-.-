extends Node

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next_idx: int = 0

const SFX_FILES := {
	"pistol": "res://assets/audio/pistol_shot.wav",
	"revolver": "res://assets/audio/revolver_shot.wav",
	"rifle": "res://assets/audio/rifle_shot.wav",
	"smg": "res://assets/audio/smg_shot.wav",
	"shotgun": "res://assets/audio/shotgun_shot.wav",
	"sniper": "res://assets/audio/sniper_shot.wav",
	"reload": "res://assets/audio/reload.wav",
	"empty": "res://assets/audio/empty_click.wav",
	"hitmarker": "res://assets/audio/hitmarker.wav",
	"kill": "res://assets/audio/kill.wav",
	"pickup": "res://assets/audio/pickup.wav",
	"player_hurt": "res://assets/audio/player_hurt.wav",
	"footstep": "res://assets/audio/footstep.wav",
	"quest_complete": "res://assets/audio/quest_complete.wav",
}

func _ready() -> void:
	for k in SFX_FILES.keys():
		var path: String = SFX_FILES[k]
		if ResourceLoader.exists(path):
			_streams[k] = load(path)
	for i in range(12):
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)

func play_sfx(key: String, volume_db: float = -6.0, pitch_jitter: float = 0.06) -> void:
	if not _streams.has(key):
		return
	var p := _players[_next_idx]
	_next_idx = (_next_idx + 1) % _players.size()
	p.stream = _streams[key]
	p.volume_db = volume_db
	p.pitch_scale = randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter)
	p.play()
