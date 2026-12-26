import { describe, expect, it } from "vitest"
import { ShaderChunk } from "three"
import { useHeightFog } from "./fog"

describe("height fog", () => {
  it("patches only the exponential fog, once, and passes the height from vertex to fragment", () => {
    const linear = ShaderChunk.fog_fragment.match(/smoothstep\( fogNear, fogFar, vFogDepth \)/)?.[0]
    useHeightFog()
    useHeightFog()
    expect(ShaderChunk.fog_vertex.match(/vFogHeight =/g)?.length).toBe(1)
    expect(ShaderChunk.fog_pars_vertex).toContain("varying float vFogHeight;")
    expect(ShaderChunk.fog_pars_fragment).toContain("varying float vFogHeight;")
    expect(ShaderChunk.fog_fragment).toContain("float fogD = fogDensity")
    expect(ShaderChunk.fog_fragment).toContain(linear)
  })
})
