class_name Duel
## One round of "Yürü ya da Uç": matches against the bot are played on the phone,
## online ones follow the server.
## Mirrors server/internal/duel: change the rules there first, then here.

const SIZE := 6
const CELLS := SIZE * SIZE
const NONE := -1 ## no cell
const CORNERS := 1 | 1 << SIZE - 1 | 1 << CELLS - SIZE | 1 << CELLS - 1
enum { HELD = 1, RAISED = 2 } ## what a shield does
const BOSSES: Array[String] = ["frog", "bull", "mole", "crow"]
const POWERS: Array[String] = ["wings", "shield", "corn"]
const ITEM_EVERY := 4 ## chicken moves between two items
const FAR := 1 << 30 ## beyond any score
const BOTS := {
	"easy": {"depth": 1, "slip": .3},
	"medium": {"depth": 2, "slip": 0.0},
	"hard": {"depth": 6, "slip": 0.0},
}

## Where a chicken can go from each cell of a full board, as lists and as bit masks.
static var reach: Array[PackedInt32Array] = []
static var reach_mask := PackedInt64Array()
static var wide: Array[PackedInt32Array] = [] ## the same with wings: up to three cells, in any direction
static var wide_mask := PackedInt64Array()

var blocked := 0 ## one bit per cell
var pos: Array[int] = [0, 0]
var turn := 0
var winner := -1
var reason := "" ## "", "hit" (landed on the rival), "stuck" (the rival has no move) or "boss" (the boss struck the loser)
## A boss makes a round harder for both: it shows the cells it will strike before
## both chickens move, and then strikes. The crow is not on the board.
var boss := "" ## one of BOSSES, or none
var boss_at := NONE
var goal := NONE ## where it will be after the strike
var danger := 0 ## the cells it strikes, one bit each; 0 while it has not aimed
var boss_wait := 0 ## chicken moves until it strikes
var broken := 0 ## the blocked cells without an egg: a boss broke them
var bales := 0 ## the blocked cells with a bale of straw
var boss_was := NONE ## where it stood before its last strike
var items := {} ## what lies on the board, by cell. A chicken that lands on one takes it:
## wings are one move of up to three cells in any direction, with corn it moves again,
## and a shield waits for the first danger (HELD), then nothing can harm the chicken
## until it moves again (RAISED), and it is used up.
var next_item := 0 ## chicken moves until another one appears
var shield: Array[int] = [0, 0] ## 0 without one
var wings: Array[bool] = [false, false] ## for one move
var saved: Array[int] = [] ## the seats whose shield took the boss's blow in the last move


static func _static_init() -> void:
	for a in CELLS:
		var near := PackedInt32Array()
		var far := PackedInt32Array()
		for b in CELLS:
			var x := absi(a % SIZE - b % SIZE)
			var y := absi(a / SIZE - b / SIZE)
			if a != b and (maxi(x, y) == 1 or x * y == 0 and x + y == 3):
				near.append(b)
			if a != b and maxi(x, y) <= 3 and (x * y == 0 or x == y):
				far.append(b)
		reach.append(near)
		reach_mask.append(_mask(near))
		wide.append(far)
		wide_mask.append(_mask(far))


static func _mask(list: PackedInt32Array) -> int:
	var mask := 0
	for c in list:
		mask |= 1 << c
	return mask


## Four bales of straw for a match: two anywhere, and two opposite them, so that both
## sides are alike. No tile gets closed in.
static func new_bales() -> int:
	while true:
		var a := randi() % CELLS
		var b := randi() % CELLS
		var there := 1 << a | 1 << b | 1 << CELLS - 1 - a | 1 << CELLS - 1 - b
		if _count(there) == 4 and range(CELLS).all(func(c: int) -> bool: return _count(reach_mask[c] & ~there) > 2):
			return there
	return 0


## The chickens face each other through the centre, out of each other's reach.
func _init(first := 0, straw := CORNERS) -> void:
	turn = first
	bales = straw
	blocked = straw
	while true:
		var a := randi() % CELLS
		var b := CELLS - 1 - a
		if not is_blocked(a) and not reach[a].has(b):
			pos = [a, b]
			return


