// Render scale and temporal upscaling: the nearest thing to DLSS or FSR 2 that runs in a web page.
//
// The scene is drawn at a fraction of the window's size with the camera nudged by a different part of a pixel each
// frame. A history picture at full size keeps what earlier frames saw: each frame it is moved to follow the camera
// (using the depth of the frame to find where each point was a frame ago), trimmed to the range of colours around it
// now (so moving rubble doesn't leave trails), and blended with the new frame. Over a few frames the nudges add up to
// more detail than any one small frame has, and the edges of thousands of boxes stop crawling. A last sharpening pass
// (contrast-adaptive, like AMD's) brings back the crispness that blending softens.
//
// Real DLSS needs NVIDIA's native libraries and tensor cores, which a web view can't reach.

import {
  HalfFloatType, LinearFilter, Matrix4, Mesh, OrthographicCamera, PlaneGeometry, Scene, ShaderMaterial, Vector2, WebGLRenderTarget,
  type DepthTexture, type PerspectiveCamera, type Texture, type WebGLRenderer,
} from "three"

/** The `index`-th number of the Halton sequence in `base`: an even spread of sample positions that never repeats. */
export function halton(index: number, base: number): number {
  let f = 1, r = 0, i = index
  while (i > 0) { f /= base; r += f * (i % base); i = Math.floor(i / base) }
  return r
}

/** Sub-pixel offset for frame `n`, in pixels, centred on 0 (each between −0.5 and 0.5). Cycles every 16 frames. */
export function jitter(n: number): [number, number] {
  const k = (n % 16) + 1
  return [halton(k, 2) - 0.5, halton(k, 3) - 0.5]
}

/** The size the scene is drawn at for an output size and a render scale (never below 1 pixel). */
export function internalSize(w: number, h: number, scale: number): [number, number] {
  return [Math.max(1, Math.round(w * scale)), Math.max(1, Math.round(h * scale))]
}

/** Clamps a requested render scale to what the upscaler supports. */
export const clampScale = (s: number) => Math.min(1, Math.max(0.5, Number.isFinite(s) ? s : 1))

/** How much of the history each frame keeps: more when the new frame is smaller and has less to add on its own. */
export const historyWeight = (scale: number) => 0.86 + (1 - scale) * 0.16

/** The render-scale choices offered in the HUD, from sharpest to quickest. */
export const RENDER_PRESETS = {
  native: { label: "Native", scale: 1, temporal: false },
  "native-taa": { label: "Native + temporal AA", scale: 1, temporal: true },
  quality: { label: "Quality (77%)", scale: 0.77, temporal: true },
  balanced: { label: "Balanced (67%)", scale: 0.67, temporal: true },
  performance: { label: "Performance (50%)", scale: 0.5, temporal: true },
} as const
export type RenderPreset = keyof typeof RENDER_PRESETS

/** Whether the upscaler has anything to do: drawing smaller, or blending frames at full size. */
export const upscaling = (scale: number, temporal: boolean) => scale < 1 || temporal

const QUAD_VERTEX = `varying vec2 vUv; void main() { vUv = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }`

/**
 * Blends the new frame into the history. The new frame is read with a Catmull-Rom filter (sharper than plain
 * stretching), the history is moved to follow the camera and trimmed to the colours around the pixel now.
 */
