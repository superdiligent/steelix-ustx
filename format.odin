package ustx

import "base:runtime"
import "core:bytes"
import "core:compress"
import "core:compress/deflate"
import "core:encoding/endian"
import "core:hash"
import "core:image"
import "core:slice"

PNG_PRIVATE_CHUNK_FOURCC :: "usTX"
PNG_MIN_BYTES :: 8
PNG_MIN_CHUNK_SIZE :: 12 // 4 byte length, 4 byte fourcc, 4 byte hash
PNG_MAX_TILES_HORIZONTAL :: 5
PNG_MAX_TILES_VERTICAL :: 7
PNG_SIG := [8]byte{0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A}
PNG_Error :: enum {
	None,
	Missing_Signature,
	Missing_Header,
	Invalid_Chunk,
	Invalid_Chunk_Order,
	Unexpected_Chunk,
}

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

Chunk :: struct {
	fourcc: string,
	bytes:  []byte,
}

USTX_VERSION :: 1
USTX_Header :: struct #packed {
	version:    u16le,
	tile_size:  u16le,
	tile_count: u8,
	skin_count: u8,
}
USTX_Section_Name :: [5]u8
USTX_Section_Header :: struct #packed {
	name: USTX_Section_Name,
	size: u32le,
}

Section_Index :: enum u8 {
	// TILES, // these are in the IDAT chunk
	KINDS,
	SKINS,
	// TINTS, // these are in the PLTE chunk
	// VERTS, // TBD
	// TRIES, // TBD
	// ANIMS, // TBD
}
@(rodata)
SECTION_NAMES := [Section_Index]USTX_Section_Name {
	// .TILES = "TILES", // these are in the IDAT chunk
	.KINDS = "KINDS",
	.SKINS = "SKINS",
	// .TINTS = "TINTS", // these are in the PLTE chunk
	// .VERTS = "VERTS", // TBD
	// .TRIES = "TRIES", // TBD
	// .ANIMS = "ANIMS", // TBD
}

USTX_Error :: enum {
	None,
	Unsupported_Version,
	Unsupported_Tile_Kind,
	Unsupported_Tile_Size,
	Unsupported_Tile_Count,
	Unsupported_Skin_Count,
	Invalid_Tile_Reference,
	Invalid_Section,
	Invalid_Section_Order,
}

Decode_Error :: union #shared_nil {
	PNG_Error,
	USTX_Error,
	compress.Error,
	runtime.Allocator_Error,
}

Encode_Error :: union #shared_nil {
	USTX_Error,
	compress.Error,
	runtime.Allocator_Error,
}

encode :: proc(mesh: ^Mesh, allocator := context.allocator) -> (png: []byte, err: Encode_Error) {
	mesh_validate(mesh) or_return

	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD(ignore = allocator == context.temp_allocator)

	ihdr := mesh_to_ihdr_chunk(mesh)
	ustx := mesh_to_ustx_chunk(mesh, context.temp_allocator) or_return
	plte := mesh_to_plte_chunk(mesh)
	idat := mesh_to_idat_chunk(mesh, context.temp_allocator) or_return


	size :=
		len(PNG_SIG) +
		len(Chunk_Index) * PNG_MIN_CHUNK_SIZE +
		len(ihdr) +
		len(ustx) +
		len(plte) +
		len(idat)

	out := make([dynamic]byte, 0, size, allocator) or_return

	append(&out, ..PNG_SIG[:])
	append_chunk(&out, "IHDR", ihdr[:])
	append_chunk(&out, PNG_PRIVATE_CHUNK_FOURCC, ustx)
	append_chunk(&out, "PLTE", plte[:])
	append_chunk(&out, "IDAT", idat)
	append_chunk(&out, "IEND", nil)

	return out[:], nil
}

// a variant can be any combination, it could be everything the same but change the emission map for example

