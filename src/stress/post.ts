// Screen effects that make the city look richer and also cost the graphics card a lot: ambient occlusion (soft shading
// in corners and under things) and bloom (glow round lights). They switch on at higher load levels.
import type { PerspectiveCamera, Scene, WebGLRenderer } from "three"
import { EffectComposer } from "three/examples/jsm/postprocessing/EffectComposer.js"
import { GTAOPass } from "three/examples/jsm/postprocessing/GTAOPass.js"
import { OutputPass } from "three/examples/jsm/postprocessing/OutputPass.js"
import { RenderPass } from "three/examples/jsm/postprocessing/RenderPass.js"
import { UnrealBloomPass } from "three/examples/jsm/postprocessing/UnrealBloomPass.js"
import { Vector2 } from "three"

export interface Effects {
  /** Draws a frame: through the effects when any is on, straight to the screen otherwise. */
  render(): void
  setSize(w: number, h: number, pixelRatio: number): void
  /** Which effects this load level uses. */
  setLevel(ao: boolean, bloom: boolean): void
}

export function createEffects(renderer: WebGLRenderer, scene: Scene, camera: PerspectiveCamera): Effects {
  const composer = new EffectComposer(renderer)
  const base = new RenderPass(scene, camera)
  const ao = new GTAOPass(scene, camera, 1, 1)
  ao.output = GTAOPass.OUTPUT.Default
  const bloom = new UnrealBloomPass(new Vector2(1, 1), 0.45, 0.6, 0.85)
  const out = new OutputPass()
  composer.addPass(base); composer.addPass(ao); composer.addPass(bloom); composer.addPass(out)
  ao.enabled = false; bloom.enabled = false
  let any = false
  return {
    render() { if (any) composer.render(); else renderer.render(scene, camera) },
    setSize(w, h, pr) { composer.setPixelRatio(pr); composer.setSize(w, h) },
    setLevel(a, b) { ao.enabled = a; bloom.enabled = b; any = a || b },
  }
}
