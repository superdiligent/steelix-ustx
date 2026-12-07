package ustx

import "base:runtime"
import "core:compress"
import "core:compress/deflate"
import "core:hash"
import "core:image"
import "core:slice"

PNG_PRIVATE_CHUNK_FOURCC :: "usTX"
PNG_MIN_BYTES :: 8
PNG_MIN_CHUNK_SIZE :: 12 // 4 byte length, 4 byte fourcc, 4 byte hash
PNG_MAX_TILES_HORIZONTAL :: 5
PNG_MAX_TILES_VERTICAL :: 5
PNG_SIG := [8]byte{0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A}

Chunk_Index :: enum u8 {
	IHDR,
	PLTE,
	USTX,
	IDAT,
	IEND,
}

Chunk :: struct {
	fourcc: string,
	bytes:  []byte,
}

USTX_VERSION :: 1
USTX_SECTION_HEADER_SIZE :: 8 // tag + u32le length
USTX_Header :: struct #packed {
	version:   u16le,
	tile_size: u16le,
}

encode :: proc(mesh: ^Mesh, allocator := context.allocator) -> (png: []byte, err: compress.Error) {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD(ignore = allocator == context.temp_allocator)

	ihdr := mesh_to_ihdr_chunk(mesh) // we need to transmute
	plte := mesh_to_plte_chunk(mesh) // we need to transmute
	ustx := mesh_to_ustx_chunk(mesh, context.temp_allocator) or_return
	idat := mesh_to_idat_chunk(mesh, context.temp_allocator) or_return


	size :=
		len(PNG_SIG) +
		len(Chunk_Index) * PNG_MIN_CHUNK_SIZE +
		len(ihdr) +
		len(plte) +
		len(ustx) +
		len(idat)

	out := make([dynamic]byte, 0, size, allocator) or_return

	append(&out, ..PNG_SIG[:])
	append_chunk(&out, "IHDR", ihdr[:])
	append_chunk(&out, "PLTE", plte[:])
	append_chunk(&out, PNG_PRIVATE_CHUNK_FOURCC, ustx)
	append_chunk(&out, "IDAT", idat)
	append_chunk(&out, "IEND", nil)

	return out[:], nil
}

decode :: proc(data: []byte, allocator := context.allocator) -> (Mesh, bool) {
	return {}, false
}

@(private)
mesh_image_dimensions :: proc(tiles: []UV_Tile) -> (c: int, r: int, w: int, h: int) {
	//
	// In practice we will (as of right now) always have one row of 5 in
	// the case where we only have one diffuse map, and then subsequent
	// rows will only contain additional diffuse maps.
	//
	c = min(len(tiles), PNG_MAX_TILES_HORIZONTAL)
	r = (len(tiles) + c - 1) / c // round up

	w = c * UV_TILE_SIZE
	h = r * UV_TILE_SIZE

	return c, r, w, h
}

@(private)
mesh_to_ihdr_chunk :: proc(mesh: ^Mesh) -> [image.PNG_IHDR_SIZE]byte {
	_, _, w, h := mesh_image_dimensions(mesh.tiles)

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
mesh_to_idat_chunk :: proc(
	mesh: ^Mesh,
	allocator := context.allocator,
) -> (
	compressed: []byte,
	err: compress.Error, // a union which includes runtime.Allocator_Error
) {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD(ignore = allocator == context.temp_allocator)
	//
	// In practice we will (as of right now) always have one row of 6 in
	// the case where we only have one diffuse map, and then subsequent
	// rows will only contain additional diffuse maps.
	//
	c, _, w, h := mesh_image_dimensions(mesh.tiles)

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
	deflate.deflate_zlib_to_dynamic(&buf, raw, allocator = allocator) or_return

	compressed = buf[:]

	return compressed, nil
}

@(private)
mesh_to_ustx_chunk :: proc(
	mesh: ^Mesh,
	allocator := context.allocator,
) -> (
	ustx: []byte,
	err: runtime.Allocator_Error,
) {
	tile_names := slice.to_bytes(mesh.tile_names)
	size := size_of(USTX_Header) + USTX_SECTION_HEADER_SIZE + 1 + len(tile_names)

	out := make([dynamic]byte, 0, size, allocator) or_return

	header := transmute([size_of(USTX_Header)]byte)USTX_Header {
		version = USTX_VERSION,
		tile_size = UV_TILE_SIZE,
	}

	append(&out, ..header[:])

	// Each section type receives a new scope so that we can use the same variable names multiple times.

	{
		section := begin_ustx_section(&out, "TILE")
		defer end_ustx_section(&out, section)

		append(&out, u8(len(mesh.tile_names)))
		append(&out, ..tile_names)
	}

	return out[:], nil
}

@(private)
begin_ustx_section :: proc(out: ^[dynamic]byte, tag: string) -> (start_of_section: int) {
	start_of_section = len(out^)
	//
	// Write the section tag and leave some space (empty bytes) for where
	// the section length will be written by end_ustx_section.
	//
	append(out, tag)
	append(out, ..[]byte{0, 0, 0, 0})

	return start_of_section
}

@(private)
end_ustx_section :: proc(out: ^[dynamic]byte, start: int) {
	length := transmute([4]byte)u32le(len(out^) - start - USTX_SECTION_HEADER_SIZE)

	copy(out[start + 4:], length[:])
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
