// A faster contact search for bodies made of many boxes. cannon-es tests every shape of one body against every shape of
// the other whenever two bodies come near, so a standing building of a thousand pieces with a few hundred bits of
// rubble round its feet costs hundreds of thousands of tests a step, and a collapse stutters. This replacement asks
// first which of a big body's shapes are anywhere near the other body (through a grid of its shapes, built once per
// body) and only tests those. What it finds, and what it does with each contact, is the same as cannon-es.
import * as CANNON from "cannon-es"

/** Bodies with more shapes than this get a grid. */
const MANY = 8
const CELL = 2

interface Grid { cells: Map<number, number[]>; stamp: Uint32Array; tick: number }

const key = (x: number, y: number, z: number) => ((x + 512) * 1024 + (y + 512)) * 1024 + (z + 512)

/** Counts, for profiling: body pairs looked at and shape pairs handed to cannon-es. */
export const narrowStats = { pairs: 0, tests: 0 }

const grids = new WeakMap<CANNON.Body, Grid>()

/** The grid of a body's shapes in its own frame. Shapes never change after a body is made, so it is built once. */
function gridOf(b: CANNON.Body): Grid {
  let g = grids.get(b)
  if (g) return g
  const cells = new Map<number, number[]>()
  b.shapes.forEach((s, i) => {
    const o = b.shapeOffsets[i], r = s.boundingSphereRadius
    const x0 = Math.floor((o.x - r) / CELL), x1 = Math.floor((o.x + r) / CELL)
    const y0 = Math.floor((o.y - r) / CELL), y1 = Math.floor((o.y + r) / CELL)
    const z0 = Math.floor((o.z - r) / CELL), z1 = Math.floor((o.z + r) / CELL)
    for (let x = x0; x <= x1; x++) for (let y = y0; y <= y1; y++) for (let z = z0; z <= z1; z++) {
      const k = key(x, y, z); const l = cells.get(k); if (l) l.push(i); else cells.set(k, [i])
    }
  })
  g = { cells, stamp: new Uint32Array(b.shapes.length), tick: 0 }
  grids.set(b, g)
  return g
}

const inv = new CANNON.Quaternion(), local = new CANNON.Vec3(), tmpV = new CANNON.Vec3()

/** Indices of `b`'s shapes that might touch a sphere at `centre` (world) of radius `r`. */
function near(b: CANNON.Body, centre: CANNON.Vec3, r: number, out: number[]) {
  out.length = 0
  if (b.shapes.length <= MANY || !Number.isFinite(r) || r > 500) { for (let i = 0; i < b.shapes.length; i++) out.push(i); return }
  const g = gridOf(b)
  g.tick++
  if (g.tick === 0xffffffff) { g.stamp.fill(0); g.tick = 1 }
  b.quaternion.conjugate(inv)
  centre.vsub(b.position, tmpV)
  inv.vmult(tmpV, local)
  const x0 = Math.floor((local.x - r) / CELL), x1 = Math.floor((local.x + r) / CELL)
  const y0 = Math.floor((local.y - r) / CELL), y1 = Math.floor((local.y + r) / CELL)
  const z0 = Math.floor((local.z - r) / CELL), z1 = Math.floor((local.z + r) / CELL)
  for (let x = x0; x <= x1; x++) for (let y = y0; y <= y1; y++) for (let z = z0; z <= z1; z++) {
    const l = g.cells.get(key(x, y, z))
    if (!l) continue
    for (const i of l) if (g.stamp[i] !== g.tick) { g.stamp[i] = g.tick; out.push(i) }
  }
}

