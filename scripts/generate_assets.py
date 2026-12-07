import bpy
import bmesh
import math
import os
from mathutils import Vector

OUT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "assets", "models"))
os.makedirs(OUT_DIR, exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name, color, roughness=0.42, metallic=0.05, emission=None):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 1.6
    return mat


def add_beveled_box(name, size, location, mat, bevel=0.06, segments=2):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=location)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = (size[0], size[1], size[2])
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0.0:
        mod = obj.modifiers.new(name="Bevel", type="BEVEL")
        mod.width = bevel
        mod.segments = segments
        mod.limit_method = "ANGLE"
        bpy.ops.object.modifier_apply(modifier=mod.name)
    obj.data.materials.append(mat)
    for p in obj.data.polygons:
        p.use_smooth = True
    return obj


def add_cylinder(name, radius, depth, location, rotation, mat, verts=18):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=verts, radius=radius, depth=depth, location=location, rotation=rotation
    )
    obj = bpy.context.active_object
    obj.name = name
    obj.data.materials.append(mat)
    for p in obj.data.polygons:
        p.use_smooth = True
    return obj


def add_roof_arrow(y_pos, z_pos, scale, mat):
    """Add a crisp forward-pointing arrow (+Y in Blender -> -Z forward in Godot glTF)."""
    # Note: In Blender -> Godot glTF export (+Y up in Godot):
    # Blender -Y maps to Godot +Z, Blender +Y maps to Godot -Z (forward!).
    # Wait: let's verify standard Blender glTF export axis mapping:
    # Blender X -> glTF X
    # Blender Y -> glTF -Z (so Blender +Y = Godot -Z = standard Godot forward!)
    # Blender Z -> glTF Y (up!)
    # So building vehicles facing +Y in Blender makes them face -Z (Transform3D forward) in Godot!
    mesh = bpy.data.meshes.new("ArrowMesh")
    bm = bmesh.new()
    s = scale
    # Arrow polygon in XY plane pointing toward +Y
    pts = [
        (-0.14 * s, -0.36 * s),
        (0.14 * s, -0.36 * s),
        (0.14 * s, 0.04 * s),
        (0.34 * s, 0.04 * s),
        (0.0, 0.42 * s),
        (-0.34 * s, 0.04 * s),
        (-0.14 * s, 0.04 * s),
    ]
    h = 0.035
    bottom_verts = [bm.verts.new((x, y + y_pos, z_pos)) for x, y in pts]
    top_verts = [bm.verts.new((x, y + y_pos, z_pos + h)) for x, y in pts]
    bm.faces.new(list(reversed(bottom_verts)))
    bm.faces.new(top_verts)
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([bottom_verts[i], bottom_verts[j], top_verts[j], top_verts[i]])
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("RoofArrow", mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    return obj


def export_glb(filename):
    path = os.path.join(OUT_DIR, filename)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        export_materials="EXPORT",
        export_yup=True,
    )
    print(f"Exported {path}")


