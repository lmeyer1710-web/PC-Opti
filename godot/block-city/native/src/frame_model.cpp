#include "frame_model.hpp"

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

void BlockFrame::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_pieces", "pos", "size", "mat", "grounded", "tied"), &BlockFrame::set_pieces);
	ClassDB::bind_method(D_METHOD("set_contacts", "a", "b", "type", "weak"), &BlockFrame::set_contacts);
	ClassDB::bind_method(D_METHOD("set_piece_factors", "bend_k", "tension_k", "tie"), &BlockFrame::set_piece_factors);
	ClassDB::bind_method(D_METHOD("set_materials", "table"), &BlockFrame::set_materials);
	ClassDB::bind_method(D_METHOD("set_links", "a", "b", "pa", "pb", "ea_l", "cap_t", "cap_c"), &BlockFrame::set_links);
	ClassDB::bind_method(D_METHOD("set_link_active", "on"), &BlockFrame::set_link_active);
	ClassDB::bind_method(D_METHOD("get_link_util"), &BlockFrame::get_link_util);
	ClassDB::bind_method(D_METHOD("get_link_state"), &BlockFrame::get_link_state);
	ClassDB::bind_method(D_METHOD("set_joint_types", "table"), &BlockFrame::set_joint_types);
	ClassDB::bind_method(D_METHOD("set_param", "name", "value"), &BlockFrame::set_param);
	ClassDB::bind_method(D_METHOD("reset_state"), &BlockFrame::reset_state);
	ClassDB::bind_method(D_METHOD("solve", "active", "loads", "damage", "torn", "rank"), &BlockFrame::solve);
	ClassDB::bind_method(D_METHOD("get_util"), &BlockFrame::get_util);
	ClassDB::bind_method(D_METHOD("get_crush"), &BlockFrame::get_crush);
	ClassDB::bind_method(D_METHOD("get_bend"), &BlockFrame::get_bend);
	ClassDB::bind_method(D_METHOD("get_shear"), &BlockFrame::get_shear);
	ClassDB::bind_method(D_METHOD("get_tension"), &BlockFrame::get_tension);
	ClassDB::bind_method(D_METHOD("get_load"), &BlockFrame::get_load);
	ClassDB::bind_method(D_METHOD("get_sag"), &BlockFrame::get_sag);
	ClassDB::bind_method(D_METHOD("get_holder"), &BlockFrame::get_holder);
	ClassDB::bind_method(D_METHOD("get_disp"), &BlockFrame::get_disp);
	ClassDB::bind_method(D_METHOD("get_fail_at"), &BlockFrame::get_fail_at);
	ClassDB::bind_method(D_METHOD("get_flags"), &BlockFrame::get_flags);
	ClassDB::bind_method(D_METHOD("get_broken"), &BlockFrame::get_broken);
	ClassDB::bind_method(D_METHOD("get_contact_util"), &BlockFrame::get_contact_util);
	ClassDB::bind_method(D_METHOD("get_last_ms"), &BlockFrame::get_last_ms);
	ClassDB::bind_method(D_METHOD("get_last_dofs"), &BlockFrame::get_last_dofs);
	ClassDB::bind_method(D_METHOD("get_last_rounds"), &BlockFrame::get_last_rounds);
	ClassDB::bind_method(D_METHOD("get_hinges_formed"), &BlockFrame::get_hinges_formed);
	ClassDB::bind_method(D_METHOD("version"), &BlockFrame::version);
}

static bcframe::V3 v3(const Vector3 &v) { return bcframe::V3(v.x, v.y, v.z); }

void BlockFrame::set_pieces(const PackedVector3Array &pos, const PackedVector3Array &size, const PackedInt32Array &mat,
		const PackedByteArray &grounded, const PackedByteArray &tied) {
	std::vector<bcframe::Piece> p(size_t(pos.size()));
	for (int64_t i = 0; i < pos.size(); i++) {
		p[size_t(i)].pos = v3(pos[i]);
		p[size_t(i)].size = v3(size[i]);
		p[size_t(i)].mat = mat[i];
		p[size_t(i)].grounded = i < grounded.size() && grounded[i];
		p[size_t(i)].tied = i < tied.size() && tied[i];
	}
	core.set_pieces(p);
}

