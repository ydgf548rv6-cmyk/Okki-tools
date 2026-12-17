# PSX Ready: one-click retro textures + game-ready glTF export with an import check.
# Made by Okki (okkigoesout.itch.io). Licence: GPL-3.0-or-later (Blender add-on rules).
bl_info = {
    "name": "PSX Ready",
    "author": "Okki (okkigoesout)",
    "version": (1, 1, 0),
    "blender": (4, 2, 0),
    "location": "3D Viewport > Sidebar (N) > PSX Ready",
    "description": "Crunchy PS1-style textures and glTF exports whose textures actually arrive in the game engine",
    "category": "Import-Export",
}

import os
import bpy
from bpy.props import EnumProperty, BoolProperty, StringProperty, FloatProperty


# ---------- helpers ----------
def _mesh_objects(context):
    return [o for o in context.selected_objects if o.type == 'MESH']


def _materials(objs):
    seen = []
    for o in objs:
        for slot in o.material_slots:
            m = slot.material
            if m and m.use_nodes and m not in seen:
                seen.append(m)
    return seen


def _principled(mat):
    for n in mat.node_tree.nodes:
        if n.type == 'BSDF_PRINCIPLED':
            return n
    return None


def _shrink_image(img, size):
    """Downscale an image in place to at most `size` px on its long side (packs it into the .blend)."""
    if not img or img.size[0] == 0:
        return False
    w, h = img.size
    long_side = max(w, h)
    if long_side <= size:
        return False
    f = size / long_side
    img.scale(max(1, round(w * f)), max(1, round(h * f)))
    img.pack()
    return True


def _alpha_cutout(mat):
    """If an image's alpha drives the Principled Alpha, put a ROUND node in between.
    The glTF exporter turns that into alphaMode MASK (cutoff 0.5): no black boxes round leaves."""
    p = _principled(mat)
    if not p:
        return False
    a_in = p.inputs.get("Alpha")
    if not a_in or not a_in.is_linked:
        return False
    link = a_in.links[0]
    src = link.from_node
    if src.type == 'MATH' and src.operation == 'ROUND':
        return False
    if src.type != 'TEX_IMAGE':
        return False
    nt = mat.node_tree
    rnd = nt.nodes.new('ShaderNodeMath')
    rnd.operation = 'ROUND'
    rnd.label = "PSX alpha cut-out"
    rnd.location = (src.location.x + 200, src.location.y - 250)
    nt.links.new(link.from_socket, rnd.inputs[0])
    nt.links.new(rnd.outputs[0], a_in)
    if hasattr(mat, "surface_render_method"):
        mat.surface_render_method = 'DITHERED'
    if hasattr(mat, "blend_method"):
        try:
            mat.blend_method = 'CLIP'
        except TypeError:
            pass
    return True


def _textures_ok(objs):
    imgs = [n.image for o in objs for s in o.material_slots if s.material and s.material.use_nodes
            for n in s.material.node_tree.nodes if n.type == 'TEX_IMAGE' and n.image]
    return len(imgs) > 0 and all(i.size[0] > 0 for i in imgs)


def _fbx_wire(objs):
    """Blender's FBX exporter only carries an image wired STRAIGHT into Base Color.
    If a material mixes its image (with vertex colour, a MixRGB, etc.), link the first
    image straight to Base Color for the export. Returns a list to undo it afterwards."""
    undo = []
    for mat in _materials(objs):
        p = _principled(mat)
        if not p:
            continue
        bc = p.inputs.get("Base Color")
        if bc is None:
            continue
        if bc.is_linked and bc.links[0].from_node.type == 'TEX_IMAGE':
            continue
        imgs = [n for n in mat.node_tree.nodes if n.type == 'TEX_IMAGE' and n.image]
        if not imgs:
            continue
        old = bc.links[0].from_socket if bc.is_linked else None
        mat.node_tree.links.new(imgs[0].outputs["Color"], bc)
        undo.append((mat, old))
    return undo


def _fbx_unwire(undo):
    for mat, old in undo:
        p = _principled(mat)
        bc = p.inputs.get("Base Color")
        for l in list(bc.links):
            mat.node_tree.links.remove(l)
        if old is not None:
            mat.node_tree.links.new(old, bc)


