class_name CharacterCatalog
extends RefCounted
## The characters a player can be. The index is what crosses the network, so all peers share it.

const FOLDER: String = "res://assets/models/characters/"
## File name -> name on screen.
const CHARACTERS: Dictionary[String, String] = {
	"hoodie.gltf": "Horse Head", "suit.gltf": "The Boss", "farmer.gltf": "Farmer", "swat.gltf": "Riot Cop",
	"adventurer.gltf": "Backpacker", "spacesuit.gltf": "Astronaut", "casual.gltf": "Regular Guy", "king.gltf": "The King",
	"worker.gltf": "Foreman", "punk.gltf": "Mohawk", "beach.gltf": "Lifeguard",
	"astronaut_woman.glb": "Space Captain", "witch.glb": "Witch", "worker_woman.glb": "Builder", "suit_woman.glb": "The Lawyer",
	"soldier_woman.glb": "Commando", "formal.glb": "Party Crasher", "punk_woman.glb": "Punk Rocker",
	"adventurer_woman.glb": "Explorer", "knight.glb": "Knight", "casual_woman.glb": "Regular Gal",
}


static func get_count() -> int:
	return CHARACTERS.size()


static func get_display_name(index: int) -> String:
	return CHARACTERS.values()[index]


static func load_scene(index: int) -> PackedScene:
	return load(FOLDER + CHARACTERS.keys()[index])