decode :: proc(data: []byte, allocator := context.allocator) -> (mesh: Mesh, err: Decode_Error) {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD(ignore = allocator == context.temp_allocator)
	//
	// If we end up returning an error we need to make sure we call mesh_destroy
	//
	defer if err != nil {
		mesh_destroy(&mesh, allocator)
		mesh = {}
	}

	if !bytes.has_prefix(data, PNG_SIG[:]) {
		return {}, .Missing_Signature
	}

	rest := data[len(PNG_SIG):]
	ihdr: image.PNG_IHDR

	for fourcc_expected, chunk_idx in CHUNK_NAMES {
		//
		// Note that within the failure cases of this loop we still return
		// mesh, err rather than {}, err because we want our defer to receive
		// the allocated mesh data (if any), not some empty husk of a mesh.
		//
		fourcc_actual, chunk_data := consume_chunk(&rest) or_return

		if fourcc_actual != fourcc_expected {
			return mesh, .Invalid_Chunk_Order
		}

		switch chunk_idx {
		case .IHDR:
			if len(chunk_data) != image.PNG_IHDR_SIZE {
				return mesh, .Invalid_Chunk
			}

			ok: bool


			if ihdr, ok = validate_ihdr_chunk(chunk_data); !ok {
				return mesh, .Invalid_Chunk
			}
		case .USTX:
			if len(chunk_data) == 0 {
				return mesh, .Invalid_Chunk
			}

			mesh = ustx_chunk_to_mesh(chunk_data, allocator) or_return
			_, _, w, h := mesh_image_dimensions(len(mesh.tiles))

			if int(ihdr.width) != w || int(ihdr.height) != h {
				return mesh, .Invalid_Chunk
			}
		case .PLTE:
			if len(chunk_data) != size_of(RGB) {
				return mesh, .Invalid_Chunk
			}

			write_plte_chunk_to_mesh(&mesh, chunk_data)
		case .IDAT:
			if len(chunk_data) == 0 {
				return mesh, .Invalid_Chunk
			}

			write_idat_chunk_to_mesh(&mesh, chunk_data) or_return
		case .IEND:
			if len(chunk_data) != 0 {
				return mesh, .Invalid_Chunk
			}
		}
	}


	mesh_validate(&mesh) or_return

	return mesh, nil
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

ihdr_chunk_to_data :: proc() {}
ustx_chunk_to_mesh :: proc(
	chunk: []byte,
	allocator := context.allocator,
) -> (
	mesh: Mesh,
	err: Decode_Error,
) {
	defer if err != nil {
		mesh_destroy(&mesh, allocator)
		mesh = {}
	}

	if len(chunk) < size_of(USTX_Header) do return {}, .Invalid_Chunk

	header := (^USTX_Header)(raw_data(chunk))^
	//
	// USTX_Error.Unsupported_Version clashes with LZ4_Error inside
	// compress.Error so let's just use the explicit reference across the
	// board here.
	//
	if header.version != USTX_VERSION do return {}, USTX_Error.Unsupported_Version
	if header.tile_size != UV_TILE_SIZE do return {}, USTX_Error.Unsupported_Tile_Size
	if header.tile_count > MESH_MAX_UV_TILES do return {}, USTX_Error.Unsupported_Tile_Count
	if header.tile_count < MESH_MIN_UV_TILES do return {}, USTX_Error.Unsupported_Tile_Count

	mesh = mesh_allocate(header.tile_count, header.skin_count, allocator) or_return
	rest := chunk[size_of(USTX_Header):]

	for name_expected, section_idx in SECTION_NAMES {
		//
		// Note that within the failure cases of this loop we still return
		// mesh, err rather than {}, err because we want our defer to receive
		// the allocated mesh data (if any), not some empty husk of a mesh.
		//
		name_actual, content := consume_section(&rest) or_return

		if name_actual != name_expected do return mesh, .Invalid_Section_Order

		target: []byte

		switch section_idx {
		case .KINDS:
			target = slice.to_bytes(mesh.kinds)
		case .SKINS:
			target = slice.to_bytes(mesh.skins)
		// case .VERTS:
		// TODO
		// case .TRIES:
		// TODO
		// case .ANIMS:
		// TODO
		}

		if len(content) != len(target) do return mesh, .Invalid_Section

		copy(target, content)
	}

	if len(rest) != 0 do return mesh, .Invalid_Section

	return mesh, nil
}

plte_chunk_to_data :: proc() {}
idat_chunk_to_data :: proc() {}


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

write_plte_chunk_to_mesh :: proc(mesh: ^Mesh, chunk: []byte) {
	plte := (^RGB)(raw_data(chunk))
	copy(mesh.tints[:], plte[TINTS_FIRST:][:TINTS])
}

write_idat_chunk_to_mesh :: proc(mesh: ^Mesh, chunk: []byte) -> Decode_Error {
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
	deflate.inflate_zlib(&raw, chunk, expected_output_size = raw_size) or_return

	if len(raw) != raw_size do return .Invalid_Chunk
	//
	// Check the filter type is 0 (no filters)
	//
	for image_y in 0 ..< h {
		if raw[image_y * stride] != 0 do return .Invalid_Chunk
	}
	//
	// Check that the separateor byte is empty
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
	err: Encode_Error, // a union which includes runtime.Allocator_Error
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
	err: Encode_Error,
) {
	// tile_names := slice.to_bytes(mesh.tile_names)
	//

	header := transmute([size_of(USTX_Header)]byte)USTX_Header {
		version = USTX_VERSION,
		tile_size = UV_TILE_SIZE,
		tile_count = u8(len(mesh.tiles)),
		skin_count = u8(len(mesh.skins)),
	}

	kinds := slice.to_bytes(mesh.kinds)
	skins := slice.to_bytes(mesh.skins)
	kinds_section_size := size_of(USTX_Section_Header) + len(kinds)
	skins_section_size := size_of(USTX_Section_Header) + len(skins)
	total_size := size_of(USTX_Header) + kinds_section_size + skins_section_size

	out := make([dynamic]byte, 0, total_size, allocator) or_return

	append(&out, ..header[:])
	append_ustx_section(&out, .KINDS, kinds)
	append_ustx_section(&out, .SKINS, skins)

	return out[:], nil
}

@(private)
append_ustx_section :: proc(
	out: ^[dynamic]byte,
	section_idx: Section_Index,
	section_content: []byte,
) {
	section_header := transmute([size_of(USTX_Section_Header)]byte)USTX_Section_Header {
		name = SECTION_NAMES[section_idx],
		size = u32le(len(section_content)),
	}

	append(out, ..section_header[:])
	append(out, ..section_content)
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


@(private)
consume_section :: proc(rest: ^[]byte) -> (USTX_Section_Name, []byte, USTX_Error) {
	r := rest^

	if len(r) < size_of(USTX_Section_Header) do return {}, {}, .Invalid_Section

	section_header := (^USTX_Section_Header)(raw_data(r))^
	section_size := int(section_header.size)
	rest_after_header := r[size_of(USTX_Section_Header):]

	if int(section_size) > len(rest_after_header) do return {}, {}, .Invalid_Section

	rest^ = rest_after_header[section_size:]

	return section_header.name, rest_after_header[:section_size], nil
}
