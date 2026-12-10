package ustx

import "base:runtime"
import "core:compress/deflate"
import "core:encoding/endian"
import "core:hash"
import "core:image"

PNG_PRIVATE_CHUNK_FOURCC :: "usTX"
PNG_MIN_CHUNK_SIZE :: 12 // 4 byte length, 4 byte fourcc, 4 byte hash
PNG_MAX_TILES_HORIZONTAL :: 5
PNG_MAX_TILES_VERTICAL :: 7
PNG_SIG := [8]byte{0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A}

Chunk_Index :: enum u8 {
	IHDR,
	USTX,
	PLTE,
	IDAT,
	IEND,
}

CHUNK_NAMES :: [Chunk_Index]string {
	.IHDR = "IHDR",
	.USTX = PNG_PRIVATE_CHUNK_FOURCC,
	.PLTE = "PLTE",
	.IDAT = "IDAT",
	.IEND = "IEND",
}

@(private)
mesh_image_dimensions :: proc(num_tiles: int) -> (c: int, r: int, w: int, h: int) {
	//
	// In practice we will (as of right now) always have one row of 5 in
	// the case where we only have one diffuse map, and then subsequent
	// rows will only contain additional diffuse maps.
	//
	c = min(num_tiles, PNG_MAX_TILES_HORIZONTAL)
	r = (num_tiles + c - 1) / c // round up

	w = c * UV_TILE_SIZE
	h = r * UV_TILE_SIZE

	return c, r, w, h
}

@(private)
mesh_to_ihdr_chunk :: proc(mesh: ^Mesh) -> [image.PNG_IHDR_SIZE]byte {
	_, _, w, h := mesh_image_dimensions(len(mesh.tiles))

	packed := image.PNG_IHDR {
		width      = u32be(w),
		height     = u32be(h),
		bit_depth  = COLORSPACE_BITS,
		color_type = {.Paletted, .Color},
	}

	return transmute([image.PNG_IHDR_SIZE]byte)packed
}

@(private)
mesh_to_plte_chunk :: proc(mesh: ^Mesh) -> [size_of(RGB)]byte {
	//
	// Make a copy of the engine palette and then overwrite the mesh tint
	// area of that array with the data from the mesh.
	//
	plte := engine_palette.rgb
	copy(plte[TINTS_FIRST:], mesh.tints[:])
	//
	// We'll return the plain bytes with transmute which is like a "cast"
	// that doesn't change any of the data.
	//
	return transmute([size_of(RGB)]byte)plte
}

@(private)
write_plte_chunk_to_mesh :: proc(mesh: ^Mesh, chunk: []byte) {
	plte := (^RGB)(raw_data(chunk))
	copy(mesh.tints[:], plte[TINTS_FIRST:][:TINTS])
}

@(private)
write_idat_chunk_to_mesh :: proc(mesh: ^Mesh, chunk: []byte) -> Error {
	//
	// Checkpoint for the temp allocator of this proc and everything below.
	// Anything allocated below is de-allocated when this scope exits.
	//
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

	c, _, w, h := mesh_image_dimensions(len(mesh.tiles))
	//
	// There is one separating filter indicator byte between rows. We don't
	// use filters so it will always be zero (no filter).
	//
	stride := 1 + w
	raw_size := stride * h
	//
	// Automatically de-allocate on exit of scope.
	//
	raw := make([dynamic]byte, context.temp_allocator)
	//
	// Inflate chunk to the expected image size inferred from the mesh
	// tiles allocated.
	//
	error_from_compress(deflate.inflate_zlib(&raw, chunk, expected_output_size = raw_size)) or_return

	if len(raw) != raw_size do return .Invalid_Chunk
	//
	// Check the filter type is 0 (no filters)
	//
	for image_y in 0 ..< h {
		if raw[image_y * stride] != 0 do return .Invalid_Chunk
	}
	//
	// Check that the separator byte is empty
	//
	for &tile, tile_idx in mesh.tiles {
		tile_x := (tile_idx % c) * UV_TILE_SIZE
		tile_y := (tile_idx / c) * UV_TILE_SIZE

		for &tile_row, row_idx in tile {
			start := (tile_y + row_idx) * stride + 1 + tile_x

			copy(tile_row[:], raw[start:][:UV_TILE_SIZE])
		}
	}

	return nil
}