export const RESOLVE_FRAGMENT = `
  uniform sampler2D tCur; uniform sampler2D tHist; uniform sampler2D tDepth;
  uniform vec2 curSize; uniform vec2 jit; uniform float blend; uniform float useDepth;
  uniform mat4 invViewProj; uniform mat4 prevViewProj;
  varying vec2 vUv;
  vec3 toYCoCg(vec3 c) { return vec3(0.25 * c.r + 0.5 * c.g + 0.25 * c.b, 0.5 * c.r - 0.5 * c.b, -0.25 * c.r + 0.5 * c.g - 0.25 * c.b); }
  vec3 fromYCoCg(vec3 c) { return vec3(c.x + c.y - c.z, c.x + c.z, c.x - c.y - c.z); }
  // Catmull-Rom from 9 bilinear reads folded into 5 (the corners matter little).
  vec3 catmull(vec2 uv) {
    vec2 px = uv * curSize - 0.5, f = fract(px), c = (floor(px) + 0.5) / curSize;
    vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f)), w1 = 1.0 + f * f * (-2.5 + 1.5 * f), w2 = f * (0.5 + f * (2.0 - 1.5 * f)), w3 = f * f * (-0.5 + 0.5 * f);
    vec2 w12 = w1 + w2, o12 = w2 / w12;
    vec2 t0 = c - 1.0 / curSize, t3 = c + 2.0 / curSize, t12 = c + o12 / curSize;
    vec3 r = texture2D(tCur, vec2(t12.x, t0.y)).rgb * w12.x * w0.y
      + texture2D(tCur, vec2(t0.x, t12.y)).rgb * w0.x * w12.y + texture2D(tCur, t12).rgb * w12.x * w12.y + texture2D(tCur, vec2(t3.x, t12.y)).rgb * w3.x * w12.y
      + texture2D(tCur, vec2(t12.x, t3.y)).rgb * w12.x * w3.y;
    float s = w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y;
    return max(r / s, 0.0);
  }
  void main() {
    // The camera was nudged by jit pixels: the un-nudged point at vUv sits at vUv + jit in the frame just drawn.
    vec2 uv = vUv + jit / curSize;
    vec3 cur = catmull(uv);
    if (blend <= 0.0) { gl_FragColor = vec4(cur, 1.0); return; }
    // The range of colours around this pixel now: mean and spread of a 3 by 3 block, in luma and chroma.
    vec3 m1 = vec3(0.0), m2 = vec3(0.0);
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
      vec3 c = toYCoCg(texture2D(tCur, uv + vec2(float(x), float(y)) / curSize).rgb);
      m1 += c; m2 += c * c;
    }
    m1 /= 9.0;
    vec3 sigma = sqrt(max(m2 / 9.0 - m1 * m1, 0.0));
    // Where this point was a frame ago, from its depth; without depth, assume it hasn't moved on screen.
    vec2 prevUv = vUv;
    if (useDepth > 0.5) {
      float d = texture2D(tDepth, uv).x;
      vec4 world = invViewProj * vec4(uv * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
      world /= world.w;
      vec4 prev = prevViewProj * world;
      prevUv = prev.xy / prev.w * 0.5 + 0.5;
    }
    if (any(lessThan(prevUv, vec2(0.0))) || any(greaterThan(prevUv, vec2(1.0)))) { gl_FragColor = vec4(cur, 1.0); return; }
    vec3 hist = toYCoCg(texture2D(tHist, prevUv).rgb);
    // Trim the history towards the box of colours seen around here now, so what has moved away fades at once.
    vec3 lo = m1 - sigma * 1.25, hi = m1 + sigma * 1.25;
    vec3 mid = 0.5 * (hi + lo), ext = max(0.5 * (hi - lo), vec3(1e-4));
    vec3 v = hist - mid, a = abs(v / ext);
    float k = max(a.x, max(a.y, a.z));
    if (k > 1.0) hist = mid + v / k;
    gl_FragColor = vec4(mix(cur, fromYCoCg(hist), blend), 1.0);
  }
`

/** Contrast-adaptive sharpening: sharpens flat areas more than edges that are already crisp, without halos. */
export const SHARPEN_FRAGMENT = `
  uniform sampler2D tSrc; uniform vec2 size; uniform float sharp;
  varying vec2 vUv;
  void main() {
    vec2 px = 1.0 / size;
    vec3 c = texture2D(tSrc, vUv).rgb;
    vec3 n = texture2D(tSrc, vUv + vec2(0.0, px.y)).rgb, s = texture2D(tSrc, vUv - vec2(0.0, px.y)).rgb;
    vec3 e = texture2D(tSrc, vUv + vec2(px.x, 0.0)).rgb, w = texture2D(tSrc, vUv - vec2(px.x, 0.0)).rgb;
    vec3 mn = min(c, min(min(n, s), min(e, w))), mx = max(c, max(max(n, s), max(e, w)));
    vec3 amp = sqrt(clamp(min(mn, 1.0 - mx) / max(mx, vec3(1e-4)), 0.0, 1.0));
    vec3 wt = amp * (-1.0 / mix(8.0, 5.0, sharp));
    gl_FragColor = vec4(clamp((c + (n + s + e + w) * wt) / (1.0 + 4.0 * wt), 0.0, 1.0), 1.0);
  }
`

