#include "frame_core.hpp"

#include <Eigen/Sparse>
#include <Eigen/SparseCholesky>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>

namespace bcframe {

double V3::len() const { return std::sqrt(x * x + y * y + z * z); }

int Model::add_node(const V3 &p) {
	node_pos.push_back(p);
	return nodes++;
}

void Model::resize_loads() {
	load.assign(size_t(nodes) * 6, 0.0);
	fixed.assign(size_t(nodes) * 6, 0);
}

namespace {

using Mat6 = Eigen::Matrix<double, 6, 6>;
using Vec6 = Eigen::Matrix<double, 6, 1>;

// Maps the six movements of a node (u, theta) to the movement of a point r away from it plus the rotation:
// [u + theta x r; theta] = [[I, -[r]x], [0, I]] [u; theta].
Mat6 arm(const V3 &r) {
	Mat6 c = Mat6::Identity();
	// -[r]x
	c(0, 4) = r.z;
	c(0, 5) = -r.y;
	c(1, 3) = -r.z;
	c(1, 5) = r.x;
	c(2, 3) = r.y;
	c(2, 4) = -r.x;
	return c;
}

Mat6 frame_rot(const Spring &s) {
	Mat6 t = Mat6::Zero();
	const V3 *ax[3] = {&s.n, &s.t1, &s.t2};
	for (int i = 0; i < 3; i++) {
		for (int j = 0; j < 3; j++) {
			t(i, j) = (*ax[i])[j];
			t(i + 3, j + 3) = (*ax[i])[j];
		}
	}
	return t;
}

Vec6 local_k(const FaceStiffness &k) {
	Vec6 d;
	d << k.kn, k.kt1, k.kt2, k.rn, k.r1, k.r2;
	return d;
}

} // namespace

struct Factor {
	Eigen::SimplicialLDLT<Eigen::SparseMatrix<double>> llt;
	bool analysed = false;
};
Factor *new_factor() { return new Factor(); }
void free_factor(Factor *f) { delete f; }

SolveResult solve(const Model &m, Factor *reuse, bool same_pattern) {
	auto t0 = std::chrono::steady_clock::now();
	SolveResult out;
	const int nd = m.nodes * 6;
	out.dofs = nd;
	if (nd == 0) {
		out.ok = true;
		return out;
	}
	std::vector<Eigen::Triplet<double>> trip;
	trip.reserve(m.springs.size() * 144 + size_t(nd));
	std::vector<double> diag(size_t(nd), 0.0);
	for (const Spring &s : m.springs) {
		Mat6 T = frame_rot(s);
		Vec6 kl = local_k(s.k);
		Mat6 kg = T.transpose() * kl.asDiagonal() * T;
		Mat6 ca = arm(s.at - m.node_pos[size_t(s.a)]);
		if (s.b < 0) {
			Mat6 kaa = ca.transpose() * kg * ca;
			for (int i = 0; i < 6; i++)
				for (int j = 0; j < 6; j++)
					trip.emplace_back(s.a * 6 + i, s.a * 6 + j, kaa(i, j));
			for (int i = 0; i < 6; i++)
				diag[size_t(s.a * 6 + i)] += kaa(i, i);
			continue;
		}
		Mat6 cb = arm(s.at - m.node_pos[size_t(s.b)]);
		Mat6 kaa = ca.transpose() * kg * ca;
		Mat6 kbb = cb.transpose() * kg * cb;
		Mat6 kab = -(ca.transpose() * kg * cb);
		for (int i = 0; i < 6; i++) {
			for (int j = 0; j < 6; j++) {
				trip.emplace_back(s.a * 6 + i, s.a * 6 + j, kaa(i, j));
				trip.emplace_back(s.b * 6 + i, s.b * 6 + j, kbb(i, j));
				trip.emplace_back(s.a * 6 + i, s.b * 6 + j, kab(i, j));
				trip.emplace_back(s.b * 6 + j, s.a * 6 + i, kab(i, j));
			}
			diag[size_t(s.a * 6 + i)] += kaa(i, i);
			diag[size_t(s.b * 6 + i)] += kbb(i, i);
		}
	}
	double dmax = 0;
	for (double d : diag)
		dmax = std::max(dmax, d);
	// A very soft tie to the ground on every degree of freedom: keeps the system positive definite when something
	// is a mechanism, and changes a held structure by a part in a billion.
	const double eps = std::max(dmax * 1e-13, 1e-9);
	const double pen = std::max(dmax, 1.0) * 1e8;
	for (int i = 0; i < nd; i++) {
		double add = eps;
		if (!m.fixed.empty() && m.fixed[size_t(i)])
			add += pen;
		trip.emplace_back(i, i, add);
	}
	Eigen::SparseMatrix<double> K(nd, nd);
	K.setFromTriplets(trip.begin(), trip.end());
	Eigen::VectorXd f(nd);
	for (int i = 0; i < nd; i++)
		f[i] = m.load.empty() ? 0.0 : m.load[size_t(i)];
	Factor local;
	Factor &fac = reuse ? *reuse : local;
	auto &llt = fac.llt;
	if (!same_pattern || !fac.analysed) {
		llt.analyzePattern(K);
		fac.analysed = true;
	}
	llt.factorize(K);
	if (llt.info() != Eigen::Success) {
		out.ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
		return out;
	}
	Eigen::VectorXd u = llt.solve(f);
	if (llt.info() != Eigen::Success) {
		out.ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
		return out;
	}
	out.u.assign(u.data(), u.data() + nd);
	out.force.resize(m.springs.size());
	for (size_t k = 0; k < m.springs.size(); k++) {
		const Spring &s = m.springs[k];
		Mat6 T = frame_rot(s);
		Vec6 da = u.segment<6>(s.a * 6);
		Vec6 e = -(arm(s.at - m.node_pos[size_t(s.a)]) * da);
		if (s.b >= 0)
			e += arm(s.at - m.node_pos[size_t(s.b)]) * u.segment<6>(s.b * 6);
		Vec6 el = T * e;
		FaceForce &ff = out.force[k];
		ff.N = s.k.kn * el[0];
		ff.V1 = s.k.kt1 * el[1];
		ff.V2 = s.k.kt2 * el[2];
		ff.T = s.k.rn * el[3];
		ff.M1 = s.k.r1 * el[4];
		ff.M2 = s.k.r2 * el[5];
		ff.phi1 = el[4];
		ff.phi2 = el[5];
		ff.dn = el[0];
	}
	out.ok = true;
	out.ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
	return out;
}

// ---------------------------------------------------------------------------------------------------------------

namespace {

V3 unit(int axis, double sign = 1.0) {
	V3 v;
	v[axis] = sign;
	return v;
}

// The two axes lying in a face whose normal is along `axis`, in a fixed order.
void face_axes(int axis, int &a1, int &a2) {
	a1 = (axis + 1) % 3;
	a2 = (axis + 2) % 3;
}

} // namespace

void FrameCore::set_pieces(const std::vector<Piece> &p) {
	pieces = p;
	cut.assign(p.size(), Cut());
	for (size_t i = 0; i < p.size(); i++) {
		const V3 &s = p[i].size;
		int ax = 0;
		for (int k = 1; k < 3; k++)
			if (s[k] > s[ax])
				ax = k;
		double thick = 0;
		for (int k = 0; k < 3; k++)
			if (k != ax)
				thick = std::max(thick, s[k]);
		if (s[ax] >= slender_min && s[ax] >= slender_ratio * thick) {
			int n = int(std::lround(s[ax] / segment));
			cut[i].axis = ax;
			cut[i].segs = std::clamp(n, 3, max_segments);
		}
	}
	reset_state();
}

void FrameCore::face_geometry(Contact &c) const {
	const Piece &a = pieces[size_t(c.a)];
	const Piece &b = pieces[size_t(c.b)];
	V3 lo, hi, ext;
	for (int k = 0; k < 3; k++) {
		lo[k] = std::max(a.pos[k] - a.size[k] / 2, b.pos[k] - b.size[k] / 2);
		hi[k] = std::min(a.pos[k] + a.size[k] / 2, b.pos[k] + b.size[k] / 2);
		ext[k] = hi[k] - lo[k];
	}
	int ax = 0;
	for (int k = 1; k < 3; k++)
		if (ext[k] < ext[ax])
			ax = k;
	c.axis = ax;
	c.at = (lo + hi) * 0.5;
	int a1, a2;
	face_axes(ax, a1, a2);
	c.w1 = std::max(ext[a1], 0.02);
	c.w2 = std::max(ext[a2], 0.02);
	c.vertical = ax == 1;
	// Two boxes that only touch along a thin strip (a board's edge against a stud, two cladding sheets at a corner)
	// are not joined by that strip the way a member's end is joined to what it frames into: the face is a small part
	// of both their cross-sections there. It shares stiffness in proportion, so it carries little.
	double sec_a = a.size[a1] * a.size[a2], sec_b = b.size[a1] * b.size[a2];
	double share = c.w1 * c.w2 / std::max(std::min(sec_a, sec_b), 1e-9);
	if (share < 0.2)
		c.weak *= std::clamp(share / 0.2, 0.05, 1.0);
}

void FrameCore::set_contacts(const std::vector<Contact> &c) {
	cons = c;
	piece_cons.clear();
	con_of.clear();
	for (size_t k = 0; k < cons.size(); k++) {
		face_geometry(cons[k]);
		con_of[key(cons[k].a, cons[k].b)] = int(k);
	}
	reset_state();
}

void FrameCore::reset_state() {
	hinge_rot.assign(cons.size(), -1.0);
	con_cracked.assign(cons.size(), 0);
	con_state.assign(cons.size(), 0);
	con_rock.assign(cons.size(), 1.0f);
	inner_hinge.clear();
	inner_crack.clear();
	hinges_formed = 0;
}

bool FrameCore::unilateral(const Contact &c) const {
	const JointType &jt = jtypes[size_t(c.type)];
	if (jt.uni)
		return true;
	if (jt.tension >= 0)
		return false;
	const Material &ma = mats[size_t(pieces[size_t(c.a)].mat)], &mb = mats[size_t(pieces[size_t(c.b)].mat)];
	return std::min(ma.tension, mb.tension) < uni_tension;
}

FaceStiffness FrameCore::face_stiffness(double A, double w_t1, double w_t2, double Ea, double Ga, double ha,
		double Eb, double Gb, double hb) const {
	// Springs in series from each body's centre to the face: per square metre, kn = 1 / (ha / Ea + hb / Eb).
	double kn = 1.0 / (ha / Ea + hb / Eb);
	double ks = 1.0 / (ha / Ga + hb / Gb);
	FaceStiffness k;
	k.kn = kn * A;
	k.kt1 = k.kt2 = ks * A * 5.0 / 6.0;
	// Bending about t1 turns the face so its strain grows along t2: I = w1 * w2^3 / 12, and the other way about t2.
	k.r1 = kn * w_t1 * w_t2 * w_t2 * w_t2 / 12.0;
	k.r2 = kn * w_t2 * w_t1 * w_t1 * w_t1 / 12.0;
	double big = std::max(w_t1, w_t2), small = std::min(w_t1, w_t2);
	double J = (1.0 / 3.0) * (1.0 - 0.63 * small / big) * big * small * small * small;
	k.rn = ks * J;
	return k;
}

namespace {

struct Side {
	double crush = 0, bend = 0, shear = 0, tension = 0, hinge = 0;
	double util() const { return std::max({crush, bend, shear, tension, hinge}); }
};

} // namespace

bool FrameCore::solve_pieces(const std::vector<uint8_t> &active, const std::vector<double> &loads,
		const std::vector<float> &damage, const std::vector<int64_t> &torn_keys, const std::vector<int32_t> &rank) {
	auto t0 = std::chrono::steady_clock::now();
	const size_t np = pieces.size();
	result.assign(np, PieceResult());
	broken.clear();
	contact_util.assign(cons.size(), -1.0f);
	contact_force.assign(cons.size(), FaceForce());
	last_rounds = 0;
	last_dofs = 0;
	punched = 0;
	buckled = 0;

	std::vector<uint8_t> torn(cons.size(), 0);
	for (int64_t k : torn_keys) {
		auto it = con_of.find(k);
		if (it != con_of.end())
			torn[size_t(it->second)] = 1;
	}
	auto strength = [&](int i) {
		return damage.size() > size_t(i) ? std::max(0.05, 1.0 - damage_weakens * damage[size_t(i)]) : 1.0;
	};
	auto in = [&](int i) { return size_t(i) < active.size() && active[size_t(i)]; };

	// Nodes: one per piece, or a chain along a slender piece's long axis.
	std::vector<int> first(np, -1);
	Model m;
	for (size_t i = 0; i < np; i++) {
		if (!in(int(i)))
			continue;
		const Piece &p = pieces[i];
		first[i] = m.nodes;
		const Cut &c = cut[i];
		if (c.axis < 0) {
			m.add_node(p.pos);
			continue;
		}
		double L = p.size[c.axis];
		for (int s = 0; s < c.segs; s++) {
			V3 q = p.pos;
			q[c.axis] = p.pos[c.axis] - L / 2 + (s + 0.5) * L / c.segs;
			m.add_node(q);
		}
	}
	if (m.nodes == 0) {
		last_ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
		return true;
	}
	auto node_near = [&](int i, const V3 &f) {
		const Cut &c = cut[size_t(i)];
		if (c.axis < 0)
			return first[size_t(i)];
		const Piece &p = pieces[size_t(i)];
		double L = p.size[c.axis];
		int s = int(std::floor((f[c.axis] - (p.pos[c.axis] - L / 2)) / (L / c.segs)));
		return first[size_t(i)] + std::clamp(s, 0, c.segs - 1);
	};

	// What each spring is, so its forces can be read back.
	enum Kind { CONTACT, INNER, GROUND };
	struct Tag {
		Kind kind;
		int index;    // contact index, or piece for INNER and GROUND
		int face;     // INNER: the face between segment face and face + 1
		double w1, w2;   // face extents along t1 and t2
	};

	// The pattern stays the same from round to round (only stiffnesses change), so the ordering is worked out once.
	struct FactorHolder {
		Factor *f = new_factor();
		~FactorHolder() { free_factor(f); }
	} holder;
	for (int round = 0; round < std::max(1, hinge_rounds); round++) {
		last_rounds = round + 1;
		m.springs.clear();
		std::vector<Tag> tags;
		auto mat_of = [&](int i) -> const Material & { return mats[size_t(pieces[size_t(i)].mat)]; };
		// Inside slender pieces: the segments' cross-sections.
		for (size_t i = 0; i < np; i++) {
			if (first[i] < 0 || cut[i].axis < 0)
				continue;
			const Piece &p = pieces[i];
			const Cut &c = cut[i];
			const Material &mt = mat_of(int(i));
			double h = p.size[c.axis] / c.segs / 2;
			int a1, a2;
			face_axes(c.axis, a1, a2);
			double E = mt.E * strength(int(i));
			double G = mt.G * strength(int(i));
			for (int s = 0; s + 1 < c.segs; s++) {
				Spring sp;
				sp.a = first[i] + s;
				sp.b = first[i] + s + 1;
				sp.at = m.node_pos[size_t(sp.a)];
				sp.at[c.axis] += h;
				sp.n = unit(c.axis);
				sp.t1 = unit(a1);
				sp.t2 = unit(a2);
				sp.k = face_stiffness(p.size[a1] * p.size[a2], p.size[a1], p.size[a2], E, G, h, E, G, h);
				int64_t hk = int64_t(i) * 64 + s;
				auto hit = inner_hinge.find(hk);
				if (hit != inner_hinge.end()) {
					sp.k.r1 *= hinge_stiffness;
					sp.k.r2 *= hinge_stiffness;
				} else if (inner_crack.count(hk)) {
					sp.k.r1 *= crack_stiffness;
					sp.k.r2 *= crack_stiffness;
				}
				m.springs.push_back(sp);
				tags.push_back({INNER, int(i), s, p.size[a1], p.size[a2]});
			}
		}
		// Contacts between pieces.
		for (size_t k = 0; k < cons.size(); k++) {
			const Contact &c = cons[k];
			if (torn[k] || !in(c.a) || !in(c.b))
				continue;
			int pa = node_near(c.a, c.at), pb = node_near(c.b, c.at);
			V3 xa = m.node_pos[size_t(pa)], xb = m.node_pos[size_t(pb)];
			double d = xb[c.axis] - xa[c.axis];
			if (std::abs(d) < 1e-6)
				d = pieces[size_t(c.b)].pos[c.axis] - pieces[size_t(c.a)].pos[c.axis];
			double sg = d >= 0 ? 1.0 : -1.0;
			int a1, a2;
			face_axes(c.axis, a1, a2);
			Spring sp;
			sp.a = pa;
			sp.b = pb;
			sp.at = c.at;
			sp.n = unit(c.axis, sg);
			sp.t1 = unit(a1);
			sp.t2 = unit(a2);
			double ha = std::max(std::abs(c.at[c.axis] - xa[c.axis]), 0.02);
			double hb = std::max(std::abs(xb[c.axis] - c.at[c.axis]), 0.02);
			// A small face on a big body (a beam framing into the side of a thick column or wall): the force spreads
			// out into the body within about the face's own width, so the body gives only over that depth, not all
			// the way to its centre.
			double Af = c.w1 * c.w2;
			const Piece &pa_ = pieces[size_t(c.a)], &pb_ = pieces[size_t(c.b)];
			if (pa_.size[a1] * pa_.size[a2] > 2.0 * Af)
				ha = std::min(ha, std::max(std::sqrt(Af), 0.05));
			if (pb_.size[a1] * pb_.size[a2] > 2.0 * Af)
				hb = std::min(hb, std::max(std::sqrt(Af), 0.05));
			const Material &ma = mat_of(c.a), &mb = mat_of(c.b);
			double sa = strength(c.a), sb = strength(c.b);
			sp.k = face_stiffness(c.w1 * c.w2, c.w1, c.w2, ma.E * sa, ma.G * sa, ha, mb.E * sb, mb.G * sb, hb);
			const JointType &jt = jtypes[size_t(c.type)];
			double rot = jt.rot;
			if (hinge_rot[k] >= 0)
				rot *= hinge_stiffness;
			else if (con_cracked[k])
				rot *= crack_stiffness;
			sp.k.r1 *= rot;
			sp.k.r2 *= rot;
			sp.k.rn *= std::max(jt.rot, 0.05);
			if (con_state[k] == 1) {
				// Open: a gap. A whisper of stiffness keeps the system whole; it carries next to nothing. A side face
				// that has opened (a beam end drawn a little out of its pocket in the wall, a head joint cracked)
				// still passes weight down by bearing on the pocket's floor: it keeps its sliding stiffness.
				const double g = 1e-7;
				sp.k.kn *= g;
				if (c.vertical) {
					sp.k.kt1 *= g;
					sp.k.kt2 *= g;
				}
				sp.k.r1 *= g;
				sp.k.r2 *= g;
				sp.k.rn *= g;
			} else if (con_rock[k] < 1.0f) {
				sp.k.r1 *= con_rock[k];
				sp.k.r2 *= con_rock[k];
			}
			if (c.weak != 1.0) {
				sp.k.kn *= c.weak;
				sp.k.kt1 *= c.weak;
				sp.k.kt2 *= c.weak;
				sp.k.r1 *= c.weak;
				sp.k.r2 *= c.weak;
				sp.k.rn *= c.weak;
			}
			m.springs.push_back(sp);
			tags.push_back({CONTACT, int(k), 0, c.w1, c.w2});
		}
		// Pieces on the ground: their bottom face pressed on (or bolted to) the ground.
		for (size_t i = 0; i < np; i++) {
			if (first[i] < 0 || !pieces[i].grounded)
				continue;
			const Piece &p = pieces[i];
			const Cut &c = cut[i];
			const Material &mt = mat_of(int(i));
			double E = mt.E * strength(int(i));
			double G = mt.G * strength(int(i));
			double bottom = p.pos.y - p.size.y / 2;
			int segs = (c.axis < 0 || c.axis == 1) ? 1 : c.segs;
			for (int s = 0; s < segs; s++) {
				int node = (c.axis == 1) ? first[i] : first[i] + s;
				V3 x = m.node_pos[size_t(node)];
				double wx = p.size.x, wz = p.size.z;
				if (c.axis == 0)
					wx /= segs;
				if (c.axis == 2)
					wz /= segs;
				Spring sp;
				sp.a = node;
				sp.b = -1;
				sp.at = V3(x.x, bottom, x.z);
				sp.n = unit(1, -1.0);   // from the piece towards the ground
				sp.t1 = unit(2);
				sp.t2 = unit(0);
				double ha = std::max(x.y - bottom, 0.02);
				sp.k = face_stiffness(wx * wz, wz, wx, E, G, ha, ground_E, ground_E * 0.4, ground_depth);
				m.springs.push_back(sp);
				tags.push_back({GROUND, int(i), s, wz, wx});
			}
		}
		// Loads: each piece's weight spread over its nodes.
		m.resize_loads();
		for (size_t i = 0; i < np; i++) {
			if (first[i] < 0 || i >= loads.size())
				continue;
			int segs = cut[i].axis < 0 ? 1 : cut[i].segs;
			for (int s = 0; s < segs; s++)
				m.load[size_t(first[i] + s) * 6 + 1] -= loads[i] / segs;
		}

		SolveResult r = solve(m, holder.f, round > 0);
		last_dofs = r.dofs;
		if (!r.ok) {
			last_ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
			return false;
		}

		// Read every face back and weigh it against what holds it.
		result.assign(np, PieceResult());
		broken.clear();
		bool changed = false;
		punched = 0;
		buckled = 0;
		std::vector<double> best_comp(np, 0.0);
		std::vector<double> best_hold(np, -1.0);
		// For the beam-column check: the largest push through each piece's top or bottom faces (tonnes) and the
		// largest bending moment there (tonne-metres).
		const bool buckling = buck_ncr.size() >= np;
		std::vector<double> bc_p(buckling ? np : 0, 0.0), bc_m(buckling ? np : 0, 0.0);
		auto end_force = [&](int i, const FaceForce &f) {
			if (!buckling || size_t(i) >= np || buck_ncr[size_t(i)] <= 0.0f)
				return;
			bc_p[size_t(i)] = std::max(bc_p[size_t(i)], -f.N);
			bc_m[size_t(i)] = std::max(bc_m[size_t(i)], std::hypot(f.M1, f.M2));
		};
		const bool ranked = rank.size() >= np;
		auto apply = [&](int i, const Side &s, const V3 &at) {
			PieceResult &pr = result[size_t(i)];
			pr.crush = std::max(pr.crush, float(s.crush));
			pr.bend = std::max(pr.bend, float(s.bend));
			pr.shear = std::max(pr.shear, float(s.shear));
			pr.tension = std::max(pr.tension, float(s.tension));
			double u = s.util();
			if (u > pr.util) {
				pr.util = float(u);
				pr.fx = float(at.x);
				pr.fy = float(at.y);
				pr.fz = float(at.z);
			}
		};
		// One side of a face: piece i's own material against the forces through it.
		auto weigh = [&](int i, const FaceForce &f, double w1, double w2, const JointType *jt, bool hinged,
							 double hinge_phi, bool horiz) {
			const Material &mt = mat_of(i);
			double st = strength(i);
			double A = w1 * w2;
			double S1 = w1 * w2 * w2 / 6.0, S2 = w2 * w1 * w1 / 6.0;
			double big = std::max(w1, w2), small = std::min(w1, w2);
			double tau_t = std::abs(f.T) / std::max(0.21 * big * small * small, 1e-9);
			// Twist adds a shear stress of its own around the face; the two add as vectors at the worst point.
			double V = std::hypot(std::hypot(f.V1, f.V2), 0.5 * tau_t * A);
			double sb = std::abs(f.M1) / S1 + std::abs(f.M2) / S2;
			Side s;
			// Pressed across a top or bottom face, timber lying flat is pressed across its grain (crush_k).
			double ck = horiz ? pieces[size_t(i)].crush_k : 1.0;
			s.crush = std::max(-f.N, 0.0) / (mt.crush * A * st * ck);
			s.shear = V / (mt.shear * A * st);
			bool pin = jt && jt->moment <= 0.0;
			const Piece &pc = pieces[size_t(i)];
			s.bend = pin ? 0.0 : sb / (mt.bend * pc.bend_k * st);
			if (!jt || jt->tension < 0)
				s.tension = std::max(f.N, 0.0) / (std::max(mt.tension * pc.tension_k, 1e-6) * A * st);
			if (hinged) {
				s.bend = std::min(s.bend, 1.0);
				s.hinge = hinge_phi / hinge_limit;
			}
			return s;
		};
		for (size_t t = 0; t < tags.size(); t++) {
			const Tag &tg = tags[t];
			const Spring &sp = m.springs[t];
			const FaceForce &f = r.force[t];
			double phi = std::hypot(f.phi1, f.phi2);
			if (tg.kind == INNER) {
				int i = tg.index;
				int64_t hk = int64_t(i) * 64 + tg.face;
				bool hinged = inner_hinge.count(hk) > 0;
				bool horiz = cut[size_t(i)].axis == 1;
				Side s = weigh(i, f, tg.w1, tg.w2, nullptr, hinged, phi, horiz);
				if (horiz)
					end_force(i, f);
				const Material &mt = mat_of(i);
				if (!hinged && mt.ductile && s.bend > 1.0) {
					inner_hinge[hk] = phi;
					hinges_formed++;
					changed = true;
				} else if (!hinged && mt.cracks && !inner_crack.count(hk) && s.bend > crack_at) {
					inner_crack[hk] = 1;
					changed = true;
				}
				apply(i, s, sp.at);
				if (hinged)
					result[size_t(i)].hinge = 1;
				if (inner_crack.count(hk))
					result[size_t(i)].cracked = 1;
				continue;
			}
			if (tg.kind == GROUND) {
				int i = tg.index;
				const Piece &p = pieces[size_t(i)];
				Side s = weigh(i, f, tg.w1, tg.w2, nullptr, false, 0, true);
				end_force(i, f);
				// The ground holds no pull on what only stands on it; a bolted footing it does.
				if (!p.tied)
					s.tension = 0;
				s.bend = p.tied ? s.bend : 0.0;
				apply(i, s, sp.at);
				double comp = std::max(-f.N, 0.0);
				result[size_t(i)].load = std::max(result[size_t(i)].load, float(comp));
				if (comp > best_comp[size_t(i)]) {
					best_comp[size_t(i)] = comp;
					result[size_t(i)].holder = -1;
				}
				continue;
			}
			int k = tg.index;
			const Contact &c = cons[size_t(k)];
			const JointType &jt = jtypes[size_t(c.type)];
			contact_force[size_t(k)] = f;
			const Material &ma = mat_of(c.a), &mb = mat_of(c.b);
			double st = std::min(strength(c.a), strength(c.b));
			double A = c.w1 * c.w2;
			double S1 = c.w1 * c.w2 * c.w2 / 6.0, S2 = c.w2 * c.w1 * c.w1 / 6.0;
			bool uni = unilateral(c);
			bool hinged = hinge_rot[size_t(k)] >= 0;
			Side sa, sb;
			if (uni) {
				// A face that only presses: it opens where it would pull, and rocks on its edge once the weight on
				// it no longer reaches past the bending (the push stays inside the face only so far).
				double tcap = (jt.tension >= 0 ? jt.tension
										  : std::min(ma.tension * pieces[size_t(c.a)].tension_k, mb.tension * pieces[size_t(c.b)].tension_k)) * st;
				uint8_t &state = con_state[size_t(k)];
				if (state == 1) {
					if (f.dn < -1e-7) {
						state = 0;
						changed = true;
					}
					contact_util[size_t(k)] = 0;
					if (c.vertical)
						continue;
					// An opened side face still passes its weight by bearing: its shear counts, nothing else.
					sa = weigh(c.a, f, c.w1, c.w2, &jt, false, 0, c.vertical);
					sb = weigh(c.b, f, c.w1, c.w2, &jt, false, 0, c.vertical);
					sa.shear = sb.shear = std::min(sa.shear, sb.shear);
					sa.crush = sb.crush = sa.bend = sb.bend = sa.tension = sb.tension = 0;
					apply(c.a, sa, c.at);
					apply(c.b, sb, c.at);
					contact_util[size_t(k)] = float(sa.shear);
					continue;
				}
				if (f.N > tcap * A + 0.05) {
					state = 1;
					changed = true;
					contact_util[size_t(k)] = 0;
					continue;
				}
				double comp = std::max(-f.N, 0.0);
				double cap1 = comp * c.w2 / 2 * 0.85 + tcap * S1;
				double cap2 = comp * c.w1 / 2 * 0.85 + tcap * S2;
				float &rock = con_rock[size_t(k)];
				{
					// How much of its bending stiffness the face can keep so the moment through it is what it holds:
					// scaled down while it is over, given back (in steps) once well inside.
					double use = std::max(std::abs(f.M1) / std::max(cap1, 1e-9), std::abs(f.M2) / std::max(cap2, 1e-9));
					float was = rock;
					if (use > 1.0)
						rock = float(std::max(double(rock) / use * 0.98, 1e-4));
					else if (use < 0.6 && rock < 1.0f)
						rock = std::min(1.0f, rock * float(std::min(0.8 / std::max(use, 1e-3), 4.0)));
					if (std::abs(rock - was) > 0.1f * was)
						changed = true;
				}
				bool rocking = rock < 0.999f;
				sa = weigh(c.a, f, c.w1, c.w2, &jt, false, 0, c.vertical);
				sb = weigh(c.b, f, c.w1, c.w2, &jt, false, 0, c.vertical);
				// Bending on a pressed face only cracks it where it pulls: the bending stress beyond the press.
				double net = std::max(std::abs(f.M1) / S1 + std::abs(f.M2) / S2 - comp / A, 0.0);
				// Pressed together, a bed or head joint also holds by friction (Coulomb: the bond plus 0.6 of the push).
				double fric = 0.6 * comp;
				sa.shear = sa.shear * (ma.shear * A * strength(c.a)) / (ma.shear * A * strength(c.a) + fric);
				sb.shear = sb.shear * (mb.shear * A * strength(c.b)) / (mb.shear * A * strength(c.b) + fric);
				sa.bend = rocking ? 0.0 : net / (ma.bend * pieces[size_t(c.a)].bend_k * strength(c.a));
				sb.bend = rocking ? 0.0 : net / (mb.bend * pieces[size_t(c.b)].bend_k * strength(c.b));
				sa.tension = sb.tension = 0;
			} else {
				bool ya_d = ma.ductile, yb_d = mb.ductile;
				sa = weigh(c.a, f, c.w1, c.w2, &jt, hinged && ya_d, phi, c.vertical);
				sb = weigh(c.b, f, c.w1, c.w2, &jt, hinged && yb_d, phi, c.vertical);
				// A moment connection between members that yield forms a plastic hinge where one yields.
				if (!hinged && jt.moment >= 1.0) {
					bool ya = ya_d && sa.bend > 1.0, yb = yb_d && sb.bend > 1.0;
					if (ya || yb) {
						hinge_rot[size_t(k)] = phi;
						hinges_formed++;
						changed = true;
					} else if (!con_cracked[size_t(k)] && ((ma.cracks && sa.bend > crack_at) || (mb.cracks && sb.bend > crack_at))) {
						con_cracked[size_t(k)] = 1;
						changed = true;
					}
				}
			}
			// A member framing into the side of another passes its weight into it by bearing in a pocket or on a seat
			// cut into it, not by shearing the softer one's face: across a side face the stronger material's shear
			// strength holds (the connection's own limit, below, still applies).
			if (!c.vertical)
				sa.shear = sb.shear = std::min(sa.shear, sb.shear);
			// The connection itself lets go: it slips, its bolts shear, it pulls apart, or its tab tears.
			double V = std::hypot(f.V1, f.V2);
			double sbend = std::abs(f.M1) / S1 + std::abs(f.M2) / S2;
			// How strongly the two are tied into the building scales what the connection holds (StructureSolver._tie).
			double tie = std::min(pieces[size_t(c.a)].tie, pieces[size_t(c.b)].tie);
			double jm = std::min(jt.moment * tie, 1.0);
			bool lets_go = false;
			if (jt.shear >= 0 && V > jt.shear * tie * A * st)
				lets_go = true;
			if (!uni && jt.tension >= 0 && f.N > jt.tension * tie * A * st + 0.05)
				lets_go = true;
			if (!uni && jm > 0 && jm < 1 && sbend > jm * std::min(ma.bend, mb.bend) * st)
				lets_go = true;
			if (c.vertical) {
				end_force(c.a, f);
				end_force(c.b, f);
			}
			if (lets_go) {
				broken.push_back({c.a, c.b, c.type});
				if (getenv("BCF_DEBUG"))
					fprintf(stderr, "lets go %d-%d type %d N %.3f V %.3f M %.3f %.3f A %.3f w %.2f %.2f axis %d\n", c.a, c.b, c.type,
							f.N, V, f.M1, f.M2, A, c.w1, c.w2, c.axis);
			}
			if (getenv("BCF_DEBUG") && std::max(sa.util(), sb.util()) > 1.0)
				fprintf(stderr, "over %d-%d type %d uni %d vert %d rock %.3f N %.2f V %.2f T %.3f M %.3f %.3f w %.2f %.2f | a c%.2f b%.2f s%.2f t%.2f | b c%.2f b%.2f s%.2f t%.2f\n",
						c.a, c.b, c.type, int(uni), int(c.vertical), con_rock[size_t(k)], f.N, V, f.T, f.M1, f.M2, c.w1, c.w2,
						sa.crush, sa.bend, sa.shear, sa.tension, sb.crush, sb.bend, sb.shear, sb.tension);
			apply(c.a, sa, c.at);
			apply(c.b, sb, c.at);
			if (hinged) {
				result[size_t(c.a)].hinge = 1;
				result[size_t(c.b)].hinge = 1;
			}
			if (con_cracked[size_t(k)]) {
				result[size_t(c.a)].cracked = 1;
				result[size_t(c.b)].cracked = 1;
			}
			contact_util[size_t(k)] = float(std::max(sa.util(), sb.util()));
			// Who holds whom: the piece pressing down onto another across a face hands it its weight there. The
			// face's own frame says which way the press goes.
			double comp = std::max(-f.N, 0.0);
			double down_shear = 0;
			int upper = -1, lower = -1;
			if (c.vertical) {
				bool b_above = sp.n.y > 0;
				upper = b_above ? c.b : c.a;
				lower = b_above ? c.a : c.b;
			} else {
				// A side face: the vertical shear passes the weight across it. V along y is V1 or V2.
				int a1, a2;
				face_axes(c.axis, a1, a2);
				double vy = a1 == 1 ? f.V1 : (a2 == 1 ? f.V2 : 0.0);
				down_shear = std::abs(vy);
				// Shear on the face from b's side pushing b down (vy < 0 on b) means a holds b.
				upper = vy < 0 ? c.b : c.a;
				lower = vy < 0 ? c.a : c.b;
				comp = down_shear;
			}
			if (upper >= 0) {
				result[size_t(upper)].load = std::max(result[size_t(upper)].load, float(comp));
				result[size_t(lower)].load = std::max(result[size_t(lower)].load, float(comp));
				if (ranked) {
					// The way down follows the reach search's order, so it always ends at the ground.
					int32_t ra = rank[size_t(c.a)], rb = rank[size_t(c.b)];
					if (ra != rb) {
						int hi = ra > rb ? c.a : c.b, lo = ra > rb ? c.b : c.a;
						double mag = std::max(comp, std::max(-f.N, 0.0));
						if (mag > best_hold[size_t(hi)]) {
							best_hold[size_t(hi)] = mag;
							result[size_t(hi)].holder = lo;
						}
					}
				} else if (comp > best_comp[size_t(upper)]) {
					best_comp[size_t(upper)] = comp;
					result[size_t(upper)].holder = lower;
				}
			}
		}

		// Where each piece moved, and how far it bows.
		for (size_t i = 0; i < np; i++) {
			if (first[i] < 0)
				continue;
			int segs = cut[i].axis < 0 ? 1 : cut[i].segs;
			PieceResult &pr = result[i];
			double far = -1;
			for (int s = 0; s < segs; s++) {
				const double *u = &r.u[size_t(first[i] + s) * 6];
				double d = std::sqrt(u[0] * u[0] + u[1] * u[1] + u[2] * u[2]);
				if (d > far) {
					far = d;
					pr.dx = float(u[0]);
					pr.dy = float(u[1]);
					pr.dz = float(u[2]);
				}
			}
			// A piece that moves metres under its own weight is not held: it turns freely on a pin or hangs on a
			// face that holds nothing. It fails like anything with no way down.
			if (far > 0.75) {
				pr.util = std::max(pr.util, 2.0f);
				pr.fx = float(pieces[i].pos.x);
				pr.fy = float(pieces[i].pos.y);
				pr.fz = float(pieces[i].pos.z);
			}
			if (segs > 1) {
				double ends = (r.u[size_t(first[i]) * 6 + 1] + r.u[size_t(first[i] + segs - 1) * 6 + 1]) / 2;
				for (int s = 1; s + 1 < segs; s++)
					pr.sag = std::max(pr.sag, float(ends - r.u[size_t(first[i] + s) * 6 + 1]));
			}
		}
		// A slab on a column's head punches through round it: a cone of concrete tears out of the slab and the slab
		// drops off the column (its bars alone can't hold it up), however strong the column is. What passes through
		// the ring round the head is the push on the column's head less what comes straight down onto the slab over
		// the head (a column standing on the slab above passes its load through the slab's middle, not the ring).
		if (punch_cap.size() >= cons.size()) {
			if (piece_cons.size() != np) {
				piece_cons.assign(np, {});
				for (size_t k2 = 0; k2 < cons.size(); k2++) {
					piece_cons[size_t(cons[k2].a)].push_back(int(k2));
					piece_cons[size_t(cons[k2].b)].push_back(int(k2));
				}
			}
			for (size_t k = 0; k < cons.size(); k++) {
				const Contact &c = cons[k];
				if (punch_cap[k] <= 0.0f || torn[k] || !c.vertical || !in(c.a) || !in(c.b))
					continue;
				bool b_up = pieces[size_t(c.b)].pos.y > pieces[size_t(c.a)].pos.y;
				int col = b_up ? c.a : c.b, slab = b_up ? c.b : c.a;
				const Piece &pc = pieces[size_t(col)];
				double through = std::max(-contact_force[k].N, 0.0);
				for (int k2 : piece_cons[size_t(slab)]) {
					const Contact &c2 = cons[size_t(k2)];
					if (size_t(k2) == k || torn[size_t(k2)] || !c2.vertical)
						continue;
					int other = c2.a == slab ? c2.b : c2.a;
					if (!in(other) || pieces[size_t(other)].pos.y < pieces[size_t(slab)].pos.y)
						continue;
					if (std::abs(c2.at.x - pc.pos.x) > pc.size.x / 2 + 0.05 || std::abs(c2.at.z - pc.pos.z) > pc.size.z / 2 + 0.05)
						continue;
					through -= std::max(-contact_force[size_t(k2)].N, 0.0);
				}
				double cap = punch_cap[k] * strength(slab);
				if (through > cap) {
					broken.push_back({c.a, c.b, c.type});
					punched++;
					if (getenv("BCF_DEBUG"))
						fprintf(stderr, "punches %d-%d through %.2f cap %.2f\n", c.a, c.b, through, cap);
				}
			}
		}
		// Columns and walls that can buckle: the beam-column check. The push P through it against what it holds
		// pressed once buckling is allowed for (chi), plus the bending its lean adds: P times how far its top has moved
		// sideways from its foot (the P-delta moment), and the end moments the frame already found, both made larger
		// by 1 / (1 - P / Ncr) as P nears the load at which it buckles outright (the amplification design codes use).
		// The first-order end moments are checked on their own at each face already, so only what buckling adds to
		// them counts here. Past Ncr it has buckled whatever else holds.
		if (buckling) {
			for (size_t i = 0; i < np; i++) {
				if (first[i] < 0 || buck_ncr[i] <= 0.0f || bc_p[i] <= 0.0)
					continue;
				const Piece &p = pieces[i];
				const Material &mt = mat_of(int(i));
				double st = strength(int(i));
				double P = bc_p[i];
				double big = std::max(p.size.x, p.size.z), small = std::min(p.size.x, p.size.z);
				double pc = mt.crush * p.size.x * p.size.z * st * p.crush_k;
				double mc = mt.bend * p.bend_k * st * big * small * small / 6.0;
				double chi = std::clamp(double(buck_chi.size() > i ? buck_chi[i] : 1.0f), 0.02, 1.0);
				double ncr = double(buck_ncr[i]) * st;
				// How far it leans: its top against its foot if it is cut into a chain along its height, else its own
				// tilt over its height.
				double drift;
				int segs = cut[i].axis < 0 ? 1 : cut[i].segs;
				if (cut[i].axis == 1 && segs > 1) {
					const double *u0 = &r.u[size_t(first[i]) * 6];
					const double *u1 = &r.u[size_t(first[i] + segs - 1) * 6];
					drift = std::hypot(u1[0] - u0[0], u1[2] - u0[2]) * double(segs) / double(segs - 1);
				} else {
					const double *u = &r.u[size_t(first[i]) * 6];
					drift = std::hypot(u[3], u[5]) * p.size.y;
				}
				double amp = 1.0 / std::max(1.0 - P / std::max(ncr, 1e-9), 0.04);
				double u = P / (chi * std::max(pc, 1e-9)) + (P * drift * amp + bc_m[i] * (amp - 1.0)) / std::max(mc, 1e-9);
				bool gone = P >= ncr;
				if (gone)
					u = std::max(u, 2.0);
				PieceResult &pr = result[i];
				pr.buckle = float(u);
				if (u > 1.0) {
					pr.buckled = 1;
					buckled++;
				}
				if (u > pr.util) {
					pr.util = float(u);
					// It kinks halfway up, where a buckled column bows furthest.
					pr.fx = float(p.pos.x);
					pr.fy = float(p.pos.y);
					pr.fz = float(p.pos.z);
				}
			}
		}
		// Bowing between supports: how much further down a whole piece went than what holds it, where it is held.
		// (Slender pieces already know how they bow along their own length.)
		auto down = [&](int node) { return -r.u[size_t(node) * 6 + 1]; };
		for (size_t k = 0; k < cons.size(); k++) {
			const Contact &c = cons[k];
			if (torn[k] || first[size_t(c.a)] < 0 || first[size_t(c.b)] < 0)
				continue;
			double at_a = down(node_near(c.a, c.at)), at_b = down(node_near(c.b, c.at));
			bool b_above = pieces[size_t(c.b)].pos.y > pieces[size_t(c.a)].pos.y;
			// Against what holds it: the lower side of a resting face; either side of a side face.
			if (cut[size_t(c.a)].axis < 0 && (!c.vertical || !b_above))
				result[size_t(c.a)].sag = std::max(result[size_t(c.a)].sag, float(down(first[size_t(c.a)]) - at_b));
			if (cut[size_t(c.b)].axis < 0 && (!c.vertical || b_above))
				result[size_t(c.b)].sag = std::max(result[size_t(c.b)].sag, float(down(first[size_t(c.b)]) - at_a));
		}
		for (auto &pr : result)
			pr.sag = std::max(pr.sag, 0.0f);
		if (getenv("BCF_DEBUG")) {
			int open = 0, rock = 0;
			for (size_t k = 0; k < cons.size(); k++) {
				open += con_state[k] == 1;
				rock += con_rock[k] < 0.999f;
			}
			fprintf(stderr, "round %d: %d nodes, open %d rock %d hinges %d changed %d (%.1f ms)\n", round, m.nodes, open, rock,
					hinges_formed, int(changed), r.ms);
		}
		if (!changed)
			break;
	}
	last_ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
	return true;
}

} // namespace bcframe
