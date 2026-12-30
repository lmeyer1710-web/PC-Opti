// BlockFrame: the frame solver (frame_core) as a Godot class. FrameSolver (scripts/frame_solver.gd) hands it the
// pieces, their contacts and the material tables once, then asks it to solve the standing pieces whenever the
// structural check runs, on a worker thread.
#pragma once

#include "frame_core.hpp"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

namespace godot {

class BlockFrame : public RefCounted {
	GDCLASS(BlockFrame, RefCounted)

	bcframe::FrameCore core;

protected:
	static void _bind_methods();

public:
	void set_pieces(const PackedVector3Array &pos, const PackedVector3Array &size, const PackedInt32Array &mat,
			const PackedByteArray &grounded, const PackedByteArray &tied);
	void set_piece_factors(const PackedFloat32Array &bend_k, const PackedFloat32Array &tension_k,
			const PackedFloat32Array &tie);
	void set_contacts(const PackedInt32Array &a, const PackedInt32Array &b, const PackedInt32Array &type,
			const PackedFloat32Array &weak);
	void set_materials(const Array &table);
	void set_links(const PackedInt32Array &a, const PackedInt32Array &b, const PackedVector3Array &pa,
			const PackedVector3Array &pb, const PackedFloat64Array &ea_l, const PackedFloat64Array &cap_t,
			const PackedFloat64Array &cap_c);
	void set_link_active(const PackedByteArray &on);
	PackedFloat32Array get_link_util() const;
	PackedByteArray get_link_state() const;
	void set_joint_types(const Array &table);
	void set_param(const String &name, double value);
	void reset_state();
	bool solve(const PackedByteArray &active, const PackedFloat64Array &loads, const PackedFloat32Array &damage,
			const PackedInt64Array &torn, const PackedInt32Array &rank);

	PackedFloat32Array get_util() const;
	PackedFloat32Array get_crush() const;
	PackedFloat32Array get_bend() const;
	PackedFloat32Array get_shear() const;
	PackedFloat32Array get_tension() const;
	PackedFloat32Array get_load() const;
	PackedFloat32Array get_sag() const;
	PackedInt32Array get_holder() const;
	PackedVector3Array get_disp() const;
	PackedVector3Array get_fail_at() const;
	PackedByteArray get_flags() const;
	PackedInt32Array get_broken() const;
	PackedFloat32Array get_contact_util() const;
	double get_last_ms() const { return core.last_ms; }
	int get_last_dofs() const { return core.last_dofs; }
	int get_last_rounds() const { return core.last_rounds; }
	int get_hinges_formed() const { return core.hinges_formed; }
	String version() const { return "1"; }
};

} // namespace godot
