extends RefCounted

enum Item { EMPTY, C4, MINE, TRAP }

const SLOT_COUNT := 9
const STACK_LIMIT := 9
const FUSE := 30.0
const TRAP_PRESSES := 6
const TRAP_INTERVAL := 0.5
const ITEMS := {
	Item.C4: {"name": "C4", "icon": "C4", "price": 25, "description": "30 с до взрыва · 30 урона игрокам, домикам и башням в радиусе 3 м", "color": Color(1.0, 0.62, 0.33)},
	Item.MINE: {"name": "Мина", "icon": "МН", "price": 30, "description": "Срабатывает под другим игроком · 40 HP", "color": Color(1.0, 0.34, 0.47)},
	Item.TRAP: {"name": "Капкан", "icon": "КП", "price": 35, "description": "Удерживает цель · 10 HP каждые 0,5 с · 6 нажатий L для выхода", "color": Color(0.39, 0.83, 1.0)},
}
