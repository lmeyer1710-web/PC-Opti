// Checks the frame solver against textbook hand calculations, without Godot.
//   g++ -O2 -std=c++17 -I/usr/include/eigen3 -Isrc tests/test_core.cpp src/frame_core.cpp -o test_core && ./test_core
#include "frame_core.hpp"

#include <cmath>
#include <cstdio>
#include <vector>

using namespace bcframe;

static int failures = 0;

static void check(const char *what, double got, double want, double tol) {
	double err = std::abs(got - want) / std::max(std::abs(want), 1e-12);
	bool ok = err <= tol;
	std::printf("%s %-52s got %.6g want %.6g (%.2f%%)\n", ok ? "PASS" : "FAIL", what, got, want, err * 100);
	if (!ok)
		failures++;
}

// A straight beam along x of n segments (n + 1 nodes, one every L / n), each joined to the next by a face with the
// section b x h. Returns the model; the caller fixes and loads it.
static Model beam(int n, double L, double b, double h, double E, double G) {
	Model m;
	for (int i = 0; i <= n; i++)
		m.add_node(V3(L * i / n, 0, 0));
	m.resize_loads();
	double s = L / n;
	for (int i = 0; i < n; i++) {
		Spring sp;
		sp.a = i;
		sp.b = i + 1;
		sp.at = V3(s * (i + 0.5), 0, 0);
		sp.n = V3(1, 0, 0);
		sp.t1 = V3(0, 1, 0);
		sp.t2 = V3(0, 0, 1);
		double A = b * h;
		// Face extents: along t1 (y) the depth h, along t2 (z) the width b.
		double kn = E / s, ks = G / s;
		sp.k.kn = kn * A;
		sp.k.kt1 = sp.k.kt2 = ks * A * 5.0 / 6.0;
		sp.k.r1 = kn * h * b * b * b / 12.0;   // about y: bending in the horizontal plane
		sp.k.r2 = kn * b * h * h * h / 12.0;   // about z: bending under vertical load
		sp.k.rn = ks * 0.2 * h * b * b * b;
		m.springs.push_back(sp);
	}
	return m;
}

