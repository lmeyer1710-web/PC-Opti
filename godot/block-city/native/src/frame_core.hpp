// Block City frame analysis: the building as a real structure, solved the way engineering software solves a frame.
//
// Every structural piece is a body with six ways to move (three along, three turning). A long, slender piece (a
// girder, a long column) is cut inside into a short chain of such bodies so it can bend along its length, not only at
// its ends. Where two pieces touch, their contact face is a set of springs spread over that face (the rigid-body-spring
// model): pressing together and pulling apart across it, sliding along it both ways, twisting about it and bending
// about both of its axes. How stiff each spring is comes from the two materials and how far each body's centre lies
// from the face, so a chain of segments behaves as a beam with the members' real section. Pieces on the ground are held
// by the same kind of face to the ground below them. Weight (and any impact load) goes on as forces, the whole system
// K u = f is solved at once with a sparse Cholesky factorisation (Eigen), and every face then reports the forces that
// actually pass through it: axial, two shears, twist, two bending moments. Those are checked against what the
// materials and the connection holds.
//
// Plain C++ and Eigen only, so the maths can be tested without Godot (tests/test_core.cpp); frame_model.cpp wraps it
// for the game.
#pragma once

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace bcframe {

struct V3 {
	double x = 0, y = 0, z = 0;
	V3() = default;
	V3(double a, double b, double c) : x(a), y(b), z(c) {}
	V3 operator+(const V3 &o) const { return {x + o.x, y + o.y, z + o.z}; }
	V3 operator-(const V3 &o) const { return {x - o.x, y - o.y, z - o.z}; }
	V3 operator*(double s) const { return {x * s, y * s, z * s}; }
	double operator[](int i) const { return i == 0 ? x : (i == 1 ? y : z); }
	double &operator[](int i) { return i == 0 ? x : (i == 1 ? y : z); }
	double dot(const V3 &o) const { return x * o.x + y * o.y + z * o.z; }
	V3 cross(const V3 &o) const { return {y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x}; }
	double len() const;
};

// ---------------------------------------------------------------------------------------------------------------
// The general model: nodes with six degrees of freedom, face springs between two nodes (or one node and the ground),
// and loads. FrameCore below builds one of these from the game's pieces; the tests build them by hand.

// Spring stiffness of one face, in its own frame: n is the face normal (pointing from node a's side to node b's),
// t1 and t2 lie in the face.
struct FaceStiffness {
	double kn = 0;   // along n, force per metre
	double kt1 = 0;  // sliding along t1
	double kt2 = 0;  // sliding along t2
	double rn = 0;   // twisting about n, moment per radian
	double r1 = 0;   // bending about t1
	double r2 = 0;   // bending about t2
};

struct Spring {
	int a = -1;           // node
	int b = -1;           // node, or -1 for the fixed ground
	V3 at;                // face centre (where the springs act)
	V3 n, t1, t2;         // face frame (unit vectors)
	FaceStiffness k;
};

// The forces passing through a face, in its own frame (n from a towards b, so N > 0 pulls the face apart).
struct FaceForce {
	double N = 0, V1 = 0, V2 = 0, T = 0, M1 = 0, M2 = 0;
	// Relative rotation across the face about t1 and t2 (radians), for plastic hinges and rocking.
	double phi1 = 0, phi2 = 0;
	// How far the face opened along n (metres; < 0 pressed together).
	double dn = 0;
};

struct Model {
	int nodes = 0;
	std::vector<V3> node_pos;
	std::vector<Spring> springs;
	// Six loads per node: force x, y, z, moment x, y, z.
	std::vector<double> load;
	// Six flags per node: 1 holds that degree of freedom at zero (for hand-built tests; the game uses ground springs).
	std::vector<uint8_t> fixed;

	int add_node(const V3 &p);
	void resize_loads();
};

struct SolveResult {
	bool ok = false;
	int dofs = 0;
	double ms = 0;            // time to assemble and factor, milliseconds
	std::vector<double> u;    // 6 per node
	std::vector<FaceForce> force;   // one per spring
};

// Solves K u = f for the model. Mechanisms (a part held by nothing, or turning freely about a pin) get a tiny
// stiffness to the ground on every degree of freedom, far too small to change a held structure, so the system is
// never singular; their displacement then comes out huge, which the caller reads as "not held".
// A factorisation kept between solves of systems with the same pattern (the same nodes and springs, only their
// stiffness changed: faces opening, rocking, cracking or yielding), so the ordering work is done once.
struct Factor;
Factor *new_factor();
void free_factor(Factor *f);
SolveResult solve(const Model &m, Factor *reuse = nullptr, bool same_pattern = false);

// ---------------------------------------------------------------------------------------------------------------
// The game's pieces.

struct Material {
	double E = 1e6;        // stiffness (tonnes-force per square metre), with the section factor already in it
	double G = 4e5;        // shear stiffness
	double crush = 1000;   // compressive strength over a face (t/m2)
	double bend = 100;     // bending strength: moment over section modulus at a face (t/m2), as StructureSolver's
	double shear = 50;     // shear strength over a face (t/m2)
	double tension = 50;   // pulling apart, for the material itself (contact or continuous joints)
	bool ductile = false;  // steel and aluminium yield and stay bent (a plastic hinge) instead of snapping
	bool cracks = false;   // concrete and masonry crack and lose stiffness before they fail
};

struct JointType {
	double shear = -1;     // t/m2 of face it passes sideways before it lets go (< 0: the material's own)
	double moment = 1;     // share of the member's bending strength the connection keeps (0: a pin)
	double tension = -1;   // t/m2 it holds pulling apart (< 0: the material's own; 0: none, it lifts off)
	double rot = 1;        // share of full bending stiffness (a pin turns freely, a bolted tab partly)
	bool uni = false;      // only presses: it opens (and rocks on an edge) rather than pull (a seat, mortar)
};

struct Piece {
	V3 pos;     // centre
	V3 size;    // full extents
	int mat = 0;
	bool grounded = false;   // on the ground (footing, pile cap, anything anchored)
	bool tied = false;       // bolted into the ground: holds pull as well as push
	double bend_k = 1;       // its bending strength against the material's (reinforcing in concrete)
	double tension_k = 1;    // its own pull strength against the material's (reinforcing in concrete)
	double tie = 1;          // how strongly it is tied into the building: scales what its connections hold
	// What it holds pressed across its top and bottom faces against the material's crushing strength: timber is
	// many times weaker pressed across its grain (a beam lying on a post) than along it (the post itself).
	double crush_k = 1;
};

// One contact between two pieces (a < b), from the game's neighbour lists.
struct Contact {
	int a = -1, b = -1;
	int type = 0;          // index into the joint types
	double weak = 1;       // stiffness share (infill against its frame touches it only loosely)
	// Geometry, worked out once.
	V3 at;                 // face centre
	int axis = 1;          // face normal axis (0 x, 1 y, 2 z)
	double w1 = 0, w2 = 0; // face extents along the other two axes (in order)
	bool vertical = false; // the face is horizontal (one piece rests on the other)
};

struct PieceResult {
	float util = 0, crush = 0, bend = 0, shear = 0, tension = 0;
	float load = 0;        // the largest force pressing through it (tonnes)
	int holder = -1;       // the piece taking most of its weight (-1: the ground or nothing)
	float dx = 0, dy = 0, dz = 0;   // displacement where it moved most (metres)
	float sag = 0;         // how far it bows down between its own ends or supports (metres, >= 0)
	float fx = 0, fy = 0, fz = 0;   // middle of the face where it is worked hardest
	uint8_t hinge = 0;     // 1: a plastic hinge has formed in it or at one of its joints
	uint8_t cracked = 0;   // 1: it has cracked somewhere
	float buckle = 0;      // a column's use against buckling with its lean (beam-column check), 0 when not checked
	uint8_t buckled = 0;   // 1: it has gone past its buckling load
};

struct Broken {
	int a, b, type;
};

class FrameCore {
public:
	// Pieces cut into a chain when their long side is at least this many times their thickness, and this long.
	double slender_ratio = 3.0;
	double slender_min = 1.6;
	double segment = 0.9;      // target segment length (m)
	int max_segments = 8;
	double hinge_stiffness = 0.02;   // what is left of a yielded joint's bending stiffness
	double hinge_limit = 0.06;       // plastic rotation (radians) a hinge takes before it tears
	double crack_at = 0.55;          // bending use at which concrete and masonry crack
	double crack_stiffness = 0.45;   // what is left of a cracked face's bending stiffness
	double damage_weakens = 0.7;     // as StructureSolver.DAMAGE_WEAKENS
	double ground_depth = 0.5;       // the ground's own give, as this depth of
	double ground_E = 2.0e6;         // material this stiff
	int hinge_rounds = 8;            // re-solves allowed in one call as faces open, rock, crack and hinges form
	double uni_tension = 50;         // contacts between materials holding less pull than this only press

	void set_pieces(const std::vector<Piece> &p);
	void set_contacts(const std::vector<Contact> &c);
	// Per-piece factors on strength (empty arrays leave 1): bending, its own pull, and how well it is tied in.
	void set_piece_factors(const std::vector<float> &bend_k, const std::vector<float> &tension_k, const std::vector<float> &tie) {
		for (size_t i = 0; i < pieces.size(); i++) {
			pieces[i].bend_k = i < bend_k.size() ? bend_k[i] : 1.0;
			pieces[i].tension_k = i < tension_k.size() ? tension_k[i] : 1.0;
			pieces[i].tie = i < tie.size() ? tie[i] : 1.0;
		}
	}
	// Timber across its grain (Piece::crush_k), per piece; empty leaves 1.
	void set_crush_k(const std::vector<float> &k) {
		for (size_t i = 0; i < pieces.size(); i++)
			pieces[i].crush_k = i < k.size() ? std::max(0.05, double(k[i])) : 1.0;
	}
	// Columns and walls that can buckle, for the next solves (StructureSolver works out how far each is free to bow
	// between the floors that brace it, which changes as members fall): chi, the share of its crushing strength it
	// keeps against buckling (1 for a stocky one), and ncr, the load (tonnes) at which it buckles outright (0: not
	// checked). Its lean then adds to the bending at its ends, more the nearer it is to ncr (P-delta).
	void set_buckling(const std::vector<float> &chi, const std::vector<float> &ncr) {
		buck_chi = chi;
		buck_ncr = ncr;
	}
	// A slab resting on a column punches through round the column's head when the weight it passes down there is more
	// than this (tonnes, whole strength), per contact in the order given to set_contacts (0: no punching check).
	void set_punching(const std::vector<float> &cap) {
		punch_cap = cap;
		piece_cons.clear();
	}
	void set_materials(const std::vector<Material> &m) { mats = m; }
	void set_joint_types(const std::vector<JointType> &j) { jtypes = j; }
	void reset_state();

	// Solves the pieces marked active (1) under the given loads (tonnes, down; one per piece). Torn contacts carry
	// nothing. strength: 1 - damage share per piece (empty: all whole). Returns false if the factorisation failed.
	// rank: steps from the ground along the way the reach search found (0 on the ground), so the piece each one
	// hands its weight to is always nearer the ground and the load paths drawn never go round in circles.
	bool solve_pieces(const std::vector<uint8_t> &active, const std::vector<double> &loads,
			const std::vector<float> &damage, const std::vector<int64_t> &torn_keys,
			const std::vector<int32_t> &rank = {});

	static int64_t key(int a, int b) { return int64_t(a < b ? a : b) * 1000003 + (a < b ? b : a); }

	// Results of the last solve.
	std::vector<PieceResult> result;    // one per piece (zeros for those not solved)
	std::vector<Broken> broken;         // connections that let go
	std::vector<float> contact_util;    // per contact, the worse side's use (for overlays), -1 when not solved
	std::vector<FaceForce> contact_force;
	double last_ms = 0;
	int last_dofs = 0;
	int last_rounds = 0;
	int hinges_formed = 0;
	int punched = 0;       // slab-column connections punched through in the last solve
	int buckled = 0;       // columns past their buckling load in the last solve

	const std::vector<Contact> &contacts() const { return cons; }

private:
	std::vector<Piece> pieces;
	std::vector<Contact> cons;
	std::vector<Material> mats;
	std::vector<JointType> jtypes;
	std::vector<float> buck_chi, buck_ncr, punch_cap;
	std::vector<std::vector<int>> piece_cons;   // per piece, the contacts it is part of (for punching)
	std::unordered_map<int64_t, int> con_of;
	// Lasting damage: plastic hinges (rotation already taken) and cracks, per contact and per internal face.
	std::vector<double> hinge_rot;      // per contact; < 0: no hinge
	std::vector<uint8_t> con_cracked;
	// Faces that only press: 0 closed, 1 open (a gap: carries nothing). Kept from call to call as the starting
	// guess, and settled again in every call.
	std::vector<uint8_t> con_state;
	// Faces that only press can't take more bending than the weight on them, pushed to their edge, resists: past that
	// they rock on the edge. Their bending stiffness is scaled down (a secant, settled over the rounds) until the
	// moment through them is what they can hold. 1: not rocking.
	std::vector<float> con_rock;
	bool unilateral(const Contact &c) const;
	std::unordered_map<int64_t, double> inner_hinge;   // piece * 64 + face -> rotation
	std::unordered_map<int64_t, uint8_t> inner_crack;
	// Per piece: how it is cut (segments along which axis).
	struct Cut {
		int axis = -1;
		int segs = 1;
	};
	std::vector<Cut> cut;

	void face_geometry(Contact &c) const;
	FaceStiffness face_stiffness(double A, double w_t1, double w_t2, double Ea, double Ga, double ha, double Eb,
			double Gb, double hb) const;
};

} // namespace bcframe
