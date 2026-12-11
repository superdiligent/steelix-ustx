package ustx

import "core:slice"

USTX_VERSION :: 1
USTX_Header :: struct #packed {
	version:     u16le,
	tile_size:   u16le,
	tiles_count: u8,
	skins_count: u8,
	verts_count: u16le,
	faces_count: u16le,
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
	VERTS,
	FACES,
	// ANIMS, // TBD
}
@(rodata)
SECTION_NAMES := [Section_Index]USTX_Section_Name {
	// .TILES = "TILES", // these are in the IDAT chunk
	.KINDS = "KINDS",
	.SKINS = "SKINS",
	// .TINTS = "TINTS", // these are in the PLTE chunk
	.VERTS = "VERTS",
	.FACES = "FACES",
	// .ANIMS = "ANIMS", // TBD
}

@(private)
ustx_chunk_to_mesh :: proc(
	chunk: []byte,
	allocator := context.allocator,
) -> (
	mesh: Mesh,
	err: Error,
) {
	defer if err != nil {
		mesh_destroy(&mesh, allocator)
		mesh = {}
	}

	if len(chunk) < size_of(USTX_Header) do return {}, .Invalid_Chunk

	header := (^USTX_Header)(raw_data(chunk))^
	if header.version != USTX_VERSION do return {}, .Unsupported_Version
	if header.tile_size != UV_TILE_SIZE do return {}, .Unsupported_Tile_Size
	if header.tiles_count > MESH_MAX_UV_TILES do return {}, .Unsupported_Tile_Count
	if header.tiles_count < MESH_MIN_UV_TILES do return {}, .Unsupported_Tile_Count

	mesh = mesh_allocate(
		header.tiles_count,
		header.skins_count,
		header.verts_count,
		header.faces_count,
		allocator,
	) or_return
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
		case .VERTS:
			target = slice.to_bytes(mesh.verts)
		// TODO
		case .FACES:
			target = slice.to_bytes(mesh.faces)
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

@(private)
mesh_to_ustx_chunk :: proc(
	mesh: ^Mesh,
	allocator := context.allocator,
) -> (
	ustx: []byte,
	err: Error,
) {
	header := transmute([size_of(USTX_Header)]byte)USTX_Header {
		version = USTX_VERSION,
		tile_size = UV_TILE_SIZE,
		tiles_count = u8(len(mesh.tiles)),
		skins_count = u8(len(mesh.skins)),
		verts_count = u16le(len(mesh.verts)),
		faces_count = u16le(len(mesh.faces)),
	}

	kinds := slice.to_bytes(mesh.kinds)
	skins := slice.to_bytes(mesh.skins)
	verts := slice.to_bytes(mesh.verts)
	faces := slice.to_bytes(mesh.faces)
	kinds_section_size := size_of(USTX_Section_Header) + len(kinds)
	skins_section_size := size_of(USTX_Section_Header) + len(skins)
	verts_section_size := size_of(USTX_Section_Header) + len(verts)
	faces_section_size := size_of(USTX_Section_Header) + len(faces)
	total_size :=
		size_of(USTX_Header) +
		kinds_section_size +
		skins_section_size +
		verts_section_size +
		faces_section_size

	out := make([dynamic]byte, 0, total_size, allocator) or_return

	append(&out, ..header[:])
	append_ustx_section(&out, .KINDS, kinds)
	append_ustx_section(&out, .SKINS, skins)
	append_ustx_section(&out, .VERTS, verts)
	append_ustx_section(&out, .FACES, faces)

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