def build_vehicle(filename, length, width, body_h, cabin_len, cabin_y, wheel_ys, window_count=2):
    clear_scene()
    body_mat = make_mat("BodyMat", (0.95, 0.28, 0.28), roughness=0.32, metallic=0.08)
    roof_mat = make_mat("RoofMat", (0.97, 0.97, 0.98), roughness=0.38, metallic=0.02)
    glass_mat = make_mat("GlassMat", (0.14, 0.22, 0.32), roughness=0.12, metallic=0.25)
    tire_mat = make_mat("TireMat", (0.12, 0.12, 0.14), roughness=0.78, metallic=0.0)
    rim_mat = make_mat("RimMat", (0.85, 0.87, 0.90), roughness=0.30, metallic=0.5)
    bumper_mat = make_mat("BumperMat", (0.24, 0.26, 0.30), roughness=0.55, metallic=0.1)
    headlight_mat = make_mat("HeadlightMat", (1.0, 0.96, 0.78), roughness=0.2, emission=(1.0, 0.95, 0.7))
    taillight_mat = make_mat("TaillightMat", (0.95, 0.15, 0.15), roughness=0.25, emission=(0.9, 0.1, 0.1))
    arrow_mat = make_mat("ArrowMat", (1.0, 1.0, 1.0), roughness=0.35, emission=(0.95, 0.95, 0.95))

    wheel_r = 0.22
    chassis_z = wheel_r + body_h * 0.5 - 0.04

    # Main lower body
    add_beveled_box("Body", (width, length, body_h), (0, 0, chassis_z), body_mat, bevel=0.09, segments=3)

    # Upper cabin / greenhouse
    cabin_h = 0.42 if window_count <= 2 else 0.48
    cabin_w = width * 0.90
    cabin_z = wheel_r + body_h - 0.06 + cabin_h * 0.5
    add_beveled_box("Cabin", (cabin_w, cabin_len, cabin_h), (0, cabin_y, cabin_z), body_mat, bevel=0.07, segments=3)

    # White roof cap for toy clarity
    roof_z = wheel_r + body_h - 0.06 + cabin_h + 0.02
    add_beveled_box("RoofCap", (cabin_w * 0.90, cabin_len * 0.92, 0.07), (0, cabin_y, roof_z), roof_mat, bevel=0.025, segments=2)

    # Front windshield (+Y) & Rear window (-Y)
    add_beveled_box(
        "FrontWindshield",
        (cabin_w * 0.84, 0.08, cabin_h * 0.68),
        (0, cabin_y + cabin_len * 0.48, cabin_z + 0.01),
        glass_mat,
        bevel=0.015,
    )
    add_beveled_box(
        "RearWindshield",
        (cabin_w * 0.80, 0.08, cabin_h * 0.60),
        (0, cabin_y - cabin_len * 0.48, cabin_z + 0.01),
        glass_mat,
        bevel=0.015,
    )

    # Side windows
    win_span = cabin_len * 0.78
    gap = 0.08
    seg_len = (win_span - gap * (window_count - 1)) / window_count
    start_y = cabin_y - win_span * 0.5 + seg_len * 0.5
    for i in range(window_count):
        wy = start_y + i * (seg_len + gap)
        add_beveled_box(
            f"SideWin_{i}",
            (cabin_w + 0.04, seg_len, cabin_h * 0.62),
            (0, wy, cabin_z + 0.02),
            glass_mat,
            bevel=0.015,
        )

    # Bumpers
    add_beveled_box("FrontBumper", (width * 0.94, 0.12, 0.14), (0, length * 0.5 + 0.01, wheel_r + 0.06), bumper_mat, bevel=0.03)
    add_beveled_box("RearBumper", (width * 0.94, 0.12, 0.14), (0, -length * 0.5 - 0.01, wheel_r + 0.06), bumper_mat, bevel=0.03)

    # Headlights (+Y) & Taillights (-Y)
    for side in (-1, 1):
        hx = side * width * 0.32
        add_beveled_box(f"Headlight_{side}", (0.18, 0.07, 0.12), (hx, length * 0.5 + 0.01, wheel_r + 0.24), headlight_mat, bevel=0.02)
        add_beveled_box(f"Taillight_{side}", (0.18, 0.07, 0.11), (hx, -length * 0.5 - 0.01, wheel_r + 0.24), taillight_mat, bevel=0.02)

    # Wheels
    for idx, wy in enumerate(wheel_ys):
        for side in (-1, 1):
            wx = side * (width * 0.48)
            add_cylinder(
                f"Tire_{idx}_{side}",
                wheel_r,
                0.15,
                (wx, wy, wheel_r),
                (0, math.pi * 0.5, 0),
                tire_mat,
            )
            add_cylinder(
                f"Rim_{idx}_{side}",
                wheel_r * 0.54,
                0.17,
                (wx, wy, wheel_r),
                (0, math.pi * 0.5, 0),
                rim_mat,
            )

    # Crisp directional arrow on roof pointing toward +Y (Godot -Z forward)
    add_roof_arrow(cabin_y, roof_z + 0.035, scale=0.82, mat=arrow_mat)

    export_glb(filename)


