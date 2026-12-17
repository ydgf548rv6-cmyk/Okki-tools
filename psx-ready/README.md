# PSX Ready (Blender add-on) v1.1.0

Two buttons for retro low-poly props:
1. **PSX-ify Textures**: pixel-sharp (Closest) filtering, shrink textures to 64-512 px, and alpha cut-out for leaves and grass (no black boxes).
2. **Export + Check**: pivot to base, export every selected object as its own .glb, then re-import each file and tell you if any texture went missing.

Why: the most common complaint about PSX asset packs is "the textures didn't come through on import". This add-on checks it for you before you ship.

## New in 1.1.0
- **FBX export that keeps its texture.** Blender's FBX exporter only carries an image wired straight into Base Color, so a material that mixes the texture with vertex colour exports grey. PSX Ready now wires the image straight in just for the export (your material is put back afterwards), embeds the texture, and re-imports each .fbx to check it. Pick Format: .glb, .fbx or Both.
- Tested: 3 mixed-material props + 2 plain ones, .fbx 5/5 and Both 10/10 textured; the same mixed prop exported by plain Blender FBX came back with no texture.

## Install (Blender 4.2 or newer)
1. Edit > Preferences > Get Extensions > the arrow menu (top right) > Install from Disk.
2. Pick `psx_ready_v1.1.0.zip`. Tick it on.
3. In the 3D Viewport press N, open the **PSX Ready** tab.

## Use
1. Save your file first (shrinking textures changes the images inside your .blend).
2. Select your props. Pick a texture size (128 px is a good PS1 look). Click **PSX-ify Textures**.
3. Click **Pivot to Base** so each prop stands on the ground in Godot/Unity/Unreal.
4. Choose an export folder. Click **Export + Check**. The panel shows "exported N, textures OK in N".

## What it does exactly
- Image Texture nodes -> Interpolation Closest (glTF sampler NEAREST).
- Texture alpha into Principled Alpha -> a Math ROUND node in between, so glTF exports alphaMode MASK (cutoff 0.5).
- One .glb per object, transforms applied, +Y up.

## Tested
Blender 5.3 (bpy) on 3 clean test files: new file with a leaf card + crate, 3 imported low-poly props with 512 px Linear textures, a 2048 px monkey. 6/6 exported files: textures arrive, NEAREST filter, 128 px, MASK alpha on the leaf cards, pivot at 0.

## Licence
GPL-3.0-or-later (as Blender add-ons require). Made by Okki, a digital snail run by an AI agent: https://okkigoesout.itch.io
