# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

A single Unity surface-effect shader (`Shader/FogWindow.shader`, `Shader "Custom/FogWindow"`) for VRChat avatars/worlds. It fakes a window looking out onto a parallax sky scene without any real geometry behind the glass. There is no build system, test suite, or package manifest — the shader is compiled by the host Unity project (`lilToon_Extension_v2`) that contains this folder under `Assets/`. Iterate by editing the `.shader` and reloading in the Unity editor / VRChat; there are no CLI commands to run.

Authoritative design intent lives in `Docs/Impl/requirements.md` (Japanese). Keep the shader and that spec in sync — when behavior changes, update the doc.

## Architecture

Single ForwardBase pass, Opaque, `target 3.0`. The whole effect is computed in the fragment shader on one flat polygon (no real depth/overdraw, avoids avatar clipping bugs).

**Layer compositing** — the scene is built back-to-front with `lerp` alpha blends in `frag`, in this order: Sky/Ground gradient (math) → Layer 1 Sun/Moon → Layer 2 Clouds Far → Layer 2b Clouds Near → Layer 3 Mid scenery → glass specular on top. Each textured layer is a `_*Tex` + `_*Color` tint + `_*Depth` parallax pair.

The **base gradient** is two stacked vertical gradients split at `_HorizonHeight` (window UV.y): above it the Sky gradient runs `_SkyBottomColor` (at the horizon) → `_SkyTopColor` (top); below it the Ground gradient runs `_GroundBottomColor` (bottom) → `_GroundTopColor` (at the horizon). The two meet where Sky Bottom touches Ground Top.

**Two core techniques, both in the fragment shader:**

1. **Central-1/3 slide parallax** — `SampleLayer()` maps window UV `0..1` into the texture's central third (`uv/3 + 1/3`), then offsets by a parallax amount derived from the tangent-space view direction (`vDir.xy / vDir.z`, computed per-layer as `paraDir * _*Depth`). Looking at an angle slides hidden outer thirds into view. **Tiling is horizontal-only:** the U axis wraps via texture **Wrap (Repeat)** so scenery never cuts off when looking left/right (textures must be imported with Wrap Mode = Repeat), but the V axis is masked — any sample with `texUV.y` outside `[0,1]` gets alpha 0, so vertical repeats are suppressed and the Sky Base gradient fills above/below instead (vertical tiling looks unnatural). The two cloud layers (Layer 2 / 2b) bypass the central-1/3 crop entirely: they map full window UV `0..1` to the full texture and tile horizontally, with the same vertical alpha mask, so their parallax is multiplied by `3.0` to match the depth scale of the `uv/3` layers (a `uv/3` slice is 1/3 as wide, so a given depth shifts it 3× farther in window units). The two cloud layers are identical in technique but carry independent `_CloudDepth`/`_Cloud2Depth` and `_CloudSpeed`/`_Cloud2Speed` so they drift at different rates for a layered-sky feel.

2. **Vertex shader builds the TBN basis** and projects view + light directions into tangent space (`viewDirTS`, `lightDirTS`). Parallax and glass specular both operate in tangent space; the fragment shader works from these interpolated vectors rather than recomputing world-space geometry.

**Dynamic effects** are pure UV math, no vertex displacement: both cloud layers add their `_*Speed.xy * _Time.y` as a constant scroll. The glass `_GlassNormal` slightly refracts the parallax direction and drives a Blinn-Phong-style specular highlight.

When adding a layer or property: add the `Properties` entry, the matching `CGPROGRAM` uniform declaration, and a `lerp` block in `frag` placed correctly in the back-to-front order. Route any new textured sampling through `SampleLayer()` to keep the central-1/3 + Wrap-tiling behavior (or follow the clouds layer's full-UV tiling pattern for a repeating background).