def build_passenger():
    clear_scene()
    shirt_mat = make_mat("ShirtMat", (0.25, 0.55, 0.95), roughness=0.34, metallic=0.04)
    skin_mat = make_mat("SkinMat", (0.98, 0.84, 0.72), roughness=0.50)
    shoe_mat = make_mat("ShoeMat", (0.20, 0.22, 0.26), roughness=0.65)

    # Chunky toy feet
    for side in (-1, 1):
        add_beveled_box(f"Shoe_{side}", (0.14, 0.18, 0.10), (side * 0.09, 0.02, 0.05), shoe_mat, bevel=0.03)

    # Chunky candy-colored torso
    bpy.ops.mesh.primitive_cylinder_add(vertices=18, radius=0.22, depth=0.38, location=(0, 0, 0.29))
    torso = bpy.context.active_object
    torso.name = "Torso"
    torso.data.materials.append(shirt_mat)
    for p in torso.data.polygons:
        p.use_smooth = True

    # Rounded shoulders
    bpy.ops.mesh.primitive_uv_sphere_add(segments=18, ring_count=12, radius=0.22, location=(0, 0, 0.48))
    sh = bpy.context.active_object
    sh.scale = (1.0, 0.95, 0.58)
    bpy.ops.object.transform_apply(scale=True)
    sh.data.materials.append(shirt_mat)
    for p in sh.data.polygons:
        p.use_smooth = True

    # Cute arms
    for side in (-1, 1):
        add_cylinder(f"Arm_{side}", 0.06, 0.26, (side * 0.24, 0, 0.34), (0, side * 0.22, 0), shirt_mat, verts=12)

    # Head with vibrant color-matched helmet/beanie so top-down view reads as bold color blocks!
    bpy.ops.mesh.primitive_uv_sphere_add(segments=18, ring_count=12, radius=0.205, location=(0, 0, 0.72))
    head = bpy.context.active_object
    head.name = "Head"
    head.data.materials.append(shirt_mat)
    for p in head.data.polygons:
        p.use_smooth = True

    # Subtle cute face peeking out in front (+Y in Blender -> -Z forward in Godot)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=14, ring_count=10, radius=0.145, location=(0, 0.09, 0.69))
    face = bpy.context.active_object
    face.name = "Face"
    face.scale = (0.95, 0.68, 0.82)
    bpy.ops.object.transform_apply(scale=True)
    face.data.materials.append(skin_mat)
    for p in face.data.polygons:
        p.use_smooth = True

    export_glb("passenger.glb")


def build_tree():
    clear_scene()
    trunk_mat = make_mat("TrunkMat", (0.48, 0.31, 0.18), roughness=0.8)
    leaf1_mat = make_mat("LeafMat1", (0.26, 0.66, 0.30), roughness=0.7)
    leaf2_mat = make_mat("LeafMat2", (0.34, 0.74, 0.34), roughness=0.7)

    add_cylinder("Trunk", 0.13, 0.9, (0, 0, 0.45), (0, 0, 0), trunk_mat, verts=10)
    for idx, (loc, r, mat) in enumerate([
        ((0, 0, 1.15), 0.56, leaf1_mat),
        ((0.24, 0.14, 0.98), 0.38, leaf2_mat),
        ((-0.22, -0.12, 1.02), 0.40, leaf2_mat),
        ((0.0, 0.04, 1.55), 0.36, leaf2_mat),
    ]):
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=r, location=loc)
        obj = bpy.context.active_object
        obj.name = f"Foliage_{idx}"
        obj.data.materials.append(mat)
        for p in obj.data.polygons:
            p.use_smooth = False

    export_glb("prop_tree.glb")


def build_bus_stop_sign():
    clear_scene()
    pole_mat = make_mat("PoleMat", (0.72, 0.75, 0.80), roughness=0.35, metallic=0.6)
    sign_mat = make_mat("SignMat", (0.14, 0.48, 0.92), roughness=0.35)
    trim_mat = make_mat("TrimMat", (0.98, 0.98, 0.98), roughness=0.35)

    add_cylinder("Pole", 0.055, 1.65, (0, 0, 0.825), (0, 0, 0), pole_mat, verts=12)
    add_cylinder("Base", 0.16, 0.08, (0, 0, 0.04), (0, 0, 0), pole_mat, verts=12)
    add_beveled_box("SignBoard", (0.48, 0.07, 0.48), (0, 0, 1.55), sign_mat, bevel=0.02)
    add_beveled_box("SignTrim", (0.34, 0.09, 0.24), (0, 0, 1.55), trim_mat, bevel=0.015)

    export_glb("prop_sign.glb")


if __name__ == "__main__":
    # 4-seat compact van/car (fits 2 grid units cleanly: grid cell = 1.15u -> 2 cells = 2.30u)
    build_vehicle(
        "car.glb",
        length=1.88,
        width=0.92,
        body_h=0.44,
        cabin_len=1.06,
        cabin_y=-0.10,
        wheel_ys=[-0.54, 0.54],
        window_count=2,
    )
    # 6-seat minibus (fits 2 grid units cleanly, taller & boxier)
    build_vehicle(
        "minibus.glb",
        length=2.04,
        width=0.96,
        body_h=0.52,
        cabin_len=1.64,
        cabin_y=-0.04,
        wheel_ys=[-0.60, 0.60],
        window_count=3,
    )
    # 10-seat full city bus (fits 3 grid units cleanly: 3 cells = 3.45u)
    build_vehicle(
        "bus.glb",
        length=3.12,
        width=0.98,
        body_h=0.58,
        cabin_len=2.84,
        cabin_y=0.0,
        wheel_ys=[-0.98, 0.98],
        window_count=5,
    )
    build_passenger()
    build_tree()
    build_bus_stop_sign()
    print("ALL BLENDER ASSETS GENERATED SUCCESSFULLY!")
