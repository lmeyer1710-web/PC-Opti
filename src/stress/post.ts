// Screen effects that make the city look richer and also cost the graphics card a lot: ambient occlusion (soft shading
// in corners and under things), bloom (glow round lights) and, in the demolition block, screen-space reflections on
// glass and wet ground. They switch on at higher load levels.
import { DepthTexture, HalfFloatType, ShaderMaterial, WebGLRenderTarget, type Line, type Mesh, type Object3D, type PerspectiveCamera, type Points, type Sprite, type Scene, type WebGLRenderer } from "three"
import { SSRPass } from "three/examples/jsm/postprocessing/SSRPass.js"
import { EffectComposer } from "three/examples/jsm/postprocessing/EffectComposer.js"
import { GTAOPass } from "three/examples/jsm/postprocessing/GTAOPass.js"
import { OutputPass } from "three/examples/jsm/postprocessing/OutputPass.js"
import { RenderPass } from "three/examples/jsm/postprocessing/RenderPass.js"
import { UnrealBloomPass } from "three/examples/jsm/postprocessing/UnrealBloomPass.js"
import { ShaderPass } from "three/examples/jsm/postprocessing/ShaderPass.js"
import { Pass } from "three/examples/jsm/postprocessing/Pass.js"
import { Upscaler, clampScale, internalSize, upscaling } from "./upscale"
import { Vector2 } from "three"

export interface Effects {
  /** Draws a frame: through the effects when any is on, straight to the screen otherwise. */
  render(): void
  setSize(w: number, h: number, pixelRatio: number): void
  /** Which effects this load level uses. Reflections need `setReflective` first; `sharp` traces them at full size. */
  setLevel(ao: boolean, bloom: boolean, reflections?: boolean, sharp?: boolean): void
  /**
   * Draws the scene at `scale` (0.5 to 1) of the window's size and grows it back to full size. With `temporal`, frames
   * are blended over time with a nudged camera for more detail and steadier edges (also at scale 1, as anti-aliasing).
   * Scale 1 without temporal is the plain path, with nothing added.
   */
  setRenderScale(scale: number, temporal: boolean): void
  /** What may show reflections: glass, and the ground and paving, which are wet in patches. */
  setReflective(objects: Mesh[]): void
  /** The demolition block's finishing grade (warm tint, a little contrast, darker corners, fine grain), on or off. */
  setGrade(on: boolean): void
}

/**
 * A film-like finish on the final picture: lifts the shadows towards warm brown and pulls the highlights towards
 * cream, adds a little contrast, darkens the corners and lays a fine moving grain over it. Runs after tone mapping.
 */
const GradeShader = {
  uniforms: { tDiffuse: { value: null }, time: { value: 0 } },
  vertexShader: `varying vec2 vUv; void main() { vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }`,
  fragmentShader: `
    uniform sampler2D tDiffuse; uniform float time; varying vec2 vUv;
    float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
    void main() {
      vec3 c = texture2D(tDiffuse, vUv).rgb;
      float l = dot(c, vec3(0.299, 0.587, 0.114));
      // Pull the orange haze back a little, cool the shadows against it and warm only the brightest light, for depth.
      c = mix(vec3(l), c, 0.9);
      float sh = (1.0 - l) * (1.0 - l);
      c *= mix(vec3(1.0), vec3(0.93, 0.99, 1.06), sh);
      c *= mix(vec3(1.0), vec3(1.04, 1.0, 0.95), smoothstep(0.6, 1.0, l));
      c = (c - 0.5) * 1.08 + 0.5;
      vec2 d = vUv - 0.5;
      c *= 1.0 - dot(d, d) * 0.55;
      c += (hash(vUv * 900.0 + time) - 0.5) * 0.025;
      gl_FragColor = vec4(clamp(c, 0.0, 1.0), 1.0);
    }`,
}

/**
 * How strongly each pixel reflects, drawn in place of the reflecting things' own look for the reflection pass. Anything
 * high up (glass) reflects evenly; anything at ground level is wet in puddles, damp in between.
 */
const WetShader = {
  vertexShader: `
    varying vec3 vW;
    void main() {
      vec4 p = vec4(position, 1.0);
      #ifdef USE_INSTANCING
        p = instanceMatrix * p;
      #endif
      vec4 w = modelMatrix * p;
      vW = w.xyz;
      gl_Position = projectionMatrix * viewMatrix * w;
    }`,
  fragmentShader: `
    varying vec3 vW;
    float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
    float n(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + 1.0), f.x), f.y); }
    void main() {
      float m = 0.7;
      if (vW.y < 0.08) {
        float p = n(vW.xz * 0.16) * 0.65 + n(vW.xz * 0.9) * 0.35;
        m = 0.08 + smoothstep(0.63, 0.71, p) * 0.8;
      }
      gl_FragColor = vec4(vec3(m), 1.0);
    }`,
}

/**
 * Things a plain override material would draw wrongly: points, lines and sprites, and meshes whose shader places them
 * (flying debris), which a plain material would draw all in one heap at the middle of the scene.
 */
const drawnOwnWay = (o: Object3D) => !!((o as Points).isPoints || (o as Line).isLine || (o as Sprite).isSprite || o.userData.movedByShader)

