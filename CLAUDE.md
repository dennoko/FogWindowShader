# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

A single Unity surface-effect shader (`Shader/FogWindow.shader`, `Shader "Custom/FogWindow"`) for VRChat avatars/worlds. It fakes a window looking out onto a parallax sky scene without any real geometry behind the glass. There is no build system, test suite, or package manifest — the shader is compiled by the host Unity project (`lilToon_Extension_v2`) that contains this folder under `Assets/`. Iterate by editing the `.shader` and reloading in the Unity editor / VRChat; there are no CLI commands to run.

Authoritative design intent lives in `Docs/Impl/requirements.md` (Japanese). Keep the shader and that spec in sync — when behavior changes, update the doc.

## Architecture

Single ForwardBase pass, Opaque, `target 3.0`. The whole effect is computed in the fragment shader on one flat polygon (no real depth/overdraw, avoids avatar clipping bugs).

**Layer compositing** — the scene is built back-to-front with `lerp` alpha blends in `frag`, in this order: Sky gradient (math) → Layer 1 Sun/Moon → Layer 2 Clouds → Layer 3 Mid scenery → Layer 4 Near plants → glass specular on top. Each textured layer is a `_*Tex` + `_*Color` tint + `_*Depth` parallax pair.

**Two core techniques, both in the fragment shader:**

1. **Central-1/3 slide parallax (anti-streaking)** — `SampleLayer()` maps window UV `0..1` into the texture's central third (`uv/3 + 1/3`), then offsets by a parallax amount derived from the tangent-space view direction (`vDir.xy / vDir.z`, computed per-layer as `paraDir * _*Depth`). Looking at an angle slides hidden outer thirds into view. Any sample landing outside `[0,1]` has its alpha forced to 0 via a `step`-based mask — this is what prevents edge clamp/tiling streaks, so preserve it in any change to sampling.

2. **Vertex shader builds the TBN basis** and projects view + light directions into tangent space (`viewDirTS`, `lightDirTS`). Parallax and glass specular both operate in tangent space; the fragment shader works from these interpolated vectors rather than recomputing world-space geometry.

**Dynamic effects** are pure UV math, no vertex displacement: clouds add `_CloudSpeed.xy * _Time.y` as a constant scroll; plants add a `sin(_Time.y * _WindSpeed + ...)` horizontal sway scaled by `saturate(uv.y)` so the base (uv.y=0) stays anchored and the top sways most. The glass `_GlassNormal` slightly refracts the parallax direction and drives a Blinn-Phong-style specular highlight.

When adding a layer or property: add the `Properties` entry, the matching `CGPROGRAM` uniform declaration, and a `lerp` block in `frag` placed correctly in the back-to-front order. Route any new textured sampling through `SampleLayer()` to keep the central-1/3 mask behavior.