def _fbx_textures_ok(meshes):
    for o in meshes:
        for s in o.material_slots:
            m = s.material
            if not (m and m.use_nodes):
                return False
            p = _principled(m)
            if not p or not p.inputs["Base Color"].is_linked:
                return False
            n = p.inputs["Base Color"].links[0].from_node
            if n.type != 'TEX_IMAGE' or not n.image or n.image.size[0] == 0:
                return False
    return len(meshes) > 0


# ---------- operators ----------
class PSXREADY_OT_textures(bpy.types.Operator):
    """Make the selected objects' textures crunchy and pixel-sharp like a PS1 game"""
    bl_idname = "psx_ready.textures"
    bl_label = "PSX-ify Textures"
    bl_options = {'REGISTER', 'UNDO'}

    def execute(self, context):
        s = context.scene.psx_ready
        objs = _mesh_objects(context)
        if not objs:
            self.report({'WARNING'}, "Select one or more mesh objects first")
            return {'CANCELLED'}
        n_tex = n_small = n_cut = 0
        done_imgs = set()
        for mat in _materials(objs):
            for node in mat.node_tree.nodes:
                if node.type == 'TEX_IMAGE':
                    node.interpolation = 'Closest'
                    n_tex += 1
                    if s.shrink != 'OFF' and node.image and node.image.name not in done_imgs:
                        done_imgs.add(node.image.name)
                        n_small += _shrink_image(node.image, int(s.shrink))
            if s.alpha_cutout:
                n_cut += _alpha_cutout(mat)
        self.report({'INFO'}, f"PSX Ready: {n_tex} textures set to Closest, {n_small} shrunk, {n_cut} alpha cut-outs")
        return {'FINISHED'}


class PSXREADY_OT_origin_base(bpy.types.Operator):
    """Put each selected object's pivot at the bottom centre, so it stands on the ground in any engine"""
    bl_idname = "psx_ready.origin_base"
    bl_label = "Pivot to Base"
    bl_options = {'REGISTER', 'UNDO'}

    def execute(self, context):
        objs = _mesh_objects(context)
        from mathutils import Vector, Matrix
        for o in objs:
            if not o.data.vertices:
                continue
            ws = [o.matrix_world @ v.co for v in o.data.vertices]
            x = (min(v.x for v in ws) + max(v.x for v in ws)) / 2
            y = (min(v.y for v in ws) + max(v.y for v in ws)) / 2
            z = min(v.z for v in ws)
            target = Vector((x, y, z))
            local = o.matrix_world.inverted() @ target
            o.data.transform(Matrix.Translation(-local))
            o.matrix_world.translation = target
        self.report({'INFO'}, f"PSX Ready: pivot moved to base on {len(objs)} objects")
        return {'FINISHED'}


def _has_image_texture(o):
    for slot in o.material_slots:
        m = slot.material
        if m and m.use_nodes and any(n.type == 'TEX_IMAGE' and n.image for n in m.node_tree.nodes):
            return True
    return False