/** `aoRadius` is how far (in scene units) a corner darkens what is next to it. */
export function createEffects(renderer: WebGLRenderer, scene: Scene, camera: PerspectiveCamera, aoRadius?: number): Effects {
  // The composer's pictures keep their depth, so the upscaler can follow each point from one frame to the next.
  const composer = new EffectComposer(renderer, new WebGLRenderTarget(1, 1, { type: HalfFloatType, depthTexture: new DepthTexture(1, 1) }))
  const base = new RenderPass(scene, camera)
  const ao = new GTAOPass(scene, camera, 1, 1)
  ao.output = GTAOPass.OUTPUT.Default
  if (aoRadius) { ao.updateGtaoMaterial({ radius: aoRadius, distanceExponent: 1.6, thickness: aoRadius * 0.6, scale: 1.15, samples: 12 }); ao.blendIntensity = 0.9 }
  // Reflections trace through the depth of the frame, so they draw the scene themselves (in place of the plain render).
  const ssr = new SSRPass({ renderer, scene, camera, width: 1, height: 1, selects: [], groundReflector: null })
  ssr.resolutionScale = 0.5
  ssr.maxDistance = 40; ssr.thickness = 0.12; ssr.opacity = 0.9
  ssr.metalnessOnMaterial = new ShaderMaterial(WetShader) as never
  // Fade each reflection by how reflective its pixel is, not just on or off.
  ssr.ssrMaterial.fragmentShader = ssr.ssrMaterial.fragmentShader.replace("gl_FragColor.a=op;", "gl_FragColor.a=op*metalness;")
  ssr.ssrMaterial.needsUpdate = true
  // The same for ambient occlusion when it draws its own depth and normals.
  const aoInner = ao as unknown as { _overrideVisibility: () => void; _visibilityCache: Object3D[] }
  aoInner._overrideVisibility = () => { scene.traverseVisible((o) => { if (drawnOwnWay(o)) aoInner._visibilityCache.push(o) }); for (const o of aoInner._visibilityCache) o.visible = false }
  // Dust, smoke and sparks are points: they must not end up in the depth and normals that reflections and ambient
  // occlusion read, or every dust cloud turns into a black hole. Hide them while those are drawn.
  const inner = ssr as unknown as Record<"_renderOverride" | "_renderMetalness", (...a: unknown[]) => void>
  for (const k of ["_renderOverride", "_renderMetalness"] as const) {
    const draw = inner[k].bind(ssr)
    inner[k] = (...a) => {
      const hidden: Object3D[] = []
      scene.traverseVisible((o) => { if (drawnOwnWay(o)) hidden.push(o) })
      for (const o of hidden) o.visible = false
      try { draw(...a) } finally { for (const o of hidden) o.visible = true }
    }
  }
  let reflective = false, sharp = false, shared = false
  const size = { w: 1, h: 1 }
  const bloom = new UnrealBloomPass(new Vector2(1, 1), 0.45, 0.6, 0.85)
  const out = new OutputPass()
  const grade = new ShaderPass(GradeShader)
  // Notes which depth the plain render left (the composer swaps its two pictures, so it changes from frame to frame).
  let depth: DepthTexture | null = null
  const tap = Object.assign(new Pass(), { needsSwap: false, render: (_r: WebGLRenderer, _w: WebGLRenderTarget, read: WebGLRenderTarget) => { depth = read.depthTexture } })
  const upscaler = new Upscaler(camera)
  let scale = 1, temporal = false
  composer.addPass(base); composer.addPass(tap); composer.addPass(ssr); composer.addPass(ao); composer.addPass(bloom); composer.addPass(out); composer.addPass(grade)
  ao.enabled = false; bloom.enabled = false; grade.enabled = false; ssr.enabled = false
  let any = false
  const t0 = performance.now()
  const resize = () => {
    const [cw, ch] = internalSize(size.w, size.h, scale)
    composer.setPixelRatio(1); composer.setSize(cw, ch)
    upscaler.setSize(size.w, size.h, cw, ch)
    if (!shared) ao.setSize(cw, ch)
  }
  return {
    render() {
      grade.uniforms.time.value = ((performance.now() - t0) / 1000) % 100
      if (!upscaling(scale, temporal)) { composer.renderToScreen = true; if (any) composer.render(); else renderer.render(scene, camera); return }
      // Drawn small (and nudged, for the history), then grown to the window's size by the upscaler.
      composer.renderToScreen = false
      upscaler.nudge(temporal)
      composer.render()
      upscaler.draw(renderer, composer.readBuffer.texture, ssr.enabled ? ssr.beautyRenderTarget.depthTexture : depth, scale, temporal)
      upscaler.restore()
    },
    setSize(w, h, pr) { size.w = Math.round(w * pr); size.h = Math.round(h * pr); resize() },
    setRenderScale(s, t) {
      const next = clampScale(s)
      if (next === scale && t === temporal) return
      scale = next; temporal = t
      resize(); upscaler.reset()
    },
    setLevel(a, b, r = false, full = false) {
      ao.enabled = a; bloom.enabled = b
      ssr.enabled = r && reflective; base.enabled = !ssr.enabled
      // With reflections on, ambient occlusion reads the depth and normals the reflections already drew, so the scene
      // is drawn one time fewer each frame.
      if (ssr.enabled !== shared) { shared = ssr.enabled; if (shared) ao.setGBuffer(ssr.beautyRenderTarget.depthTexture as never, ssr.normalRenderTarget.texture as never); else { ao.setGBuffer(); const [cw, ch] = internalSize(size.w, size.h, scale); ao.setSize(cw, ch) } }
      // Half-size tracing is a quarter of the work; the top levels trace every pixel.
      if (full !== sharp) { sharp = full; ssr.resolutionScale = full ? 1 : 0.5 }
      any = a || b || ssr.enabled || grade.enabled
    },
    setReflective(objects) { ssr.selects = objects; reflective = objects.length > 0 },
    setGrade(on) { grade.enabled = on; any = ao.enabled || bloom.enabled || ssr.enabled || on },
  }
}
