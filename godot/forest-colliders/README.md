# Forest Colliders for Godot 4

![Green shapes are the live colliders near the player](../media/forest-colliders.jpg)

Trees drawn with a MultiMeshInstance3D have no collision. This script gives the trees near your player a solid trunk and moves those bodies along as the player walks. It can also take one tree away (chop) and put it back. Godot 4.3 or newer, CC0.

Copy `addons/forest_colliders` into your project, add a **ForestColliders** node, set Target to your player and add your MultiMeshInstance3D nodes to Sources. All the rest, with code to paste, is in [README.txt](README.txt).

It saves memory and set-up time against one body per tree (measured numbers are in the README.txt), not frames per second.

Code and texts were made with AI.