/** The resolve and sharpen passes and the history they keep, at the window's size. */
export class Upscaler {
  private quad = new Mesh(new PlaneGeometry(2, 2))
  private scene = new Scene()
  private cam = new OrthographicCamera(-1, 1, 1, -1, 0, 1)
  private resolve: ShaderMaterial
  private sharpen: ShaderMaterial
  private hist: [WebGLRenderTarget, WebGLRenderTarget]
  private frame = 0
  private fresh = true
  private prevViewProj = new Matrix4()
  private saved = new Matrix4()
  private off: [number, number] = [0, 0]
  private out = new Vector2(1, 1)
  private cur = new Vector2(1, 1)
  constructor(private camera: PerspectiveCamera) {
    const target = () => new WebGLRenderTarget(1, 1, { type: HalfFloatType, minFilter: LinearFilter, magFilter: LinearFilter, depthBuffer: false })
    this.hist = [target(), target()]
    this.resolve = new ShaderMaterial({
      uniforms: {
        tCur: { value: null }, tHist: { value: null }, tDepth: { value: null }, curSize: { value: this.cur }, jit: { value: new Vector2() },
        blend: { value: 0 }, useDepth: { value: 0 }, invViewProj: { value: new Matrix4() }, prevViewProj: { value: this.prevViewProj },
      },
      vertexShader: QUAD_VERTEX, fragmentShader: RESOLVE_FRAGMENT, depthTest: false, depthWrite: false,
    })
    this.sharpen = new ShaderMaterial({
      uniforms: { tSrc: { value: null }, size: { value: this.out }, sharp: { value: 0.5 } },
      vertexShader: QUAD_VERTEX, fragmentShader: SHARPEN_FRAGMENT, depthTest: false, depthWrite: false,
    })
    this.quad.frustumCulled = false
    this.scene.add(this.quad)
  }
  setSize(outW: number, outH: number, curW: number, curH: number) {
    this.out.set(outW, outH); this.cur.set(curW, curH)
    for (const t of this.hist) t.setSize(outW, outH)
    this.fresh = true
  }
  /** Forget the history (after a cut, or when the settings change). */
  reset() { this.fresh = true }
  /** Nudges the camera for this frame. Call `restore` once the frame is drawn. */
  nudge(temporal: boolean) {
    this.saved.copy(this.camera.projectionMatrix)
    this.off = temporal ? jitter(this.frame++) : [0, 0]
    const e = this.camera.projectionMatrix.elements
    e[8] += (this.off[0] * 2) / this.cur.x
    e[9] += (this.off[1] * 2) / this.cur.y
    this.camera.projectionMatrixInverse.copy(this.camera.projectionMatrix).invert()
  }
  restore() {
    this.camera.projectionMatrix.copy(this.saved)
    this.camera.projectionMatrixInverse.copy(this.saved).invert()
  }
  /**
   * Resolves the small frame `src` (with the depth it was drawn with, if any) into the history and draws the sharpened
   * result to the screen. Runs after tone mapping, on the finished picture.
   */
  draw(renderer: WebGLRenderer, src: Texture, depth: DepthTexture | null, scale: number, temporal: boolean) {
    const u = this.resolve.uniforms
    const [read, write] = this.hist
    u.tCur.value = src
    u.tHist.value = read.texture
    u.tDepth.value = depth
    u.useDepth.value = depth ? 1 : 0
    u.jit.value.set(this.off[0], this.off[1])
    u.blend.value = temporal && !this.fresh ? historyWeight(scale) : 0
    // The nudged camera drew this frame, so points are found again with the nudged matrix.
    this.camera.updateMatrixWorld()
    u.invViewProj.value.multiplyMatrices(this.camera.projectionMatrix, this.camera.matrixWorldInverse).invert()
    this.quad.material = this.resolve
    renderer.setRenderTarget(write)
    renderer.render(this.scene, this.cam)
    this.hist = [write, read]
    this.sharpen.uniforms.tSrc.value = write.texture
    this.sharpen.uniforms.sharp.value = temporal ? (scale < 1 ? 0.95 : 0.75) : 0.6
    this.quad.material = this.sharpen
    renderer.setRenderTarget(null)
    renderer.render(this.scene, this.cam)
    // Next frame finds each point's last place with this frame's camera, un-nudged.
    this.prevViewProj.multiplyMatrices(this.saved, this.camera.matrixWorldInverse)
    this.fresh = false
  }
  dispose() { for (const t of this.hist) t.dispose(); this.resolve.dispose(); this.sharpen.dispose() }
}
