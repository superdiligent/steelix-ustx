package ustx

import "core:math"

COLORSPACE_BITS :: 8
COLORSPACE_SIZE :: 1 << COLORSPACE_BITS // 256

// Sparse f32 2d array type where we will store the f32 normal vectors
// indexed the way they will be referenced in our PNGs so that we can
// look up an f32 value directly by index.
//
// 208 values
//
Normals :: [COLORSPACE_SIZE][3]f32
NORMALS :: COLORSPACE_SIZE - 48

// Sparse u8 array type where we will store greyscale values, indexes
// the way they will be referenced in our PNGs for occlusion, reflection,
// emission, etc.
//
// 32 values
//
Greys :: [COLORSPACE_SIZE]u8
GREYS :: 32

//
//
//
TINTS_FIRST :: NORMALS + GREYS
TINTS :: 16

// The type for an output palette to PLTE
//
RGB :: [COLORSPACE_SIZE][3]u8

// Golden angle
// ~2.4 rad, a magical number to help us avoid converging on columns
//
GOLDEN_ANGLE :: 2.39996323


Engine_Palette :: struct {
	rgb: RGB,
	nml: Normals,
	gsl: Greys,
}


engine_palette: Engine_Palette

@(init)
build_engine_palette :: proc "contextless" () {
	// We want to place 208 points as evenly as we can over the surface of
	// a sphere.
	//
	// Each point is a direction in 3d space, and becomes a normal in our
	// palette. So a normal, is just a point in space (x, y, z).
	//
	for i in 0 ..< NORMALS {
		// We need to generate some optimially useful set of points in space
		// such that we have good coverage in different directions.
		//
		// This may not look "regular" but effectively if we walk down a
		// sphere in a spiral pattern gradually from top to bottom, we end
		// up with even density between points (a "fair" distribution).
		//
		// First we divide our spheres height into 208 bands and we place
		// one point in the middle of each band.
		//
		z := 1 - 2 * (f32(i) + 0.5) / NORMALS
		//
		// Now take the *sphere* and take a slice of it horizontally and
		// you get a circle which is small near the poles and wide in the
		// middle.
		//
		r := math.sqrt(1 - z * z)
		//
		// Now we need to do our steps around the horizontal slice, and we
		// want to aviod it becoming evenly spaced columns, so we use a
		// neat magical number to decide the distancing.
		//
		phi := f32(i) * GOLDEN_ANGLE
		//
		// We step along a circle using phi distance in radians and cos/sin,
		// and then we use our z for the vertical (height) placement.
		//
		n := [3]f32{r * math.cos(phi), r * math.sin(phi), z}

		engine_palette.nml[i] = n

		for color_idx, component_idx in n {
			engine_palette.rgb[i][component_idx] = u8(math.round((color_idx + 1) * 127.5))
		}
	}

	for i in 0 ..< GREYS {
		palette_idx := NORMALS + i
		color := u8(math.round(f32(i) * 255 / (GREYS - 1)))

		engine_palette.gsl[palette_idx] = color
		engine_palette.rgb[palette_idx] = {color, color, color}
	}
}
