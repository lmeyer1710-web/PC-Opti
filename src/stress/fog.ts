// Height fog for the demolition block: the haze is thickest down in the street and thins with height, so the tops of
// tall buildings stand out against the sky while the far end of the street sinks into it. It changes three.js's own
// exponential fog, which only the demolition block uses (the city's fog is linear and is left as it is).

import { ShaderChunk } from "three"

/** Height (m) over which the extra haze near the ground fades away. */
export const FOG_HEIGHT = 18
/** How much of the scene's fog density is left high up, and how much more is added right at the ground. */
export const FOG_HIGH = 0.55
export const FOG_LOW = 0.6

/** Patches the fog shader code once. Programs compiled before this keep the plain fog. */
export function useHeightFog() {
  if (ShaderChunk.fog_vertex.includes("vFogHeight")) return
  ShaderChunk.fog_pars_vertex = ShaderChunk.fog_pars_vertex.replace("varying float vFogDepth;", "varying float vFogDepth;\n\tvarying float vFogHeight;")
  // World height from the view-space position: the view matrix only turns and moves, so its transpose turns back.
  ShaderChunk.fog_vertex = ShaderChunk.fog_vertex.replace(
    "vFogDepth = - mvPosition.z;",
    "vFogDepth = - mvPosition.z;\n\tvFogHeight = cameraPosition.y + ( transpose( mat3( viewMatrix ) ) * mvPosition.xyz ).y;",
  )
  ShaderChunk.fog_pars_fragment = ShaderChunk.fog_pars_fragment.replace("varying float vFogDepth;", "varying float vFogDepth;\n\tvarying float vFogHeight;")
  ShaderChunk.fog_fragment = ShaderChunk.fog_fragment.replace(
    "float fogFactor = 1.0 - exp( - fogDensity * fogDensity * vFogDepth * vFogDepth );",
    `float fogD = fogDensity * ( ${FOG_HIGH.toFixed(3)} + ${FOG_LOW.toFixed(3)} * exp( - max( vFogHeight, 0.0 ) / ${FOG_HEIGHT.toFixed(1)} ) );
\t\tfloat fogFactor = 1.0 - exp( - fogD * fogD * vFogDepth * vFogDepth );`,
  )
}