## A round as the server tells it. `lying` are its items, `straw` its bales.
static func from_server(gone: Array, at: Array[int], whose: int, in_the_way := {}, lying := [], shields := [0, 0], winged := [false, false], straw := []) -> Duel:
	var d := Duel.new(whose, 0)
	for c in straw:
		d.bales |= 1 << int(c)
	for c in gone:
		d.blocked |= 1 << int(c)
	d.pos = at
	d.boss = in_the_way.get("kind", "")
	d.boss_at = int(in_the_way.get("at", NONE))
	d.goal = int(in_the_way.get("goal", NONE))
	d.boss_wait = int(in_the_way.get("wait", 0))
	for c in in_the_way.get("danger", []):
		d.danger |= 1 << int(c)
	for c in in_the_way.get("broken", []):
		d.broken |= 1 << int(c)
	for it in lying:
		d.items[int(it.at)] = it.kind
	d.shield.assign(shields)
	d.wings.assign(winged)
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
				if _stands(c):
					var mask := 1 << c
					if is_fly(boss_at, c): # the tiles it flies over
						var step := (c - boss_at) / 3
						for under: int in [boss_at + step, c - step]:
							if not is_blocked(under):
								mask |= 1 << under
					out.append([c, mask])
		"bull":
			for step: int in [1, -1, SIZE, -SIZE, SIZE + 1, SIZE - 1, 1 - SIZE, -SIZE - 1]:
				var end := NONE
				var mask := 0
				var c := boss_at + step
				# A step that wraps around the edge would cross more than one column.
				while c >= 0 and c < CELLS and absi(c % SIZE - (c - step) % SIZE) <= 1 and not bales >> c & 1:
					if not is_blocked(c):
						mask |= 1 << c
					if _stands(c): # it runs on to the last tile where it can stand
						end = c
					c += step
				if end != NONE:
					out.append([end, mask])
			# It does not run straight back while it can go elsewhere.
			var onward := out.filter(func(a: Array) -> bool: return a[0] != boss_was)
			if onward:
				out = onward
		"mole":
			for c in CELLS:
				if _stands(c):
					var mask := 1 << c
					for n in reach[c]:
						if absi(n % SIZE - c % SIZE) + absi(n / SIZE - c / SIZE) == 1 and not is_blocked(n) and n != boss_at:
							mask |= 1 << n
					out.append([c, mask])
		"crow":
			for c in CELLS:
				if _free(c):
					out.append([NONE, 1 << c])
	return out


## Whether a tile is there with nobody and nothing on it.
func _free(c: int) -> bool:
	return not is_blocked(c) and not pos.has(c) and c != boss_at


## Whether a boss can end a strike on c. With corn there, a chicken could land and
## leave an egg before the boss comes.
func _stands(c: int) -> bool:
	return _free(c) and not items.has(c)


## Puts a new item on the board when it is time for one, if it can out of both
## chickens' reach.
func drop() -> void:
	if next_item > 0 or reason:
		return
	next_item = ITEM_EVERY
	if items.size() == 2:
		return
	var free := range(CELLS).filter(func(c: int) -> bool: return _stands(c) and c != goal)
	var far := free.filter(func(c: int) -> bool: return not _near(c))
	if far:
		free = far
	if free:
		items[free.pick_random()] = POWERS.filter(func(k: String) -> bool: return not items.values().has(k)).pick_random()


## Whether a chicken could go to c on an empty board.
func _near(c: int) -> bool:
	return reach[c].has(pos[0]) or reach[c].has(pos[1])


## Lets the boss act when it is time; the seat it catches, or -1. When it catches
## both, whoever has just moved loses: it saw the most. A shield saves its
## holder, its tile stays whole, and a boss that would have landed there goes back.
func _strike() -> int:
	if not danger:
		return -1
	boss_wait -= 1
	if boss_wait > 0:
		return -1
	var caught := -1
	var end := goal
	var wreck := _wreck()
	for seat: int in [turn, 1 - turn]:
		var at := pos[seat]
		if not danger >> at & 1 or caught >= 0:
			continue
		if not shield[seat]:
			caught = seat
			continue
		shield[seat] = RAISED
		saved.append(seat)
		if at == goal:
			end = boss_at
			wreck = 0
		wreck &= ~(1 << at)
	broken |= wreck
	blocked |= wreck
	for c in cells(wreck):
		items.erase(c)
	boss_was = boss_at
	boss_at = end
	goal = NONE
	danger = 0
	return caught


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
	return absi(a % SIZE - b % SIZE) > 1 or absi(a / SIZE - b / SIZE) > 1


## The cells a seat's chicken could go to on an empty board.
func _ways(seat: int) -> PackedInt32Array:
	return (wide if wings[seat] else reach)[pos[seat]]


## Raises a shield when the chicken whose turn it is could land on its holder.
func _guard() -> void:
	if shield[1 - turn] == HELD and _ways(turn).has(pos[1 - turn]):
		shield[1 - turn] = RAISED


