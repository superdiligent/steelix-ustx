package ustx

import "core:strings"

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

Mesh :: struct {
	//
	// By using a slice we avoid putting image data on the stack when
	// creating a mesh
	//
	tiles: []UV_Tile,
	kinds: []UV_Tile_Kind,
	skins: []Mesh_Skin_Index,
	tints: [TINTS][3]u8,
}

MESH_NUM_UV_TILE_KINDS :: len(UV_Tile_Kind)
MESH_MIN_UV_TILES :: len(UV_Tile_Kind)
MESH_MAX_UV_TILES :: PNG_MAX_TILES_HORIZONTAL * PNG_MAX_TILES_VERTICAL

// Mesh :: struct {
// 	// We allocate a slice rather than a fixed size array or separate
// 	// tiles, because this allows the mesh to just hold a pointer, rather
// 	// than all the data embedded (and loaded onto the stack when working
// 	// with it, which could cause a stack overflow).
// 	//
// 	tiles:      []UV_Tile,
// 	//
// 	// Records the name of each tile per position.
// 	//
// 	tile_names: []UV_Tile_Name,
// 	//
// 	// Unlike the tiles, the default tints are only 48 bytes so we can
// 	// allocate this inline (stack).
// 	//
// 	tints:      [TINTS][3]u8,
// }


mesh_validate :: proc(mesh: ^Mesh) -> USTX_Error {
	// dimension check?
	if len(mesh.tiles) < MESH_MIN_UV_TILES do return .Unsupported_Tile_Count
	if len(mesh.tiles) > MESH_MAX_UV_TILES do return .Unsupported_Tile_Count
	if len(mesh.skins) < 1 do return .Unsupported_Skin_Count
	if len(mesh.skins) > 255 do return .Unsupported_Skin_Count

	for k in mesh.kinds {
		if int(k) >= MESH_NUM_UV_TILE_KINDS do return .Unsupported_Tile_Kind
	}

	for &skin in mesh.skins {
		for tile_idx, kind in skin.tiles {
			if int(tile_idx) >= len(mesh.tiles) do return .Invalid_Tile_Reference
			if mesh.kinds[tile_idx] != kind do return .Invalid_Tile_Reference
		}
	}

	return nil
}


mesh_allocate :: proc(
	tile_count: u8,
	skin_count: u8,
	allocator := context.allocator,
) -> (
	mesh: Mesh,
	err: Decode_Error,
) {
	defer if err != nil {
		mesh_destroy(&mesh, allocator)
		mesh = {}
	}

	if tile_count < MESH_MIN_UV_TILES {
		return {}, .Unsupported_Tile_Count
	}
	if tile_count > MESH_MAX_UV_TILES {
		return {}, .Unsupported_Tile_Count
	}
	//
	// We don't `make` inline because it would lead to mesh_destroy not
	// being able to delete the property which failed, since the first make
	// would have allocated memory but that memory would not have yet been
	// given the reference to memory until the second one "succeeds"
	// (and if it fails this memory is leaked).
	//
	mesh = Mesh{}
	mesh.tiles = make([]UV_Tile, tile_count, allocator) or_return
	mesh.kinds = make([]UV_Tile_Kind, tile_count, allocator) or_return
	mesh.skins = make([]Mesh_Skin_Index, skin_count, allocator) or_return

	return mesh, nil
}

mesh_destroy :: proc(mesh: ^Mesh, allocator := context.allocator) {
	delete(mesh.tiles, allocator)
	delete(mesh.kinds, allocator)
	delete(mesh.skins, allocator)
}

//
// Re-worked
//

mesh_skin_uv_tile_of_kind :: proc(mesh: ^Mesh, skin_idx: int, kind: UV_Tile_Kind) -> ^UV_Tile {
	return &mesh.tiles[mesh.skins[skin_idx].tiles[kind]]
}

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
