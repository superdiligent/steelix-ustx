package ustx

import "core:strings"

//
// Do not change UV_TILE_SIZE to a value above 255, or it can't be
// represented in a u8 which is assumed in other parts of the code
// already.
//
// Feasible values: 128, 160, 192, 224.
//
// We cannot represent 256 despite the range of u8 because of how UV
// coordinates work (they are edges between the pixels, hence +1 in
// range).
//
UV_TILE_SIZE :: 192
UV_Tile :: [UV_TILE_SIZE][UV_TILE_SIZE]u8

UV_Tile_Kind :: enum u8 {
	Diffuse,
	Normal,
	Occlusion,
	Reflection,
	Emission,
}

MESH_SKIN_TITLE_LENGTH :: 24
Mesh_Skin_Title :: [MESH_SKIN_TITLE_LENGTH]u8
Mesh_Skin_Index :: struct {
	title: Mesh_Skin_Title,
	tiles: [UV_Tile_Kind]u8, // each skin maps to one tile of each kind
}

MESH_NUM_UV_TILE_KINDS :: len(UV_Tile_Kind)
MESH_MIN_UV_TILES :: len(UV_Tile_Kind)
MESH_MAX_UV_TILES :: PNG_MAX_TILES_HORIZONTAL * PNG_MAX_TILES_VERTICAL

mesh_skin_title_from_string :: proc(str: string) -> (title: Mesh_Skin_Title, ok: bool) {
	if len(str) == 0 || len(str) > MESH_SKIN_TITLE_LENGTH {
		return {}, false
	}

	for r in str {
		if !mesh_skin_title_character_is_valid(r) {
			return {}, false
		}
	}

	copy(title[:], str)

	return title, true
}

mesh_skin_title_to_string :: proc(title: ^Mesh_Skin_Title) -> string {
	return strings.truncate_to_byte(string(title[:]), 0)
}

@(private)
mesh_skin_title_character_is_valid :: proc(r: rune) -> bool {
	switch r {
	case 'A' ..= 'Z':
		return true
	case '0' ..= '9':
		return true
	case '_':
		return true
	case:
		return false
	}
}
