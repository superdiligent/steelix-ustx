package ustx

UV_TILE_SIZE :: 192
UV_Tile :: [UV_TILE_SIZE][UV_TILE_SIZE]u8
UV_TILE_NAME_LENGTH :: 16
UV_Tile_Name :: [UV_TILE_NAME_LENGTH]u8

// uv_tile_name_from_string :: proc(s: string) -> (n: UV_Tile_Name, ok: bool) {
// 	if len(s) == 0 || len(s) > UV_TILE_NAME_LENGTH {
// 		return {}, false
// 	}

// 	for r in s {
// 		if !uv_tile_name_character_is_valid(r) {
// 			return {}, false
// 		}
// 	}

// 	copy(n[:], s)

// 	return n, true
// }

// uv_tile_name_to_string :: proc(n: ^UV_Tile_Name) -> string {
// 	return strings.truncate_to_byte(string(n[:]), 0)
// }

// @(private)
// uv_tile_name_character_is_valid :: proc(r: rune) -> bool {
// 	switch r {
// 	case 'a' ..= 'z':
// 		return true
// 	case '0' ..= '9':
// 		return true
// 	case '_':
// 		return true
// 	case:
// 		return false
// 	}
// }