const centre = new CANNON.Vec3()
/** A sphere round the whole body: its AABB's middle and half its diagonal. */
function bound(b: CANNON.Body): number {
  if (b.aabbNeedsUpdate) b.updateAABB()
  const lo = b.aabb.lowerBound, hi = b.aabb.upperBound
  centre.set((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, (lo.z + hi.z) / 2)
  return Math.hypot(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z) / 2
}

type NP = CANNON.Narrowphase & Record<number, (...a: unknown[]) => boolean> & {
  contactPointPool: CANNON.ContactEquation[]; frictionEquationPool: CANNON.FrictionEquation[]; result: CANNON.ContactEquation[]; frictionResult: CANNON.FrictionEquation[]; currentContactMaterial: CANNON.ContactMaterial
}

/** Swaps the world's contact search for the one above. */
export function useGridNarrowphase(world: CANNON.World) {
  const np = world.narrowphase as unknown as NP
  const qi = new CANNON.Quaternion(), qj = new CANNON.Quaternion(), xi = new CANNON.Vec3(), xj = new CANNON.Vec3()
  const ci: number[] = [], cj: number[] = []
  const planeN = new CANNON.Vec3(), d = new CANNON.Vec3()
  const KIN = CANNON.Body.KINEMATIC, STA = CANNON.Body.STATIC
  // Shape world transforms for the shapes of body j, worked out once per pair instead of once per shape of body i.
  let jq: CANNON.Quaternion[] = [], jx: CANNON.Vec3[] = []

  ;(np as unknown as { getContacts: unknown }).getContacts = function (p1: CANNON.Body[], p2: CANNON.Body[], w: CANNON.World, result: CANNON.ContactEquation[], oldcontacts: CANNON.ContactEquation[], frictionResult: CANNON.FrictionEquation[], frictionPool: CANNON.FrictionEquation[]) {
    np.contactPointPool = oldcontacts; np.frictionEquationPool = frictionPool; np.result = result; np.frictionResult = frictionResult
    narrowStats.pairs += p1.length
    for (let k = 0, N = p1.length; k !== N; k++) {
      const bi = p1[k], bj = p2[k]
      let bodyMat: CANNON.ContactMaterial | null = null
      if (bi.material && bj.material) bodyMat = w.getContactMaterial(bi.material, bj.material) || null
      const justTest = (bi.type & KIN && bj.type & STA) || (bi.type & STA && bj.type & KIN) || (bi.type & KIN && bj.type & KIN)
      // Which shapes of each could touch the other body at all.
      const planeJ = bj.shapes.length === 1 && bj.shapes[0].type === CANNON.Shape.types.PLANE
      const planeI = bi.shapes.length === 1 && bi.shapes[0].type === CANNON.Shape.types.PLANE
      if (planeI || planeJ) {
        const pb = planeI ? bi : bj, ob = planeI ? bj : bi, list = planeI ? cj : ci, other = planeI ? ci : cj
        other.length = 0; other.push(0)
        list.length = 0
        planeN.set(0, 0, 1); pb.quaternion.vmult(planeN, planeN)
        for (let i = 0; i < ob.shapes.length; i++) {
          ob.quaternion.vmult(ob.shapeOffsets[i], d); d.vadd(ob.position, d); d.vsub(pb.position, d)
          if (d.dot(planeN) < ob.shapes[i].boundingSphereRadius + 0.05) list.push(i)
        }
      } else {
        const rj = bound(bj); near(bi, centre, rj, ci)
        const ri = bound(bi); near(bj, centre, ri, cj)
      }
      if (!ci.length || !cj.length) continue
      while (jq.length < cj.length) { jq.push(new CANNON.Quaternion()); jx.push(new CANNON.Vec3()) }
      for (let n = 0; n < cj.length; n++) {
        const j = cj[n]
        bj.quaternion.mult(bj.shapeOrientations[j], jq[n]); bj.quaternion.vmult(bj.shapeOffsets[j], jx[n]); jx[n].vadd(bj.position, jx[n])
      }
      for (const i of ci) {
        bi.quaternion.mult(bi.shapeOrientations[i], qi); bi.quaternion.vmult(bi.shapeOffsets[i], xi); xi.vadd(bi.position, xi)
        const si = bi.shapes[i]
        for (let n = 0; n < cj.length; n++) {
          const sj = bj.shapes[cj[n]]
          if (!(si.collisionFilterMask & sj.collisionFilterGroup && sj.collisionFilterMask & si.collisionFilterGroup)) continue
          qj.copy(jq[n]); xj.copy(jx[n])
          if (xi.distanceTo(xj) > si.boundingSphereRadius + sj.boundingSphereRadius) continue
          let shapeMat: CANNON.ContactMaterial | null = null
          if (si.material && sj.material) shapeMat = w.getContactMaterial(si.material, sj.material) || null
          np.currentContactMaterial = shapeMat || bodyMat || w.defaultContactMaterial
          const resolver = np[si.type | sj.type]
          if (!resolver) continue
          narrowStats.tests++
          const hit = si.type < sj.type ? resolver.call(np, si, sj, xi, xj, qi, qj, bi, bj, si, sj, justTest) : resolver.call(np, sj, si, xj, xi, qj, qi, bj, bi, si, sj, justTest)
          if (hit && justTest) { w.shapeOverlapKeeper.set(si.id, sj.id); w.bodyOverlapKeeper.set(bi.id, bj.id) }
        }
      }
    }
  }
}
