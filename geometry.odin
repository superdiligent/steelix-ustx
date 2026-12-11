package ustx

import "core:math"

MESH_MAX_TRIANGLES :: 1024
MESH_MAX_VERTICES :: 3 * MESH_MAX_TRIANGLES

//
// Position axes, are guaranteed to always be written as X, Y, Z.
// z  y
// | /
// |/__ x
//
Position3D :: [3]i16le
//
// We will make the minimum step size for mesh geometry (positioning of
// vertices) 5mm, i.e. 0.005m
//
MESH_STEP_SIZE_MM :: 5
MESH_STEP_SIZE_CM :: 0.5
MESH_STEP_SIZE_DM :: 0.05
MESH_STEP_SIZE_M :: 0.005
//
// Origin should be used in a way where the mesh is "placed at" origin
// and the world can "turn around" the object e.g. under a persons feet,
// or under whatever point in the mesh it should turn, i.e. for a flag
// origin should sit under the base of the flag-pole, because that is
// what you "rotate".
//
MESH_ORIGIN :: Position3D{0, 0, 0}

Vertex :: struct #packed {
	//
	// Positions in 3D will be recorded as number of steps from origin,
	// i.e. n steps of 5mm.
	//
	position: Position3D,
}

Triangle :: struct #packed {
	//
	// A triangle has 3 vertices (corners), each corner should be mapped to
	// a uv coordinate (x,y) in UV_TILE_SIZE + 1 space (which we promise
	// will always fit in a u8).
	//
	// Imagine that a triangle face has an "inside" and an "outside". Only
	// the "outside" is drawn. If you are facing the "outside" of the
	// triangle, assign the labeles a, b and c counter-clockwise. This will
	// allow cross product maths to tell us the direction the triangle is
	// facing. If you then look at the material "from the inside out" it
	// would appear to be assigned clockwise. So the rotation direction of
	// how you define a, b and c basically tells us which side is the
	// outside of the triangle.
	//
	verts: [3]u16le, // pointers to shared vertex definitions
	uvs:   [3][2]u8,
}

// UV is fractional (f32/f16?) coordinates within the image
// U is "across" (x?)
// V is "down" (y?)
// In a PNG image, [0] -> first row, but rows are "v", hence [v][u]

Primitive :: struct {
	// A distinct sub-mesh
}


steps_to_metres :: proc(vert: Vertex) -> (metres: [3]f32) {
	for steps, axis in vert.position {
		metres[axis] = f32(steps) * MESH_STEP_SIZE_M
	}

	return metres
}

metres_to_steps :: proc(metres: [3]f32) -> (vert: Vertex, ok: bool) {
	for m, axis in metres {
		steps := math.round(m / MESH_STEP_SIZE_M)

		if steps > f32(max(i16)) do return {}, false
		if steps < f32(min(i16)) do return {}, false

		vert.position[axis] = i16le(steps)
	}

	return vert, true
}