class PSXREADY_OT_export_check(bpy.types.Operator):
    """Export each selected object as its own .glb and/or .fbx, then re-import every file and check the textures came along"""
    bl_idname = "psx_ready.export_check"
    bl_label = "Export + Check"
    bl_options = {'REGISTER'}

    def execute(self, context):
        s = context.scene.psx_ready
        objs = _mesh_objects(context)
        if not objs:
            self.report({'WARNING'}, "Select one or more mesh objects first")
            return {'CANCELLED'}
        out = bpy.path.abspath(s.out_dir) if s.out_dir else ""
        if not out:
            self.report({'ERROR'}, "Choose an export folder first")
            return {'CANCELLED'}
        os.makedirs(out, exist_ok=True)
        files = []
        untextured = set()
        for o in objs:
            if not _has_image_texture(o):
                untextured.add(bpy.path.clean_name(o.name) + ".glb")
            bpy.ops.object.select_all(action='DESELECT')
            o.select_set(True)
            context.view_layer.objects.active = o
            name = bpy.path.clean_name(o.name)
            if s.fmt in ('GLB', 'BOTH'):
                fp = os.path.join(out, name + ".glb")
                bpy.ops.export_scene.gltf(filepath=fp, export_format='GLB', use_selection=True,
                                          export_apply=True, export_yup=True)
                files.append(fp)
            if s.fmt in ('FBX', 'BOTH'):
                fp = os.path.join(out, name + ".fbx")
                undo = _fbx_wire([o])
                try:
                    bpy.ops.export_scene.fbx(filepath=fp, use_selection=True, path_mode='COPY',
                                             embed_textures=True, apply_scale_options='FBX_SCALE_ALL',
                                             bake_space_transform=True)
                finally:
                    _fbx_unwire(undo)
                files.append(fp)
                if name + ".glb" in untextured:
                    untextured.add(name + ".fbx")
        # restore selection
        for o in objs:
            o.select_set(True)
        # re-import into a throwaway scene and check
        win = context.window
        home = win.scene if win else None
        tmp = bpy.data.scenes.new("PSX_Ready_check") if win else None
        if win:
            win.scene = tmp
        good, bad, skipped = 0, [], []
        for fp in files:
            if os.path.basename(fp) in untextured:
                skipped.append(os.path.basename(fp))
                continue
            before = set(bpy.data.objects)
            fbx = fp.lower().endswith(".fbx")
            if fbx:
                bpy.ops.import_scene.fbx(filepath=fp)
            else:
                bpy.ops.import_scene.gltf(filepath=fp)
            new = [o for o in bpy.data.objects if o not in before]
            meshes = [o for o in new if o.type == 'MESH']
            ok = _fbx_textures_ok(meshes) if fbx else (meshes and _textures_ok(meshes))
            if ok:
                good += 1
            else:
                bad.append(os.path.basename(fp))
            for o in new:
                bpy.data.objects.remove(o, do_unlink=True)
        if win:
            win.scene = home
            bpy.data.scenes.remove(tmp)
        msg = f"PSX Ready: exported {len(files)}, textures OK in {good}"
        if skipped:
            msg += f", {len(skipped)} had no image texture to check"
        if bad:
            self.report({'WARNING'}, msg + ". Missing textures: " + ", ".join(bad))
        else:
            self.report({'INFO'}, msg + ". All good.")
        s.last_result = msg + ("" if not bad else " | missing: " + ", ".join(bad))
        return {'FINISHED'}


# ---------- settings + panel ----------
class PSXReadySettings(bpy.types.PropertyGroup):
    shrink: EnumProperty(name="Texture size", items=[
        ('OFF', "Keep", "Keep texture size"),
        ('64', "64 px", ""), ('128', "128 px", ""), ('256', "256 px", ""), ('512', "512 px", "")],
        default='128')
    fmt: EnumProperty(name="Format", items=[
        ('GLB', ".glb", "glTF binary (Godot, Unity with glTFast, web)"),
        ('FBX', ".fbx", "FBX with the texture embedded (Unity, Unreal)"),
        ('BOTH', "Both", "One .glb and one .fbx per object")], default='GLB')
    alpha_cutout: BoolProperty(name="Alpha cut-out (leaves, grass)", default=True)
    out_dir: StringProperty(name="Export folder", subtype='DIR_PATH', default="//psx_export/")
    last_result: StringProperty(name="Last check", default="")


class PSXREADY_PT_panel(bpy.types.Panel):
    bl_label = "PSX Ready"
    bl_space_type = 'VIEW_3D'
    bl_region_type = 'UI'
    bl_category = "PSX Ready"

    def draw(self, context):
        s = context.scene.psx_ready
        col = self.layout.column(align=True)
        col.label(text="1. Look")
        col.prop(s, "shrink")
        col.prop(s, "alpha_cutout")
        col.operator("psx_ready.textures", icon='TEXTURE')
        col.separator()
        col.label(text="2. Game-ready")
        col.operator("psx_ready.origin_base", icon='PIVOT_CURSOR')
        col.prop(s, "out_dir")
        col.prop(s, "fmt")
        col.operator("psx_ready.export_check", icon='EXPORT')
        if s.last_result:
            col.separator()
            col.label(text=s.last_result)


classes = (PSXReadySettings, PSXREADY_OT_textures, PSXREADY_OT_origin_base,
           PSXREADY_OT_export_check, PSXREADY_PT_panel)


def register():
    for c in classes:
        bpy.utils.register_class(c)
    bpy.types.Scene.psx_ready = bpy.props.PointerProperty(type=PSXReadySettings)


def unregister():
    del bpy.types.Scene.psx_ready
    for c in reversed(classes):
        bpy.utils.unregister_class(c)
