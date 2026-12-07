package ustx

import "base:runtime"

Mesh_Metadata_Tile :: enum u8 {
	Normal,
	Occlusion,
	Emission,
	Reflection,
}

MESH_DIFFUSE_FIRST :: len(Mesh_Metadata_Tile)
Mesh :: struct {
	// We allocate a slice rather than a fixed size array or separate
	// tiles, because this allows the mesh to just hold a pointer, rather
	// than all the data embedded (and loaded onto the stack when working
	// with it, which could cause a stack overflow).
	//
	tiles:      []UV_Tile,
	//
	// Records the name of each tile per position.
	//
	tile_names: []UV_Tile_Name,
	//
	// Unlike the tiles, the default tints are only 48 bytes so we can
	// allocate this inline (stack).
	//
	tints:      [TINTS][3]u8,
}


mesh_allocate :: proc(
	diffuse_num: int,
	allocator := context.allocator,
) -> (
	mesh: Mesh,
	err: runtime.Allocator_Error,
) {
	mesh = Mesh {
		tiles      = make([]UV_Tile, MESH_DIFFUSE_FIRST + diffuse_num, allocator) or_return,
		tile_names = make([]UV_Tile_Name, MESH_DIFFUSE_FIRST + diffuse_num, allocator) or_return,
	}

	return mesh, nil
}

mesh_destroy :: proc(mesh: ^Mesh, allocator := context.allocator) {
	delete(mesh.tiles, allocator)
	delete(mesh.tile_names, allocator)
}

mesh_metadata_tile :: proc(mesh: ^Mesh, which: Mesh_Metadata_Tile) -> ^UV_Tile {
	return &mesh.tiles[which]
}

mesh_diffuse_tile :: proc(mesh: ^Mesh, diffuse_idx: int) -> ^UV_Tile {
	return &mesh.tiles[MESH_DIFFUSE_FIRST + diffuse_idx]
}