func moves(seat: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for c in _ways(seat):
		if not is_blocked(c) and c != boss_at and (not shield[1 - seat] or c != pos[1 - seat]):
			out.append(c)
	return out


## Moves the chicken whose turn it is; an egg blocks the tile it leaves. The boss
## strikes after the second chicken; aim gives it its next strike, and drop brings
## new items. With corn the turn stays, unless no move is left. False if illegal.
func play(to: int) -> bool:
	if reason or not moves(turn).has(to):
		return false
	var rival := 1 - turn
	saved.clear()
	blocked |= 1 << pos[turn]
	if not reach[pos[turn]].has(to):
		wings[turn] = false
	if shield[turn] == RAISED:
		shield[turn] = 0
	next_item = maxi(0, next_item - 1)
	pos[turn] = to
	if to == pos[rival]:
		winner = turn
		reason = "hit"
		return true
	var got: String = items.get(to, "")
	items.erase(to)
	if got == "wings":
		wings[turn] = true
	elif got == "shield":
		shield[turn] = HELD
	elif got == "corn" and moves(turn):
		_guard()
		return true # the boss does not count this move: the rival has yet to answer
	var caught := _strike()
	if caught >= 0:
		winner = 1 - caught
		reason = "boss"
	elif moves(rival).is_empty():
		winner = turn
		reason = "stuck"
	else:
		turn = rival
		_guard()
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
		var v := _try(to, me, rival, blocked | 1 << me, BOTS[level].depth, -FAR, FAR, boss_at, goal, danger, _wreck(), boss_wait, _gear(turn), _gear(1 - turn))
		if v > best:
			best = v
			pick.clear()
		if v == best:
			pick.append(to)
	return pick.pick_random()


## What a chicken holds, as one number: 1 for wings, plus 2 for a shield in
## hand and 4 for a raised one.
func _gear(seat: int) -> int:
	return int(wings[seat]) + 2 * shield[seat]


## The score of a move to `to` for the chicken that makes it. An item it takes needs
## no note: nobody comes back to a tile.
func _try(to: int, me: int, rival: int, gone: int, depth: int, lo: int, hi: int, at: int, end: int, hits: int, wreck: int, count: int, mine: int, theirs: int) -> int:
	if mine > 3: # its shield was up
		mine -= 4
	if mine & 1 and not reach_mask[me] >> to & 1:
		mine -= 1
	if items.has(to):
		match items[to]:
			"wings":
				mine |= 1
			"shield":
				mine = mine & 1 | 2
			"corn":
				if (wide_mask if mine & 1 else reach_mask)[to] & ~(gone | 1 << (at & 63) | (1 << rival if theirs > 1 else 0)):
					if theirs & 2 and (wide_mask if mine & 1 else reach_mask)[to] >> rival & 1:
						theirs += 2
					return _search(to, rival, gone, depth - 1, lo, hi, at, end, hits, wreck, count, mine, theirs)
	if mine & 2 and (wide_mask if theirs & 1 else reach_mask)[rival] >> to & 1:
		mine += 2
	return -_search(rival, to, gone, depth - 1, -hi, -lo, at, end, hits, wreck, count - 1, theirs, mine)


## Alpha-beta; the score is for the chicken on `me`, whose turn it is. At `count` 0
## the rival has just moved, and the boss strikes before anything else.
func _search(me: int, rival: int, gone: int, depth: int, lo: int, hi: int, at: int, end: int, hits: int, wreck: int, count: int, mine: int, theirs: int) -> int:
	if hits and count == 0:
		var home := at
		at = end
		if hits >> rival & 1:
			if theirs < 2:
				return 1000 + depth
			theirs = theirs & 1 | 4
			wreck &= ~(1 << rival)
			if rival == end:
				at = home
				wreck = 0
		if hits >> me & 1:
			if mine < 2:
				return -1000 - depth
			mine = mine & 1 | 4
			wreck &= ~(1 << me)
			if me == end:
				at = home
				wreck = 0
		gone |= wreck
		hits = 0
	var shut := gone | 1 << (at & 63) # not on the board: that is no cell
	if theirs > 1:
		shut |= 1 << rival
	var free := (wide_mask if mine & 1 else reach_mask)[me] & ~shut
	if free == 0:
		return -1000 - depth
	if free >> rival & 1:
		return 1000 + depth
	if depth == 0:
		var v := _count(free) - _count((wide_mask if theirs & 1 else reach_mask)[rival] & ~(gone | 1 << (at & 63)))
		v += 2 * ((mine & 1) + int(mine > 1) - (theirs & 1) - int(theirs > 1))
		if count == 1 and hits >> rival & 1 and theirs < 2: # it has moved already and will be struck
			v += 500
		return v
	gone |= 1 << me
	for to in (wide if mine & 1 else reach)[me]:
		if free >> to & 1:
			lo = maxi(lo, _try(to, me, rival, gone, depth, lo, hi, at, end, hits, wreck, count, mine, theirs))
			if lo >= hi:
				break
	return lo


static func _count(bits: int) -> int:
	var n := 0
	while bits:
		bits &= bits - 1
		n += 1
	return n
