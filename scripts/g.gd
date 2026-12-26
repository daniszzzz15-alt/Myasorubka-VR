extends Node
## Shared references and settings (autoload "G").

var main: Main
var world: World
var player: Player
var gore: Gore
var sfx: Sfx
var ui: GameUI
var brain: Brain

var npcs: Array = []
var weapons: Array = []
var kills := 0

var stick_strafe := false   # right stick left/right: false = snap turn, true = strafe
var grip_toggle := false
var gore_level := 2         # 0 мало, 1 средне, 2 МАКС
var peaceful := false
var enemy_count := 3        # enemies kept alive on the map


func amount(n: int) -> int:
	return int(ceil(n * [0.35, 0.7, 1.0][gore_level]))