void BlockFrame::set_piece_factors(const PackedFloat32Array &bend_k, const PackedFloat32Array &tension_k,
		const PackedFloat32Array &tie) {
	core.set_piece_factors(std::vector<float>(bend_k.ptr(), bend_k.ptr() + bend_k.size()),
			std::vector<float>(tension_k.ptr(), tension_k.ptr() + tension_k.size()),
			std::vector<float>(tie.ptr(), tie.ptr() + tie.size()));
}

void BlockFrame::set_contacts(const PackedInt32Array &a, const PackedInt32Array &b, const PackedInt32Array &type,
		const PackedFloat32Array &weak) {
	std::vector<bcframe::Contact> c(size_t(a.size()));
	for (int64_t k = 0; k < a.size(); k++) {
		c[size_t(k)].a = a[k];
		c[size_t(k)].b = b[k];
		c[size_t(k)].type = k < type.size() ? type[k] : 0;
		c[size_t(k)].weak = k < weak.size() ? weak[k] : 1.0;
	}
	core.set_contacts(c);
}

static double num(const Dictionary &d, const char *k, double def) {
	return d.has(k) ? double(d[k]) : def;
}

void BlockFrame::set_materials(const Array &table) {
	std::vector<bcframe::Material> m(size_t(table.size()));
	for (int64_t i = 0; i < table.size(); i++) {
		Dictionary d = table[i];
		bcframe::Material &x = m[size_t(i)];
		x.E = num(d, "E", x.E);
		x.G = num(d, "G", x.G);
		x.crush = num(d, "crush", x.crush);
		x.bend = num(d, "bend", x.bend);
		x.shear = num(d, "shear", x.shear);
		x.tension = num(d, "tension", x.tension);
		x.ductile = num(d, "ductile", 0) != 0;
		x.cracks = num(d, "cracks", 0) != 0;
	}
	core.set_materials(m);
}

void BlockFrame::set_links(const PackedInt32Array &a, const PackedInt32Array &b, const PackedVector3Array &pa,
		const PackedVector3Array &pb, const PackedFloat64Array &ea_l, const PackedFloat64Array &cap_t,
		const PackedFloat64Array &cap_c) {
	std::vector<bcframe::Link> l(size_t(a.size()));
	for (int64_t k = 0; k < a.size(); k++) {
		bcframe::Link &x = l[size_t(k)];
		x.a = a[k];
		x.b = k < b.size() ? b[k] : -1;
		Vector3 p = k < pa.size() ? pa[k] : Vector3();
		Vector3 q = k < pb.size() ? pb[k] : Vector3();
		x.pa = bcframe::V3(p.x, p.y, p.z);
		x.pb = bcframe::V3(q.x, q.y, q.z);
		x.ea_l = k < ea_l.size() ? ea_l[k] : 0.0;
		x.cap_t = k < cap_t.size() ? cap_t[k] : 0.0;
		x.cap_c = k < cap_c.size() ? cap_c[k] : 0.0;
	}
	core.set_links(l);
}

void BlockFrame::set_link_active(const PackedByteArray &on) {
	core.set_link_active(std::vector<uint8_t>(on.ptr(), on.ptr() + on.size()));
}

PackedFloat32Array BlockFrame::get_link_util() const {
	PackedFloat32Array r;
	r.resize(int64_t(core.link_util.size()));
	for (size_t k = 0; k < core.link_util.size(); k++)
		r.set(int64_t(k), core.link_util[k]);
	return r;
}

PackedByteArray BlockFrame::get_link_state() const {
	PackedByteArray r;
	r.resize(int64_t(core.link_state.size()));
	for (size_t k = 0; k < core.link_state.size(); k++)
		r.set(int64_t(k), core.link_state[k]);
	return r;
}

void BlockFrame::set_joint_types(const Array &table) {
	std::vector<bcframe::JointType> j(size_t(table.size()));
	for (int64_t i = 0; i < table.size(); i++) {
		Dictionary d = table[i];
		bcframe::JointType &x = j[size_t(i)];
		x.shear = num(d, "shear", x.shear);
		x.moment = num(d, "moment", x.moment);
		x.tension = num(d, "tension", x.tension);
		x.rot = num(d, "rot", x.rot);
		x.uni = num(d, "uni", 0) != 0;
	}
	core.set_joint_types(j);
}

