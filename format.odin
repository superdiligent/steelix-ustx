package ustx

import "base:runtime"
import "core:bytes"
import "core:compress"
import "core:image"

PNG_Error :: enum {
	None,
	Missing_Signature,
	Invalid_Chunk,
	Invalid_Chunk_Order,
	Compression_Failed,
}

USTX_Error :: enum {
	None,
	Unsupported_Version,
	Unsupported_Tile_Size,
	Invalid_Section,
	Invalid_Section_Order,
}

Error :: union #shared_nil {
	Mesh_Error,
	PNG_Error,
	USTX_Error,
	runtime.Allocator_Error,
}

@(private)
error_from_compress :: proc(err: compress.Error) -> Error {
	if err == nil do return nil
	if alloc_err, ok := err.(runtime.Allocator_Error); ok do return alloc_err

	return .Compression_Failed
}

encode :: proc(mesh: ^Mesh, allocator := context.allocator) -> (png: []byte, err: Error) {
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

decode :: proc(data: []byte, allocator := context.allocator) -> (mesh: Mesh, err: Error) {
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
