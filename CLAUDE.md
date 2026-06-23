# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

A single Unity surface-effect shader (`Shader/FogWindow.shader`, `Shader "Custom/FogWindow"`) for VRChat avatars/worlds. It fakes a window looking out onto a parallax sky scene without any real geometry behind the glass. There is no build system, test suite, or package manifest — the shader is compiled by the host Unity project (`lilToon_Extension_v2`) that contains this folder under `Assets/`. Iterate by editing the `.shader` and reloading in the Unity editor / VRChat; there are no CLI commands to run.

Authoritative design intent lives in `Docs/Impl/requirements.md` (Japanese). Keep the shader and that spec in sync — when behavior changes, update the doc.

## Architecture

Single ForwardBase pass, Opaque, `target 3.0`. The whole effect is computed in the fragment shader on one flat polygon (no real depth/overdraw, avoids avatar clipping bugs).

**Layer compositing** — the scene is built back-to-front with `lerp` alpha blends in `ComposeScene()`, in this order: Sky/Ground gradient (math) → Layer 1 Sun/Moon → 4 Cloud layers (far→near). The four cloud layers all share **one** `_CloudTex` and differ only by their per-layer `_CloudN*` params; the sun is a single `_SunTex` sprite.

**Core model — view-direction panorama sampling (portal).** The window is treated as a portal into an infinitely-far panorama. `frag` computes the tangent-space into-scene direction `S = normalize(-viewDirTS)` (frontal = `(0,0,-1)`) once, then derives azimuth `az = atan2(S.x, -S.z)` (−π..π) and elevation `el = atan2(S.y, length(S.xz))` (−π/2..π/2). Because `az` comes from `atan2` it is **bounded** — this is the whole point of the rewrite: the old central-1/3 method drove parallax by `vDir.xy/vDir.z` (≈ `tanθ`), which diverged at grazing left/right angles and caused hypersensitive motion + visible texture repetition. Each layer maps the angles to panorama UV: `u = 0.5 + az*_PanScale + offset + scroll + depth*tilt.x`, `v = 0.5 + el*_PanScaleV + offset + scroll + depth*tilt.y`, where `tilt = S.xy` (bounded to `[-1,1]`). **U wraps** (texture Wrap Mode = Repeat) so the scene pans 360° continuously with no repeating-tile/wallpaper artifact; **V is masked** — any sample with `v` outside `[0,1]` gets alpha 0 so the Sky Base gradient shows above/below instead. Per-layer depth no longer scales by 3 (no central-1/3 crop anymore); it is a **saturating** parallax coefficient (`depth*tilt`) that separates layers as you tilt the view without ever diverging.

The **base gradient** is two stacked gradients driven by the elevation coordinate `v = 0.5 + el*_PanScaleV` (frontal = 0.5), split at `horizon = 0.5 + _HorizonHeight*0.5`: above it the Sky gradient runs `_SkyBottomColor` (horizon) → `_SkyTopColor` (top); below it the Ground gradient runs `_GroundBottomColor` (bottom) → `_GroundTopColor` (horizon). Looking up/down changes `el` so the horizon slides naturally — the old `_HorizonDepth` parallax param was removed (elevation handles it).

**The vertex shader builds the TBN basis** and projects the view direction into tangent space (`viewDirTS`). All angle math operates in tangent space; the fragment shader works from this interpolated vector rather than recomputing world-space geometry. `ComposeScene(float2 ang, float2 tilt)` takes the already-computed `(az,el)` and `tilt` so the frost-glass blur (`_BlurStrength`/`_BlurRadius`) can offset the angles cheaply (`atan2` runs once per fragment, not per blur sample).

**Dynamic effects** are pure UV math: each cloud layer adds `_CloudNSpeed.xy * _Time.y` (wrapped via `frac`) as a constant scroll.

When adding a layer or property: add the `Properties` entry, the matching `CGPROGRAM` uniform declaration, and a `lerp` block in `ComposeScene` placed correctly in the back-to-front order. Route textured sampling through the panorama-UV pattern in `BlendCloud()` (angle→UV + `depth*tilt` + V-mask + horizontal Wrap), or place a masked sprite by angle like the Sun block. Note **textures must be imported with Wrap Mode = Repeat** for the horizontal 360° pan to be seamless.
