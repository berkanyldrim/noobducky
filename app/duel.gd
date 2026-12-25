class_name Duel
## One round of "Yüz ya da Uç": matches against the bot are played on the phone,
## online ones follow the server.
## Mirrors server/internal/duel: change the rules there first, then here.

const SIZE := 6
const CELLS := SIZE * SIZE
const CORNERS: Array[int] = [0, SIZE - 1, CELLS - SIZE, CELLS - 1]
const FAR := 1 << 30 ## beyond any score
const BOTS := {
	"easy": {"depth": 1, "slip": .3},
	"medium": {"depth": 2, "slip": 0.0},
	"hard": {"depth": 6, "slip": 0.0},
}

## Where a duck can go from each cell of a full pond, as lists and as bit masks.
static var reach: Array[PackedInt32Array] = []
static var reach_mask := PackedInt64Array()

var sunk := 0 ## one bit per cell
var pos: Array[int] = [0, 0]
var turn := 0
var winner := -1
var reason := "" ## "", "cup" (landed on the rival) or "stuck" (the rival has no move)


static func _static_init() -> void:
	for a in CELLS:
		var list := PackedInt32Array()
		var mask := 0
		for b in CELLS:
			var x := absi(a % SIZE - b % SIZE)
			var y := absi(a / SIZE - b / SIZE)
			if a != b and (maxi(x, y) == 1 or x * y == 0 and x + y == 3):
				list.append(b)
				mask |= 1 << b
		reach.append(list)
		reach_mask.append(mask)


## The ducks face each other through the centre, out of each other's reach.
func _init(first := 0) -> void:
	turn = first
	for c in CORNERS:
		sunk |= 1 << c
	while true:
		var a := randi() % CELLS
		var b := CELLS - 1 - a
		if not is_sunk(a) and not reach[a].has(b):
			pos = [a, b]
			return


## A round as the server tells it.
static func from_server(gone: Array, at: Array[int], whose: int) -> Duel:
	var d := Duel.new(whose)
	d.sunk = 0
	for c in gone:
		d.sunk |= 1 << int(c)
	d.pos = at
	return d


func is_sunk(cell: int) -> bool:
	return sunk >> cell & 1


static func is_fly(a: int, b: int) -> bool:
	return absi(a % SIZE - b % SIZE) == 3 or absi(a / SIZE - b / SIZE) == 3


func moves(seat: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for c in reach[pos[seat]]:
		if not is_sunk(c):
			out.append(c)
	return out


## Moves the duck whose turn it is; the leaf it leaves sinks. False if illegal.
func play(to: int) -> bool:
	if reason or not moves(turn).has(to):
		return false
	var rival := 1 - turn
	sunk |= 1 << pos[turn]
	pos[turn] = to
	if to == pos[rival]:
		winner = turn
		reason = "cup"
	elif moves(rival).is_empty():
		winner = turn
		reason = "stuck"
	else:
		turn = rival
	return true


## The bot's move for the duck whose turn it is. The round must be on.
func choose(level: String) -> int:
	var list := moves(turn)
	var me := pos[turn]
	var rival := pos[1 - turn]
	if list.has(rival):
		return rival
	if randf() < BOTS[level].slip:
		return list[randi() % list.size()]
	var best := -FAR
	var pick: Array[int] = []
	for to in list:
		var v := -_search(rival, to, sunk | 1 << me, BOTS[level].depth - 1, -FAR, FAR)
		if v > best:
			best = v
			pick.clear()
		if v == best:
			pick.append(to)
	return pick.pick_random()


## Alpha-beta; the score is for the duck on `me`, whose turn it is.
static func _search(me: int, rival: int, gone: int, depth: int, lo: int, hi: int) -> int:
	var free := reach_mask[me] & ~gone
	if free == 0:
		return -1000 - depth
	if free >> rival & 1:
		return 1000 + depth
	if depth == 0:
		return _count(free) - _count(reach_mask[rival] & ~gone)
	gone |= 1 << me
	for to in reach[me]:
		if free >> to & 1:
			lo = maxi(lo, -_search(rival, to, gone, depth - 1, -hi, -lo))
			if lo >= hi:
				break
	return lo


static func _count(bits: int) -> int:
	var n := 0
	while bits:
		bits &= bits - 1
		n += 1
	return n
