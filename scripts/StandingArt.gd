class_name StandingArt
extends RefCounted
## Draws the trunks and boulders that stand on the battlefield (StandingBodies), each at the size a
## man has to walk round. Render only.

const TRUNK := Color(0.62, 0.47, 0.30)
const STONE := Color(0.50, 0.48, 0.45)


static func draw(on: CanvasItem, bodies: StandingBodies) -> void:
	for patch in bodies._patches:
		var col: Color = TRUNK if patch["trunks"] else STONE
		var r: float = patch["radius"]
		for spot in patch["spots"]:
			if spot != Vector2.INF:
				on.draw_circle(spot, r, col.darkened(0.6))
				on.draw_circle(spot - Vector2(r, r) * 0.15, r * 0.75, col)
