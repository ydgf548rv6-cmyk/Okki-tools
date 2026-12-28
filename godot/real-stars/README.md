# Real Stars for Godot 4

![The southern sky over Sydney with the constellation lines and the Milky Way](../media/real-stars.jpg)

The real night sky for your game: 5,044 stars in their true places, for any date and any spot on Earth. Point at a star and the script tells you its name.

- 468 stars with a proper name, no name twice; the others have their catalogue name
- 88 constellations: lines, names and the official borders
- the Milky Way as a soft glow
- one node, plain GDScript, nothing to switch on in the project settings
- a pixel look for retro games

Not in it: the Moon, the planets, clouds, and the colour of the sky itself. You need a normal (perspective) camera; orthogonal cameras see no stars.

## Try it

Open this folder as a project in Godot 4.3 or newer and press F5. You stand on a hill. Look around with the mouse and zoom with the wheel.

| Key | |
|---|---|
| F | a small game: find the star it asks for |
| 1 to 5 | another place on Earth |
| Space | make time run |
| C, V, N | constellation lines, constellation names, star names |
| P | pixel look |
| Esc | free the mouse |

## Put it in your game

1. Copy the folder `addons/okki_real_stars` into the `addons` folder of your project.
2. Your 3D scene needs a Camera3D and a WorldEnvironment with a dark sky. For the look of the demo: background Sky with a ProceduralSkyMaterial, sky top colour `#050813`, sky horizon colour `#1a2645`, ground colours just as dark; ambient light from Color, `#4d66ad`, energy 1.7. A plain, almost black background works too; there the Milky Way looks better at 0.5.
3. Add a node: search for **RealStars**. If it is not in the list yet, reload the project once.
4. Set Latitude, Longitude and Utc in the Inspector. The stars show in the editor too: tilt the view up to the sky.
5. In the game, look up and to the south (+Z). With the start settings Orion stands there.

In the world, -Z is north and +X is east. Is north somewhere else in your level? Turn the RealStars node around Y. Its position and size do not matter.

At first you get only stars and the Milky Way. The rest is in the Inspector, and in code:

| Setting | |
|---|---|
| `show_lines`, `show_constellation_names`, `show_star_names` | the drawings and the names |
| `highlight_constellation` | light up one figure, for example `"Orion"` |
| `brightness`, `star_size`, `twinkle`, `milky_way` | how the sky looks |
| `magnitude_limit` | faintest star: 6 far from any city, 2.5 above a city |
| `horizon_fade` | how high above the horizon the stars fade out |
| `pixel_look` | hard square stars, best in a low-resolution game (320 x 180 or so); make `name_size` larger there |

## Which star does the player look at?

Put this on any node. Set both slots in the Inspector.

```gdscript
extends Node

@export var stars: RealStars
@export var camera: Camera3D

var last := ""

func _process(_delta):
	var star = stars.get_star_from_camera(camera, 2.0, 4.0)
	var seen = ""
	if not star.is_empty() and star.altitude > 0.0:
		seen = star.name
	if seen != last:
		last = seen
		print(seen)
```

The 2.0 is how many degrees the player may point beside it. The 4.0 is the faintest star that counts. Leave it out and you also get the thousands of faint stars, most of them with only a number.

A star is a Dictionary with `name`, `designation` (α Orionis), `constellation`, `hip` (its Hipparcos number), `magnitude` (lower is brighter), `altitude` and `azimuth` in degrees, `direction` in the world, and `angle` (how far you point beside it).

The script does not know your hills and walls. To know if one is in the way, cast a ray along `star.direction`.

## More questions you can ask

Loose examples, not one script. `direction` is any direction in the world, for example `-camera.global_basis.z`.

```gdscript
stars.get_star("Sirius").direction          # where to look for it
stars.get_star("Sirius").altitude           # below 0 = not up now
stars.get_star_at(direction, 3.0, 2.5)      # within 3 degrees, magnitude 2.5 or brighter
stars.get_constellation_at(direction).name  # every spot in the sky has one
stars.get_constellation_direction("Orion")
stars.get_star_names()                      # all 468, brightest first
stars.get_sun_direction()                   # where the Sun is, also at night
```

## Time

Loose examples again. Use one of these, for example in `_ready()`.

```gdscript
stars.utc = "2026-12-31 22:00:00"
stars.set_local_time(2026, 12, 31, 23.0, 1.0)  # 23:00 where clocks run 1 hour ahead of UTC
stars.set_time_to_now()
stars.time_speed = 1440.0                      # one day per minute
```

## Day and night

The stars do not know if it is day. This script fades them, turns your DirectionalLight3D with the real Sun, and paints a plain sky colour (it replaces the sky you have). Put it on any node and set the three slots.

```gdscript
extends Node

@export var stars: RealStars
@export var sun: DirectionalLight3D
@export var world: WorldEnvironment

func _process(_delta):
	var direction = stars.get_sun_direction()
	var height = stars.get_altitude(direction) # degrees above the horizon
	stars.brightness = clampf(remap(height, -4.0, -14.0, 0.0, 1.0), 0.0, 1.0)
	sun.look_at(sun.global_position - direction, Vector3.RIGHT)
	sun.light_energy = clampf(remap(height, -2.0, 8.0, 0.0, 1.0), 0.0, 1.0)
	var day = clampf(remap(height, -10.0, 8.0, 0.0, 1.0), 0.0, 1.0)
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.01, 0.015, 0.04).lerp(Color(0.4, 0.62, 0.9), day)
```

## How true is it?

Checked against the astronomy program Astropy: 30 bright stars, 5 places on Earth, 5 dates from 2000 to 2027. Largest difference: 0.03 degrees. That is a sixteenth of the width of the full Moon. The Sun: 0.01 degrees, 7 dates. The slow turn of the Earth's axis is counted. The bending of light near the horizon is not, and neither is the own movement of the stars: in the years 1800 and 2200 a few are 0.1 to 0.2 degrees off.

## Good to know

- Stars sit just inside the camera's `far` distance (at most 90 km, count on 60 km with Compatibility), so things in your level hide them. Plain see-through glass, smoke and water are drawn over them. Materials that read the screen (refraction, `hint_screen_texture`) do not see the stars behind them: a Godot limit for everything see-through. Anything beyond that distance does not hide them.
- Fog in the WorldEnvironment does not cover the stars. Lower `brightness` for a foggy night.
- Split screen: one RealStars node is enough for all players in the same world. Put one player's camera in its Camera slot. The written names are right for that player only.
- With TAA on, faint stars get dimmer while the camera turns.
- The sky also follows the camera and the settings while the game is paused. `time_speed` waits.
- Tested in Godot 4.3 and 4.6 on Linux, with the Compatibility and Forward+ renderers, on a computer without a graphics card. Not tested: phones, web and VR.
- Asking for a star costs about half a millisecond. Once per frame is fine, hundreds of times is not.

## Licence

Code and demo: CC0, no credit needed. The star data comes from d3-celestial by Olaf Frohn under the BSD 3-Clause licence: keep `LICENSES.txt` with the addon and put its text in your game's credits or in a file next to the game.

The code was written with the help of AI. No AI pictures.

More from Okki: https://okkigoesout.itch.io/psx-skyboxes-8-free-retro-skies (free retro skies), https://okkigoesout.itch.io/free-psx-forest-props-sample (free props and a tool that makes painted forests solid).
