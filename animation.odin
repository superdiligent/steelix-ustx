package ustx

Node :: struct {
	// Any Node can be animated (has a channel)
}
Root :: struct {
	// The root is a Node (allows us to animate movement in space in some cases)
}
Bone :: struct {
	// A Bone is a Node
}


// Granny / Casey Muratori ep1
Channel :: struct {}


// previously one way things worked was you just hand an engine a struct like this
// but it was a difficult abstraction to work with


// I *think* a control is basically like some subset of joints or wahtever within a mesh and how they move?
Control :: struct {
	// model
	// animation
	// time
	// indices
}
