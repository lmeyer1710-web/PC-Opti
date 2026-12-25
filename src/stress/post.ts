// Screen effects that make the city look richer and also cost the graphics card a lot: ambient occlusion (soft shading
// in corners and under things) and bloom (glow round lights). They switch on at higher load levels.
import type { PerspectiveCamera, Scene, WebGLRenderer } from "three"
import { EffectComposer } from "three/examples/jsm/postprocessing/EffectComposer.js"
import { GTAOPass } from "three/examples/jsm/postprocessing/GTAOPass.js"
import { OutputPass } from "three/examples/jsm/postprocessing/OutputPass.js"
import { RenderPass } from "three/examples/jsm/postprocessing/RenderPass.js"
import { UnrealBloomPass } from "three/examples/jsm/postprocessing/UnrealBloomPass.js"
import { ShaderPass } from "three/examples/jsm/postprocessing/ShaderPass.js"
import { Vector2 } from "three"

export interface Effects {
  /** Draws a frame: through the effects when any is on, straight to the screen otherwise. */
  render(): void
  setSize(w: number, h: number, pixelRatio: number): void
  /** Which effects this load level uses. */
  setLevel(ao: boolean, bloom: boolean): void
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

export function createEffects(renderer: WebGLRenderer, scene: Scene, camera: PerspectiveCamera): Effects {
  const composer = new EffectComposer(renderer)
  const base = new RenderPass(scene, camera)
  const ao = new GTAOPass(scene, camera, 1, 1)
  ao.output = GTAOPass.OUTPUT.Default
  const bloom = new UnrealBloomPass(new Vector2(1, 1), 0.45, 0.6, 0.85)
  const out = new OutputPass()
  const grade = new ShaderPass(GradeShader)
  composer.addPass(base); composer.addPass(ao); composer.addPass(bloom); composer.addPass(out); composer.addPass(grade)
  ao.enabled = false; bloom.enabled = false; grade.enabled = false
  let any = false
  const t0 = performance.now()
  return {
    render() { grade.uniforms.time.value = ((performance.now() - t0) / 1000) % 100; if (any) composer.render(); else renderer.render(scene, camera) },
    setSize(w, h, pr) { composer.setPixelRatio(pr); composer.setSize(w, h) },
    setLevel(a, b) { ao.enabled = a; bloom.enabled = b; any = a || b || grade.enabled },
    setGrade(on) { grade.enabled = on; any = ao.enabled || bloom.enabled || on },
  }
}