int main() {
	const double E = 2.0e7, G = 8.0e6, b = 0.3, h = 0.5, L = 10.0;
	const double I = b * h * h * h / 12.0, A = b * h;

	// 1. Cantilever, fixed at x = 0, point load P down at the tip.
	{
		const int n = 40;
		const double P = 10.0;
		Model m = beam(n, L, b, h, E, G);
		for (int d = 0; d < 6; d++)
			m.fixed[d] = 1;
		m.load[size_t(n) * 6 + 1] = -P;
		SolveResult r = solve(m);
		double tip = -r.u[size_t(n) * 6 + 1];
		double want = P * L * L * L / (3 * E * I) + P * L / (5.0 / 6.0 * G * A);
		check("cantilever tip deflection PL^3/3EI + PL/kGA", tip, want, 0.02);
		// The root face (spring 0, at s/2 from the wall) carries moment P (L - s/2) and shear P.
		double s = L / n;
		check("cantilever root moment P(L - s/2)", std::abs(r.force[0].M2), P * (L - s / 2), 1e-6);
		check("cantilever root shear P", std::abs(r.force[0].V1), P, 1e-6);
		check("cantilever tip rotation PL^2/2EI", std::abs(r.u[size_t(n) * 6 + 5]), P * L * L / (2 * E * I), 0.02);
	}

	// 2. Simply supported beam, pinned at both ends (translations held, free to turn), even load w per metre.
	{
		const int n = 40;
		const double w = 2.0;
		Model m = beam(n, L, b, h, E, G);
		for (int d = 0; d < 3; d++) {
			m.fixed[size_t(d)] = 1;
			m.fixed[size_t(n) * 6 + d] = 1;
		}
		m.fixed[3] = 1;   // hold the twist at one end so the beam can't spin about its own axis
		for (int i = 0; i <= n; i++)
			m.load[size_t(i) * 6 + 1] = -w * L / n * ((i == 0 || i == n) ? 0.5 : 1.0);
		SolveResult r = solve(m);
		double mid = -r.u[size_t(n / 2) * 6 + 1];
		double want = 5 * w * L * L * L * L / (384 * E * I) + w * L * L / (8 * 5.0 / 6.0 * G * A);
		check("simple beam midspan deflection 5wL^4/384EI + shear", mid, want, 0.02);
		// Moment at the faces either side of the middle: wL^2/8 - w (s/2)^2 / 2.
		double s = L / n;
		double mmid = std::abs(r.force[size_t(n / 2)].M2);
		check("simple beam midspan moment wL^2/8", mmid, w * L * L / 8 - w * (s / 2) * (s / 2) / 2, 0.01);
		check("simple beam end shear wL/2 (less the end node's share)", std::abs(r.force[0].V1), w * L / 2 - w * s / 2, 1e-6);
	}

	// 3. Axial: a column of 10 segments fixed at its foot, load P down on top: shortening PL/EA.
	{
		const int n = 10;
		const double P = 100.0, H = 6.0;
		Model m;
		for (int i = 0; i <= n; i++)
			m.add_node(V3(0, H * i / n, 0));
		m.resize_loads();
		for (int i = 0; i < n; i++) {
			Spring sp;
			sp.a = i;
			sp.b = i + 1;
			sp.at = V3(0, H * (i + 0.5) / n, 0);
			sp.n = V3(0, 1, 0);
			sp.t1 = V3(0, 0, 1);
			sp.t2 = V3(1, 0, 0);
			double kn = E / (H / n);
			sp.k.kn = kn * A;
			sp.k.kt1 = sp.k.kt2 = G / (H / n) * A;
			sp.k.r1 = sp.k.r2 = kn * I;
			sp.k.rn = G / (H / n) * I;
			m.springs.push_back(sp);
		}
		for (int d = 0; d < 6; d++)
			m.fixed[d] = 1;
		m.load[size_t(n) * 6 + 1] = -P;
		SolveResult r = solve(m);
		check("column shortening PL/EA", -r.u[size_t(n) * 6 + 1], P * H / (E * A), 1e-6);
		check("column axial force (compression, N < 0)", r.force[0].N, -P, 1e-6);
	}

	// 4. The game's own pieces: one long beam piece resting on two short columns standing on the ground. The beam
	// cuts itself into segments, so it bows; its middle should come down about as the beam theory says, the columns
	// should each carry half the weight, and nothing should be overloaded.
	{
		FrameCore fc;
		Material steel;
		steel.E = E;
		steel.G = G;
		steel.crush = 6000;
		steel.bend = 90000;
		steel.shear = 3600;
		steel.tension = 6000;
		steel.ductile = true;
		fc.set_materials({steel});
		JointType welded;
		welded.shear = 2600;
		welded.tension = 2200;
		fc.set_joint_types({welded});
		std::vector<Piece> p(3);
		p[0].pos = V3(0.2, 1.0, 0);
		p[0].size = V3(0.4, 2.0, 0.4);
		p[0].grounded = p[0].tied = true;
		p[1].pos = V3(9.8, 1.0, 0);
		p[1].size = V3(0.4, 2.0, 0.4);
		p[1].grounded = p[1].tied = true;
		p[2].pos = V3(5.0, 2.25, 0);
		p[2].size = V3(10.0, 0.5, 0.3);
		fc.set_pieces(p);
		std::vector<Contact> c(2);
		c[0].a = 0;
		c[0].b = 2;
		c[1].a = 1;
		c[1].b = 2;
		fc.set_contacts(c);
		std::vector<uint8_t> act(3, 1);
		std::vector<double> load = {0, 0, 30.0};
		bool ok = fc.solve_pieces(act, load, {}, {});
		check("game pieces: solve succeeded", ok ? 1 : 0, 1, 0);
		check("game pieces: each column carries half", fc.result[0].load, 15.0, 0.02);
		check("game pieces: beam held by a column", fc.result[2].holder == 0 || fc.result[2].holder == 1 ? 1 : 0, 1, 0);
		std::printf("     beam sag %.4f m, util %.3f, columns util %.3f %.3f, dofs %d, %.2f ms\n",
				fc.result[2].sag, fc.result[2].util, fc.result[0].util, fc.result[1].util, fc.last_dofs, fc.last_ms);
		check("game pieces: beam bows down", fc.result[2].sag > 1e-4 ? 1 : 0, 1, 0);
		check("game pieces: nothing overloaded", fc.result[2].util < 1 ? 1 : 0, 1, 0);

		// Cut one column: the beam is now held only at one end by a welded joint, a cantilever. With a heavy load it
		// must be overloaded (or form a hinge and turn past its limit).
		std::vector<uint8_t> cutc = {1, 0, 1};
		fc.reset_state();
		load[2] = 300.0;
		fc.solve_pieces(cutc, load, {}, {});
		std::printf("     cantilevered beam util %.3f hinge %d sag %.3f dy %.3f\n", fc.result[2].util, fc.result[2].hinge,
				fc.result[2].sag, fc.result[2].dy);
		check("game pieces: heavy cantilever overloaded", fc.result[2].util > 1 ? 1 : 0, 1, 0);
	}

	// 5. Speed: a grid of 2000 pieces (a 20 x 10 x 10 block of boxes on the ground, each touching its neighbours).
	{
		FrameCore fc;
		Material conc;
		conc.E = 1.8e6;
		conc.G = 7e5;
		conc.crush = 1800;
		conc.bend = 1500;
		conc.shear = 220;
		conc.tension = 200;
		fc.set_materials({conc});
		fc.set_joint_types({JointType()});
		const int nx = 20, ny = 10, nz = 10;
		std::vector<Piece> p;
		auto id = [&](int x, int y, int z) { return (y * nz + z) * nx + x; };
		for (int y = 0; y < ny; y++)
			for (int z = 0; z < nz; z++)
				for (int x = 0; x < nx; x++) {
					Piece q;
					q.pos = V3(x + 0.5, y + 0.5, z + 0.5);
					q.size = V3(1, 1, 1);
					q.grounded = q.tied = y == 0;
					p.push_back(q);
				}
		fc.set_pieces(p);
		std::vector<Contact> c;
		for (int y = 0; y < ny; y++)
			for (int z = 0; z < nz; z++)
				for (int x = 0; x < nx; x++) {
					if (x + 1 < nx)
						c.push_back({id(x, y, z), id(x + 1, y, z)});
					if (y + 1 < ny)
						c.push_back({id(x, y, z), id(x, y + 1, z)});
					if (z + 1 < nz)
						c.push_back({id(x, y, z), id(x, y, z + 1)});
				}
		fc.set_contacts(c);
		std::vector<uint8_t> act(p.size(), 1);
		std::vector<double> load(p.size(), 2.4);
		fc.solve_pieces(act, load, {}, {});
		std::printf("     2000-piece block: %d dofs, %d rounds, %.1f ms, base load %.1f t (want %.1f)\n", fc.last_dofs,
				fc.last_rounds, fc.last_ms, fc.result[id(10, 0, 5)].load, 2.4 * ny);
		check("block: base piece carries the column above it", fc.result[id(10, 0, 5)].load, 2.4 * ny, 0.1);
	}

	// 6. Buckling and P-delta: a slender steel column standing on the ground with a load on its head. Told that it
	// buckles well above the load it is checked as before; told it is slender (chi < 1) its use rises by 1 / chi;
	// pushed sideways as well, the lean that push gives it grows as the load nears Ncr.
	{
		FrameCore fc;
		Material steel;
		steel.E = 1e7;
		steel.G = 3.9e6;
		steel.crush = 6000;
		steel.bend = 90000;
		steel.shear = 3600;
		steel.tension = 6000;
		steel.ductile = true;
		fc.set_materials({steel});
		fc.set_joint_types({JointType()});
		std::vector<Piece> p(1);
		p[0].pos = V3(0, 3.0, 0);
		p[0].size = V3(0.2, 6.0, 0.2);
		p[0].grounded = p[0].tied = true;
		fc.set_pieces(p);
		fc.set_contacts({});
		std::vector<uint8_t> act(1, 1);
		double P = 100.0;   // tonnes on its head; it crushes at 6000 * 0.04 = 240 t
		std::vector<double> load = {P};
		fc.set_buckling({1.0f}, {1e6f});
		fc.solve_pieces(act, load, {}, {});
		double stocky = fc.result[0].buckle;
		check("buckling: stocky column, use is P over its crushing strength", stocky, P / 240.0, 0.03);
		fc.set_buckling({0.5f}, {1e6f});
		fc.solve_pieces(act, load, {}, {});
		check("buckling: chi 0.5 doubles the use", fc.result[0].buckle, 2 * P / 240.0, 0.03);
		fc.set_buckling({1.0f}, {90.0f});
		fc.solve_pieces(act, load, {}, {});
		check("buckling: past Ncr it has buckled", fc.result[0].util >= 2.0 ? 1 : 0, 1, 0);
		check("buckling: flagged buckled", fc.result[0].buckled, 1, 0);
		// A bracket welded to the side of its head with a weight on it bends the column and leans its head over; the
		// same column with the load nearer Ncr must be worked harder by the lean, by about 1 / (1 - P / Ncr).
		std::vector<Piece> q(2);
		q[0] = p[0];
		q[1].pos = V3(0.6, 5.8, 0);
		q[1].size = V3(1.0, 0.3, 0.2);
		fc.set_pieces(q);
		std::vector<Contact> cc(1);
		cc[0].a = 0;
		cc[0].b = 1;
		fc.set_contacts(cc);
		std::vector<uint8_t> act2(2, 1);
		std::vector<double> l2 = {P, 10.0};
		fc.set_buckling({1.0f, 1.0f}, {1e6f, 0.0f});
		fc.solve_pieces(act2, l2, {}, {});
		double base = fc.result[0].buckle;
		fc.set_buckling({1.0f, 1.0f}, {137.5f, 0.0f});
		fc.solve_pieces(act2, l2, {}, {});
		double near = fc.result[0].buckle;
		std::printf("     buckle use far from Ncr %.4f, at P/Ncr 0.8 %.4f\n", base, near);
		check("p-delta: the lean works it harder near Ncr", near > base * 1.05 ? 1 : 0, 1, 0);
	}

	// 7. Punching: a slab resting on a column's head lets go once the weight it passes down there passes its cap.
	{
		FrameCore fc;
		Material conc;
		conc.E = 1.8e6;
		conc.G = 7.5e5;
		conc.crush = 1800;
		conc.bend = 1500;
		conc.shear = 220;
		conc.tension = 260;
		conc.cracks = true;
		fc.set_materials({conc});
		fc.set_joint_types({JointType()});
		std::vector<Piece> p(2);
		p[0].pos = V3(0, 1.5, 0);
		p[0].size = V3(0.5, 3.0, 0.5);
		p[0].grounded = p[0].tied = true;
		p[1].pos = V3(0, 3.1, 0);
		p[1].size = V3(3.0, 0.2, 3.0);
		fc.set_pieces(p);
		std::vector<Contact> c(1);
		c[0].a = 0;
		c[0].b = 1;
		fc.set_contacts(c);
		std::vector<uint8_t> act(2, 1);
		std::vector<double> load = {0, 30.0};
		fc.set_punching({50.0f});
		fc.solve_pieces(act, load, {}, {});
		check("punching: under its cap the slab holds", fc.broken.empty() ? 1 : 0, 1, 0);
		load[1] = 80.0;
		fc.solve_pieces(act, load, {}, {});
		check("punching: over its cap it punches through", fc.punched >= 1 && !fc.broken.empty() ? 1 : 0, 1, 0);
		std::vector<float> dmg = {0.0f, 0.6f};
		load[1] = 45.0;
		fc.solve_pieces(act, load, dmg, {});
		check("punching: a damaged slab punches sooner", fc.punched >= 1 ? 1 : 0, 1, 0);
		// A column standing on the slab over the one below passes its load through the slab's middle, not the ring.
		std::vector<Piece> q = p;
		Piece up;
		up.pos = V3(0, 4.7, 0);
		up.size = V3(0.5, 3.0, 0.5);
		q.push_back(up);
		fc.set_pieces(q);
		std::vector<Contact> c2(2);
		c2[0].a = 0;
		c2[0].b = 1;
		c2[1].a = 1;
		c2[1].b = 2;
		fc.set_contacts(c2);
		fc.set_punching({50.0f, 0.0f});
		std::vector<uint8_t> act3(3, 1);
		std::vector<double> l3 = {0, 30.0, 200.0};
		fc.reset_state();
		fc.solve_pieces(act3, l3, {}, {});
		check("punching: a column above passes through, the slab holds", fc.punched == 0 ? 1 : 0, 1, 0);
	}

	std::printf(failures ? "%d FAILED\n" : "all passed\n", failures);
	return failures ? 1 : 0;
}
