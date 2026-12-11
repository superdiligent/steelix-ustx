package ustx

import "base:runtime"

Mesh_Error :: enum {
	None,
	Unsupported_Tile_Kind,
	Unsupported_Tile_Count,
	Unsupported_Skin_Count,
	Unsupported_Vert_Count,
	Unsupported_Face_Count,
	Invalid_Tile_Reference,
	Invalid_Face_Reference,
	Invalid_Face,
	Invalid_UV_Coordinate,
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
	verts: []Vertex,
	faces: []Triangle,
}


mesh_validate :: proc(mesh: ^Mesh) -> Mesh_Error {
	// dimension check?
	if len(mesh.kinds) != len(mesh.tiles) do return .Unsupported_Tile_Count
	if len(mesh.tiles) < MESH_MIN_UV_TILES do return .Unsupported_Tile_Count
	if len(mesh.tiles) > MESH_MAX_UV_TILES do return .Unsupported_Tile_Count
	if len(mesh.skins) < 1 do return .Unsupported_Skin_Count
	if len(mesh.skins) > 255 do return .Unsupported_Skin_Count
	if len(mesh.verts) > MESH_MAX_VERTICES do return .Unsupported_Vert_Count
	if len(mesh.verts) < 3 do return .Unsupported_Vert_Count
	if len(mesh.faces) > MESH_MAX_TRIANGLES do return .Unsupported_Face_Count
	if len(mesh.faces) < 1 do return .Unsupported_Face_Count

	for k in mesh.kinds {
		if int(k) >= MESH_NUM_UV_TILE_KINDS do return .Unsupported_Tile_Kind
	}

	for &skin in mesh.skins {
		for tile_idx, kind in skin.tiles {
			if int(tile_idx) >= len(mesh.tiles) do return .Invalid_Tile_Reference
			if mesh.kinds[tile_idx] != kind do return .Invalid_Tile_Reference
		}
	}

	for face in mesh.faces {
		for vert_idx, i in face.verts {
			if face.verts[i] == face.verts[(i + 1) % 3] do return .Invalid_Face
			if int(vert_idx) < 0 do return .Invalid_Face_Reference
			if int(vert_idx) >= len(mesh.verts) do return .Invalid_Face_Reference
		}
		for uv in face.uvs {
			if uv[0] > UV_TILE_SIZE do return .Invalid_UV_Coordinate
			if uv[1] > UV_TILE_SIZE do return .Invalid_UV_Coordinate
		}
	}

	return nil
}


mesh_allocate :: proc(
	tiles_count: u8,
	skins_count: u8,
	verts_count: u16le,
	faces_count: u16le,
	allocator := context.allocator,
) -> (
	mesh: Mesh,
	err: runtime.Allocator_Error,
) {
	defer if err != nil {
		mesh_destroy(&mesh, allocator)
		mesh = {}
	}

	//
	// We don't `make` inline because it would lead to mesh_destroy not
	// being able to delete the property which failed, since the first make
	// would have allocated memory but that memory would not have yet been
	// given the reference to memory until the second one "succeeds"
	// (and if it fails this memory is leaked).
	//
	mesh = Mesh{}
	mesh.tiles = make([]UV_Tile, tiles_count, allocator) or_return
	mesh.kinds = make([]UV_Tile_Kind, tiles_count, allocator) or_return
	mesh.skins = make([]Mesh_Skin_Index, skins_count, allocator) or_return
	mesh.verts = make([]Vertex, verts_count, allocator) or_return
	mesh.faces = make([]Triangle, faces_count, allocator) or_return

	return mesh, nil
}

mesh_destroy :: proc(mesh: ^Mesh, allocator := context.allocator) {
	delete(mesh.tiles, allocator)
	delete(mesh.kinds, allocator)
	delete(mesh.skins, allocator)
	delete(mesh.verts, allocator)
	delete(mesh.faces, allocator)
}

mesh_skin_uv_tile_of_kind :: proc(mesh: ^Mesh, skin_idx: int, kind: UV_Tile_Kind) -> ^UV_Tile {
	return &mesh.tiles[mesh.skins[skin_idx].tiles[kind]]
}