void BlockFrame::set_param(const String &name, double v) {
	if (name == "slender_ratio") core.slender_ratio = v;
	else if (name == "slender_min") core.slender_min = v;
	else if (name == "segment") core.segment = v;
	else if (name == "max_segments") core.max_segments = int(v);
	else if (name == "hinge_stiffness") core.hinge_stiffness = v;
	else if (name == "hinge_limit") core.hinge_limit = v;
	else if (name == "crack_at") core.crack_at = v;
	else if (name == "crack_stiffness") core.crack_stiffness = v;
	else if (name == "damage_weakens") core.damage_weakens = v;
	else if (name == "ground_depth") core.ground_depth = v;
	else if (name == "ground_E") core.ground_E = v;
	else if (name == "hinge_rounds") core.hinge_rounds = int(v);
}

void BlockFrame::reset_state() { core.reset_state(); }

bool BlockFrame::solve(const PackedByteArray &active, const PackedFloat64Array &loads, const PackedFloat32Array &damage,
		const PackedInt64Array &torn, const PackedInt32Array &rank) {
	std::vector<uint8_t> act(active.ptr(), active.ptr() + active.size());
	std::vector<double> ld(loads.ptr(), loads.ptr() + loads.size());
	std::vector<float> dm(damage.ptr(), damage.ptr() + damage.size());
	std::vector<int64_t> tk(torn.ptr(), torn.ptr() + torn.size());
	std::vector<int32_t> rk(rank.ptr(), rank.ptr() + rank.size());
	return core.solve_pieces(act, ld, dm, tk, rk);
}

#define PER_PIECE_F(name, field)                                \
	PackedFloat32Array BlockFrame::name() const {                \
		PackedFloat32Array a;                                    \
		a.resize(int64_t(core.result.size()));                   \
		float *w = a.ptrw();                                     \
		for (size_t i = 0; i < core.result.size(); i++)          \
			w[i] = core.result[i].field;                         \
		return a;                                                \
	}
PER_PIECE_F(get_util, util)
PER_PIECE_F(get_crush, crush)
PER_PIECE_F(get_bend, bend)
PER_PIECE_F(get_shear, shear)
PER_PIECE_F(get_tension, tension)
PER_PIECE_F(get_load, load)
PER_PIECE_F(get_sag, sag)

PackedInt32Array BlockFrame::get_holder() const {
	PackedInt32Array a;
	a.resize(int64_t(core.result.size()));
	for (size_t i = 0; i < core.result.size(); i++)
		a.set(int64_t(i), core.result[i].holder);
	return a;
}

PackedVector3Array BlockFrame::get_disp() const {
	PackedVector3Array a;
	a.resize(int64_t(core.result.size()));
	for (size_t i = 0; i < core.result.size(); i++)
		a.set(int64_t(i), Vector3(core.result[i].dx, core.result[i].dy, core.result[i].dz));
	return a;
}

PackedVector3Array BlockFrame::get_fail_at() const {
	PackedVector3Array a;
	a.resize(int64_t(core.result.size()));
	for (size_t i = 0; i < core.result.size(); i++)
		a.set(int64_t(i), Vector3(core.result[i].fx, core.result[i].fy, core.result[i].fz));
	return a;
}

PackedByteArray BlockFrame::get_flags() const {
	PackedByteArray a;
	a.resize(int64_t(core.result.size()));
	for (size_t i = 0; i < core.result.size(); i++)
		a.set(int64_t(i), uint8_t(core.result[i].hinge | (core.result[i].cracked << 1)));
	return a;
}

PackedInt32Array BlockFrame::get_broken() const {
	PackedInt32Array a;
	for (const auto &b : core.broken) {
		a.push_back(b.a);
		a.push_back(b.b);
		a.push_back(b.type);
	}
	return a;
}

PackedFloat32Array BlockFrame::get_contact_util() const {
	PackedFloat32Array a;
	a.resize(int64_t(core.contact_util.size()));
	for (size_t i = 0; i < core.contact_util.size(); i++)
		a.set(int64_t(i), core.contact_util[i]);
	return a;
}