@(private)
mesh_to_idat_chunk :: proc(
	mesh: ^Mesh,
	allocator := context.allocator,
) -> (
	compressed: []byte,
	err: Error, // a union which includes runtime.Allocator_Error
) {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD(ignore = allocator == context.temp_allocator)

	c, _, w, h := mesh_image_dimensions(len(mesh.tiles))

	stride := 1 + w
	raw := make([]byte, stride * h, context.temp_allocator) or_return

	for &tile, tile_idx in mesh.tiles {
		tile_idx_x := tile_idx % c
		tile_idx_y := tile_idx / c

		for tile_internal_px_idx_y in 0 ..< UV_TILE_SIZE {
			//
			// We will copy a full internal tile row at a time, so y is offset
			// with interal index, but x just needs the overall tile offset.
			//
			sequential_offset_y := ((tile_idx_y * UV_TILE_SIZE) + tile_internal_px_idx_y) * stride
			sequential_offset_x := 1 + (tile_idx_x * UV_TILE_SIZE)
			//
			// The destination buffer is basically pointing at a "portion" of
			// the overall px byte slice.
			//
			dst := raw[sequential_offset_y + sequential_offset_x:][:UV_TILE_SIZE]
			//
			// Copy the entire internal row of a particular UV_Tile into px
			// via the destination buffer.
			//
			copy(dst, tile[tile_internal_px_idx_y][:])
		}
	}

	buf: [dynamic]byte
	error_from_compress(deflate.deflate_zlib_to_dynamic(&buf, raw, allocator = allocator)) or_return

	compressed = buf[:]

	return compressed, nil
}

@(private)
append_u32be :: proc(out: ^[dynamic]byte, v: u32) {
	b := transmute([4]byte)u32be(v)
	append(out, ..b[:])
}

@(private)
append_chunk :: proc(out: ^[dynamic]byte, fourcc: string, data: []byte) {
	start := len(out^)

	append_u32be(out, u32(len(data)))
	append(out, fourcc)
	append(out, ..data)
	append_u32be(out, hash.crc32(out[start + 4:]))
}

@(private)
consume_chunk :: proc(rest: ^[]byte) -> (string, []byte, PNG_Error) {
	r := rest^
	rest_bytes := len(r) - PNG_MIN_CHUNK_SIZE

	if rest_bytes < 0 do return {}, {}, .Invalid_Chunk // IEND can be 0

	chunk_declared_size := int(endian.unchecked_get_u32be(r))

	if chunk_declared_size > rest_bytes do return {}, {}, .Invalid_Chunk

	//
	// Layout of chunk in rest
	// {size(4)} {fourcc(4)} {...data} {checksum(4)}
	//
	chunk_fourcc := string(r[4:8])
	chunk_data := r[8:][:chunk_declared_size]
	hash_expected := endian.unchecked_get_u32be(r[8 + chunk_declared_size:])
	hash_actual := hash.crc32(r[4:][:4 + chunk_declared_size])

	if hash_actual != hash_expected {
		return {}, {}, .Invalid_Chunk
	}

	rest^ = r[PNG_MIN_CHUNK_SIZE + chunk_declared_size:]

	return chunk_fourcc, chunk_data, nil
}

@(private)
validate_ihdr_chunk :: proc(bytes: []byte) -> (ihdr: image.PNG_IHDR, ok: bool) {
	ihdr = (^image.PNG_IHDR)(raw_data(bytes))^

	if ihdr.bit_depth != COLORSPACE_BITS do return {}, false
	if ihdr.color_type != {.Paletted, .Color} do return {}, false
	if ihdr.compression_method != 0 do return {}, false
	if ihdr.filter_method != 0 do return {}, false
	if ihdr.interlace_method != .None do return {}, false

	return ihdr, true
}
