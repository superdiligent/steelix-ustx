package ustx

import "base:runtime"

encode :: proc(mesh: Mesh, allocator := context.allocator) -> ([]byte, bool) {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD(ignore = allocator == context.temp_allocator)

	px, w, h := tiles_to_png_layout(mesh.tiles, context.temp_allocator)
	// TODO: serialize the private chunk usTX payload here! or_return
	//
	// TODO: call to some private internal writer function to output chunks
	//
	return {}, false
}

decode :: proc(data: []byte, allocator := context.allocator) -> (Mesh, bool) {
	return {}, false
}

PNG_MAX_TILES_HORIZONTAL :: 6
PNG_MAX_TILES_VERTICAL :: 8

@(private)
tiles_to_png_layout :: proc(
	tiles: []UV_Tile,
	allocator := context.allocator,
) -> (
	px: []byte,
	w: int,
	h: int,
) {
	// In practice we will (as of right now) always have one row of 6 in
	// the case where we only have one diffuse map, and then subsequent
	// rows will only contain additional diffuse maps.
	//
	cols := min(len(tiles), PNG_MAX_TILES_HORIZONTAL)
	rows := (len(tiles) + cols - 1) / cols // round up

	w = cols * UV_TILE_SZ
	h = rows * UV_TILE_SZ

	px = make([]byte, w * h, allocator)

	for &tile, tile_idx in tiles {
		tile_idx_x := tile_idx % cols
		tile_idx_y := tile_idx / cols

		for tile_internal_px_idx_y in 0 ..< UV_TILE_SZ {
			//
			// We will copy a full internal tile row at a time, so y is offset
			// with interal index, but x just needs the overall tile offset.
			//
			sequential_offset_y := (tile_idx_y * UV_TILE_SZ) + tile_internal_px_idx_y
			sequential_offset_x := (tile_idx_x * UV_TILE_SZ)

			// Equivalent to [start:start+width]
			dst := px[sequential_offset_y + sequential_offset_x:][:UV_TILE_SZ]
			//
			// Copy the entire internal row of a particular UV_Tile into the
			// destination buffer which points to a particular section of
			// memory within `px`.
			//
			copy(dst, tile[tile_internal_px_idx_y][:])
		}
	}

	return px, w, h
}
