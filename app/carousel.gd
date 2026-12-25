extends HBoxContainer
## One way to play at a time; the ones next to it wait at both sides.

const MODES := [
	["ranked", "Dereceli", "Kazan, Elmas lige kadar tırman.", preload("res://icons/trophy.svg")],
	["online", "Online", "Hemen bir rakip bul.", preload("res://icons/globe.svg")],
	["friend", "Arkadaş", "Linkle davet et, birlikte oynayın.", preload("res://icons/friends.svg")],
	["bot", "Bot", "Rahatça çalış, internet gerekmez.", preload("res://icons/bot.svg")],
]

static var _at := 0 ## stays while the player looks around

var _from := 0.0 ## where the finger went down


func _ready() -> void:
	$Before.pressed.connect(turn.bind(-1))
	$After.pressed.connect(turn.bind(1))
	$Mode.gui_input.connect(_on_drag)
	turn(0)


func turn(by: int) -> void:
	_at = posmod(_at + by, MODES.size())
	var mode: Array = MODES[_at]
	$Mode/Row/Box/Name.text = mode[1]
	$Mode/Row/Box/Hint.text = mode[2]
	$Mode/Row/Play.set_meta("go", mode[0])
	$Mode/Row/Play.accessibility_name = mode[1] + " oyna"
	for side in [[$Before, -1], [$After, 1]]:
		var next: Array = MODES[posmod(_at + side[1], MODES.size())]
		side[0].icon = next[3]
		side[0].accessibility_name = next[1]


func _on_drag(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_from = event.position.x
		elif absf(event.position.x - _from) > 40:
			turn(-1 if event.position.x > _from else 1)
