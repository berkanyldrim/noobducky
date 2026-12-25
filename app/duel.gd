class_name Duel
## One round of "Yürü ya da Uç": matches against the bot are played on the phone,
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

## Where a chicken can go from each cell of a full board, as lists and as bit masks.
static var reach: Array[PackedInt32Array] = []
static var reach_mask := PackedInt64Array()

var blocked := 0 ## one bit per cell
var pos: Array[int] = [0, 0]
var turn := 0
var winner := -1
var reason := "" ## "", "hit" (landed on the rival), "stuck" (the rival has no move) or "boss" (the king jumped on the loser)
## The king makes a round harder for both: it shows where it will jump before
## both chickens move, and then jumps. 0, a corner, stands for no king and no target.
var king := 0
var target := 0
var king_wait := 0 ## chicken moves until it jumps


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


## The chickens face each other through the centre, out of each other's reach.
func _init(first := 0) -> void:
	turn = first
	for c in CORNERS:
		blocked |= 1 << c
	while true:
		var a := randi() % CELLS
		var b := CELLS - 1 - a
		if not is_blocked(a) and not reach[a].has(b):
			pos = [a, b]
			return


## A round as the server tells it.
static func from_server(gone: Array, at: Array[int], whose: int, boss := {}) -> Duel:
	var d := Duel.new(whose)
	d.blocked = 0
	for c in gone:
		d.blocked |= 1 << int(c)
	d.pos = at
	d.king = int(boss.get("at", 0))
	d.target = int(boss.get("target", 0))
	d.king_wait = int(boss.get("wait", 0))
	return d


## Puts the king on a tile that neither chicken can reach at once.
func crown() -> void:
	var free: Array[int] = []
	for c in CELLS:
		if not is_blocked(c) and not pos.has(c) and not reach[c].has(pos[0]) and not reach[c].has(pos[1]):
			free.append(c)
	if free:
		king = free.pick_random()
		aim()


## Gives a king without a target its next one: a tile with no chicken on it, and
## if it can one that a chicken could go to, so that it is in the way.
func aim() -> void:
	if not king or target or reason:
		return
	var free: Array[int] = []
	var wanted: Array[int] = []
	for c in reach[king]:
		if is_blocked(c) or pos.has(c):
			continue
		free.append(c)
		if reach[c].has(pos[0]) or reach[c].has(pos[1]):
			wanted.append(c)
	if free: # otherwise it stays where it is
		target = (wanted if wanted else free).pick_random()
		king_wait = 2


## Moves the king when it is time; the seat it lands on, or -1.
func _jump() -> int:
	if not target:
		return -1
	king_wait -= 1
	if king_wait > 0:
		return -1
	blocked |= 1 << king
	king = target
	target = 0
	return pos.find(king)


func is_blocked(cell: int) -> bool:
	return blocked >> cell & 1


static func is_fly(a: int, b: int) -> bool:
	return absi(a % SIZE - b % SIZE) == 3 or absi(a / SIZE - b / SIZE) == 3


func moves(seat: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for c in reach[pos[seat]]:
		if not is_blocked(c) and c != king:
			out.append(c)
	return out


## Moves the chicken whose turn it is; an egg blocks the tile it leaves. The king jumps
## after the second chicken, and aim gives it a new target. False if illegal.
func play(to: int) -> bool:
	if reason or not moves(turn).has(to):
		return false
	var rival := 1 - turn
	blocked |= 1 << pos[turn]
	pos[turn] = to
	if to == pos[rival]:
		winner = turn
		reason = "hit"
		return true
	var caught := _jump()
	if caught >= 0:
		winner = 1 - caught
		reason = "boss"
	elif moves(rival).is_empty():
		winner = turn
		reason = "stuck"
	else:
		turn = rival
	return true


## The bot's move for the chicken whose turn it is. The round must be on.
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
		var v := -_search(rival, to, blocked | 1 << me, BOTS[level].depth - 1, -FAR, FAR, king, target, king_wait - 1)
		if v > best:
			best = v
			pick.clear()
		if v == best:
			pick.append(to)
	return pick.pick_random()


## Alpha-beta; the score is for the chicken on `me`, whose turn it is. The rival has
## just moved: at `count` 0 the king jumps before anything else.
static func _search(me: int, rival: int, gone: int, depth: int, lo: int, hi: int, boss: int, goal: int, count: int) -> int:
	if goal and count == 0:
		gone |= 1 << boss
		boss = goal
		goal = 0
		if boss == me:
			return -1000 - depth
		if boss == rival:
			return 1000 + depth
	var shut := gone | 1 << boss # without a king that is a corner
	var free := reach_mask[me] & ~shut
	if free == 0:
		return -1000 - depth
	if free >> rival & 1:
		return 1000 + depth
	if depth == 0:
		var v := _count(free) - _count(reach_mask[rival] & ~shut)
		if goal and goal == rival: # it has moved already and waits for the king
			v += 500
		return v
	gone |= 1 << me
	for to in reach[me]:
		if free >> to & 1:
			lo = maxi(lo, -_search(rival, to, gone, depth - 1, -hi, -lo, boss, goal, count - 1))
			if lo >= hi:
				break
	return lo


static func _count(bits: int) -> int:
	var n := 0
	while bits:
		bits &= bits - 1
		n += 1
	return n
