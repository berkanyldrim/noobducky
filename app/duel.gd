class_name Duel
## One round of "Yürü ya da Uç": matches against the bot are played on the phone,
## online ones follow the server.
## Mirrors server/internal/duel: change the rules there first, then here.

const SIZE := 6
const CELLS := SIZE * SIZE
const CORNERS: Array[int] = [0, SIZE - 1, CELLS - SIZE, CELLS - 1]
const BOSSES: Array[String] = ["frog", "bull", "mole", "crow"]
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
var reason := "" ## "", "hit" (landed on the rival), "stuck" (the rival has no move) or "boss" (the boss struck the loser)
## A boss makes a round harder for both: it shows the cells it will strike before
## both chickens move, and then strikes. Cell 0, a corner, stands for a boss that is
## not on the board.
var boss := "" ## one of BOSSES, or none
var boss_at := 0
var goal := 0 ## where it will be after the strike
var danger := 0 ## the cells it strikes, one bit each; 0 while it has not aimed
var boss_wait := 0 ## chicken moves until it strikes
var broken := 0 ## the blocked cells without an egg: a boss broke them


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
static func from_server(gone: Array, at: Array[int], whose: int, in_the_way := {}) -> Duel:
	var d := Duel.new(whose)
	d.blocked = 0
	for c in gone:
		d.blocked |= 1 << int(c)
	d.pos = at
	d.boss = in_the_way.get("kind", "")
	d.boss_at = int(in_the_way.get("at", 0))
	d.goal = int(in_the_way.get("goal", 0))
	d.boss_wait = int(in_the_way.get("wait", 0))
	for c in in_the_way.get("danger", []):
		d.danger |= 1 << int(c)
	for c in in_the_way.get("broken", []):
		d.broken |= 1 << int(c)
	return d


## Brings a boss into a new round, on a tile that neither chicken can reach at once.
func enter(kind: String) -> void:
	boss = kind
	if kind != "crow":
		var free: Array[int] = []
		for c in CELLS:
			if _free(c) and not _near(c):
				free.append(c)
		if not free:
			boss = ""
			return
		boss_at = free.pick_random()
	aim()


## Gives a boss that has struck its next strike, if it can one that is in a
## chicken's way. It does not end on a chicken's tile.
func aim() -> void:
	if not boss or danger or reason:
		return
	var all := _aims()
	var wanted := all.filter(func(a: Array) -> bool:
		return range(CELLS).any(func(c: int) -> bool: return a[1] >> c & 1 and _near(c)))
	if wanted:
		all = wanted
	if not all: # it stays where it is
		return
	all.shuffle()
	for a in all.slice(0, 2 if boss == "crow" else 1):
		goal = a[0]
		danger |= a[1]
	boss_wait = 2


## The strikes open to the boss as [where it ends, the cells it strikes]; for the
## crow they are single stones.
func _aims() -> Array:
	var out := []
	match boss:
		"frog":
			for c in reach[boss_at]:
				if _free(c):
					out.append([c, 1 << c])
		"bull":
			for step: int in [1, -1, SIZE, -SIZE]:
				var end := 0
				var lane := 0
				var mask := 0
				var c := boss_at + step
				while c >= 0 and c < CELLS and (absi(step) == SIZE or c / SIZE == boss_at / SIZE):
					if not is_blocked(c):
						mask |= 1 << c
					if _free(c): # it runs on to the last tile where it can stand
						end = c
						lane = mask
					c += step
				if end:
					out.append([end, lane])
		"mole":
			for c in CELLS:
				if _free(c):
					var mask := 1 << c
					for n in reach[c]:
						if absi(n % SIZE - c % SIZE) + absi(n / SIZE - c / SIZE) == 1 and not is_blocked(n) and n != boss_at:
							mask |= 1 << n
					out.append([c, mask])
		"crow":
			for c in CELLS:
				if _free(c):
					out.append([0, 1 << c])
	return out


## Whether a tile is there with nobody and nothing on it.
func _free(c: int) -> bool:
	return not is_blocked(c) and not pos.has(c) and c != boss_at


## Whether a chicken could go to c on an empty board.
func _near(c: int) -> bool:
	return reach[c].has(pos[0]) or reach[c].has(pos[1])


## Lets the boss act when it is time; the seat it catches, or -1. When it catches
## both, whoever has just moved loses: it saw the most.
func _strike() -> int:
	if not danger:
		return -1
	boss_wait -= 1
	if boss_wait > 0:
		return -1
	var hit := danger
	broken |= _wreck()
	blocked |= _wreck()
	boss_at = goal
	goal = 0
	danger = 0
	for seat: int in [turn, 1 - turn]:
		if hit >> pos[seat] & 1:
			return seat
	return -1


## The tiles that the strike breaks.
func _wreck() -> int:
	return danger if boss == "crow" else 0 if boss == "bull" else 1 << boss_at


## The cells of a mask.
static func cells(mask: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for c in CELLS:
		if mask >> c & 1:
			out.append(c)
	return out


func is_blocked(cell: int) -> bool:
	return blocked >> cell & 1


static func is_fly(a: int, b: int) -> bool:
	return absi(a % SIZE - b % SIZE) == 3 or absi(a / SIZE - b / SIZE) == 3


func moves(seat: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for c in reach[pos[seat]]:
		if not is_blocked(c) and (not boss_at or c != boss_at):
			out.append(c)
	return out


## Moves the chicken whose turn it is; an egg blocks the tile it leaves. The boss
## strikes after the second chicken, and aim gives it its next strike. False if illegal.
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
	var caught := _strike()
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
		var v := -_search(rival, to, blocked | 1 << me, BOTS[level].depth - 1, -FAR, FAR, boss_at, goal, danger, _wreck(), boss_wait - 1)
		if v > best:
			best = v
			pick.clear()
		if v == best:
			pick.append(to)
	return pick.pick_random()


## Alpha-beta; the score is for the chicken on `me`, whose turn it is. The rival has
## just moved: at `count` 0 the boss strikes before anything else.
static func _search(me: int, rival: int, gone: int, depth: int, lo: int, hi: int, at: int, end: int, hits: int, wreck: int, count: int) -> int:
	if hits and count == 0:
		if hits >> rival & 1:
			return 1000 + depth
		if hits >> me & 1:
			return -1000 - depth
		gone |= wreck
		at = end
		hits = 0
	var shut := gone | 1 << at # not on the board: that is a corner
	var free := reach_mask[me] & ~shut
	if free == 0:
		return -1000 - depth
	if free >> rival & 1:
		return 1000 + depth
	if depth == 0:
		var v := _count(free) - _count(reach_mask[rival] & ~shut)
		if count == 1 and hits >> rival & 1: # it has moved already and will be struck
			v += 500
		return v
	gone |= 1 << me
	for to in reach[me]:
		if free >> to & 1:
			lo = maxi(lo, -_search(rival, to, gone, depth - 1, -hi, -lo, at, end, hits, wreck, count - 1))
			if lo >= hi:
				break
	return lo


static func _count(bits: int) -> int:
	var n := 0
	while bits:
		bits &= bits - 1
		n += 1
	return n
