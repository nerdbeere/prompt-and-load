class_name SplatOverlay
extends Control
## Food on the visor. Every hit leaves blobs that slide down and fade.

const LIFETIME: float = 2.4
const MAX_SPLATS: int = 3
const BLOBS: int = 9


class Splat:
	var color: Color
	var age: float = 0.0
	## Position and radius of each blob, relative to the height of the screen.
	var blobs: Array[Vector3] = []


var _splats: Array[Splat] = []


func add_splat(color: Color) -> void:
	var splat: Splat = Splat.new()
	splat.color = color
	var center: Vector2 = Vector2(randf_range(0.3, 1.45), randf_range(0.18, 0.75))
	splat.blobs.append(Vector3(center.x, center.y, randf_range(0.09, 0.13)))
	for index: int in BLOBS:
		var offset: Vector2 = Vector2.from_angle(randf() * TAU) * randf_range(0.08, 0.2)
		splat.blobs.append(Vector3(center.x + offset.x, center.y + offset.y, randf_range(0.015, 0.055)))
	_splats.append(splat)
	if _splats.size() > MAX_SPLATS:
		_splats.pop_front()


func clear() -> void:
	_splats.clear()
	queue_redraw()


func _process(delta: float) -> void:
	if _splats.is_empty():
		return
	for index: int in range(_splats.size() - 1, -1, -1):
		_splats[index].age += delta
		if _splats[index].age > LIFETIME:
			_splats.remove_at(index)
	queue_redraw()


func _draw() -> void:
	for splat: Splat in _splats:
		var progress: float = splat.age / LIFETIME
		var color: Color = Color(splat.color, 0.88 * minf((1.0 - progress) * 1.8, 1.0))
		for blob: Vector3 in splat.blobs:
			var slide: float = progress * progress * blob.z * 2.5
			var place: Vector2 = Vector2(blob.x, blob.y + slide) * size.y
			draw_circle(place, blob.z * size.y, color, true, -1.0, true)
