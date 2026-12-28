## H10 (a): the game's economy, moved out of main.gd without changing behaviour: the garage rows
## (buy a car, take an owned one, engine upgrades) and the repair price. Prices and levels stay in
## Progress (GARAGE_CARS, upgrade_cost, UPG_MAX); main.gd keeps thin wrappers with the old names.
class_name Economy
extends RefCounted

static func garage_rows() -> Array:
	var out := []
	for r in Progress.GARAGE_CARS:
		var m: String = r["model"]
		if Progress.owns(m):
			out.append([m, "%s: مال توست، تحویل بگیر" % r["fa"], true])
			# review stage 4: engine upgrade of an owned car
			var lv := Progress.upgrade_level(m)
			if lv >= Progress.UPG_MAX:
				out.append(["up:" + m, "موتور %s: کامل ارتقا یافته" % r["fa"], false])
			else:
				var uc := Progress.upgrade_cost(m)
				out.append(["up:" + m, "ارتقای موتور %s (سطح %s از %s): %s هزار تومان" % [r["fa"], Progress.fa_num(lv + 1), Progress.fa_num(Progress.UPG_MAX), Progress.fa_num(uc)], Progress.money >= uc])
		else:
			var ok: bool = Progress.money >= int(r["price"]) and Progress.rep >= int(r["rep"])
			out.append([m, "%s: %s هزار تومان، اعتبار %s+" % [r["fa"], Progress.fa_num(int(r["price"])), Progress.fa_num(int(r["rep"]))], ok])
	return out

## Phase 5: 15 thousand toman per damage stage (a motorbike or bicycle half of that).
## C1: plus money for the car's health: 3 thousand toman per 10% missing (a bike half of that), so a car
## that only lost health (no visible stage yet) is repaired too, and a worse car costs more.
static func repair_cost(c: Car) -> int:
	var per := 8 if c.is_bike else 15
	var by_health := ceili(maxf(100.0 - c.health, 0.0) * (0.15 if c.is_bike else 0.3))
	return per * maxi(c.damage_level, 1) + by_health
