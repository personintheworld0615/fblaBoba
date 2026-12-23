"""Renders the boutique boba-cafe backdrops (mobile 9:16 + desktop 16:9) and
reflection map for the 2.5D boba cup.

  blender -b --factory-startup --python tool/two_d/render_counter.py -- \
      <asset dir> <out dir> [preview|final]

Units are metres. The cup stands at the origin on the counter (z = 0) and uses
the same dimensions as CupGeom in lib/two_d/pearl_sim.dart. The camera numbers
below must match CounterCamera in lib/two_d/glass_cup.dart, because the live
shader ray traces the cup through the exact matching camera.

The cup itself is hidden from the camera. It is only here so its shadow,
amber tea caustics, and reflection land naturally on the counter.
"""

import math
import os
import random
import sys

import bpy
from mathutils import Vector

ASSETS, OUT, QUALITY = sys.argv[sys.argv.index("--") + 1 :][:3]
FINAL = QUALITY == "final"
os.makedirs(OUT, exist_ok=True)

# Desktop / landscape 16:9 camera
LANDSCAPE_CAM = {
    "pitch": math.radians(15.0),
    "dist": 0.66,
    "vfov": math.radians(28.0),
    "target": Vector((0, 0, 0.068)),
    "res": (1600, 900) if FINAL else (1024, 576),
    "file": "plate.png",
    "fstop": 2.4,
}

# Mobile / portrait 9:16 camera — frames the cup heroically in the upper-middle
# so the bottom mobile control card sits over warm counter wood below the cup.
PORTRAIT_CAM = {
    "pitch": math.radians(14.5),
    "dist": 0.64,
    "vfov": math.radians(37.0),
    "target": Vector((0, 0, 0.042)),
    "res": (900, 1600) if FINAL else (576, 1024),
    "file": "plate_mobile.png",
    "fstop": 2.2,
}

WALL_Y = 0.56
FLOOR = 0.145  # rim to inner floor
BASE = 0.008  # thickness of the glass foot
RIM_Z = FLOOR + BASE

random.seed(14)
scene = bpy.context.scene
for obj in list(bpy.data.objects):
    bpy.data.objects.remove(obj)


# --- materials ---------------------------------------------------------------


def principled(name, **inputs):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    for key, value in inputs.items():
        bsdf.inputs[key.replace("_", " ")].default_value = value
    return mat, bsdf


def image(tree, path, non_color=False):
    node = tree.nodes.new("ShaderNodeTexImage")
    node.image = bpy.data.images.load(path)
    if non_color:
        node.image.colorspace_settings.name = "Non-Color"
    return node


def textured(name, folder, scale, rotation=0.0, bump=0.4, tint=None, coat=0.0):
    mat, bsdf = principled(name)
    tree = mat.node_tree
    coords = tree.nodes.new("ShaderNodeTexCoord")
    mapping = tree.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (scale, scale, scale)
    mapping.inputs["Rotation"].default_value = (0, 0, rotation)
    tree.links.new(coords.outputs["Object"], mapping.inputs["Vector"])
    diffuse = image(tree, os.path.join(ASSETS, folder, "Diffuse.jpg"))
    rough = image(tree, os.path.join(ASSETS, folder, "Rough.jpg"), True)
    normal = image(tree, os.path.join(ASSETS, folder, "nor_gl.jpg"), True)
    for node in (diffuse, rough, normal):
        tree.links.new(mapping.outputs["Vector"], node.inputs["Vector"])
    color = diffuse.outputs["Color"]
    if tint:
        curve = tree.nodes.new("ShaderNodeHueSaturation")
        curve.inputs["Hue"].default_value = tint[0]
        curve.inputs["Saturation"].default_value = tint[1]
        curve.inputs["Value"].default_value = tint[2]
        tree.links.new(color, curve.inputs["Color"])
        color = curve.outputs["Color"]
    tree.links.new(color, bsdf.inputs["Base Color"])
    tree.links.new(rough.outputs["Color"], bsdf.inputs["Roughness"])
    nmap = tree.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = bump
    tree.links.new(normal.outputs["Color"], nmap.inputs["Color"])
    tree.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    bsdf.inputs["Coat Weight"].default_value = coat
    bsdf.inputs["Coat Roughness"].default_value = 0.20
    return mat


def link(obj):
    scene.collection.objects.link(obj)
    return obj


def lathe(name, profile, mat, segments=80):
    """Spins (radius, z) points around the z axis."""
    verts, faces = [], []
    n = len(profile)
    for s in range(segments):
        a = s / segments * math.tau
        verts += [(r * math.cos(a), r * math.sin(a), z) for r, z in profile]
    for s in range(segments):
        t = (s + 1) % segments
        for i in range(n - 1):
            faces.append((s * n + i, t * n + i, t * n + i + 1, s * n + i + 1))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(mat)
    obj = link(bpy.data.objects.new(name, mesh))
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=1e-6)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(40))
    obj.select_set(False)
    return obj


def box(name, center, size, mat, bevel=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=center)
    obj = bpy.context.object
    obj.name = name
    obj.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.data.materials.append(mat)
    if bevel:
        mod = obj.modifiers.new("bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 3
    return obj


def emitter(name, center, size, aim, color, strength, shape="PLANE"):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    tree = mat.node_tree
    tree.nodes.clear()
    glow = tree.nodes.new("ShaderNodeEmission")
    glow.inputs["Color"].default_value = (*color, 1)
    glow.inputs["Strength"].default_value = strength
    out = tree.nodes.new("ShaderNodeOutputMaterial")
    tree.links.new(glow.outputs[0], out.inputs["Surface"])
    if shape == "SPHERE":
        bpy.ops.mesh.primitive_uv_sphere_add(radius=size[0], location=center, segments=24, ring_count=16)
        obj = bpy.context.object
        obj.name = name
    else:
        bpy.ops.mesh.primitive_plane_add(size=1, location=center)
        obj = bpy.context.object
        obj.name = name
        obj.scale = (*size, 1)
        if aim is not None:
            obj.rotation_euler = (Vector(center) - Vector(aim)).to_track_quat("Z", "Y").to_euler()
    obj.data.materials.append(mat)
    return obj


# --- counter, artisan vertical kitkat tile backsplash, & walnut cafe shelf ---

oak = textured(
    "oak",
    "oak_veneer_01",
    1.55,
    math.radians(90),
    0.35,
    tint=(0.505, 1.08, 1.02),
    coat=0.32,
)
walnut = textured(
    "walnut",
    "oak_veneer_01",
    1.8,
    0.0,
    0.4,
    tint=(0.49, 1.15, 0.52),
    coat=0.35,
)
counter = box("counter", (0, 0, -0.02), (3.2, 1.9, 0.04), oak)

# Warm limewash plaster upper wall
plaster = textured(
    "plaster",
    "beige_wall_001",
    0.75,
    0,
    0.45,
    tint=(0.505, 0.78, 1.38),
)
box("wall", (0, WALL_Y + 0.05, 0.9), (4.0, 0.06, 2.2), plaster)

# Warm sand grout backing behind vertical artisan kitkat tiles
grout, _ = principled("grout", Base_Color=(0.60, 0.53, 0.44, 1), Roughness=0.88)
TILE_TOP_Z = 0.172
box("grout", (0, WALL_Y + 0.014, TILE_TOP_Z / 2), (3.4, 0.012, TILE_TOP_Z + 0.01), grout)

# Hand-glazed vertical finger/kitkat ceramic tiles in warm cream, oat, and matcha-sage
glaze_colors = [
    (0.86, 0.80, 0.70),  # warm oat cream
    (0.80, 0.73, 0.62),  # toasted almond
    (0.90, 0.86, 0.78),  # milk foam ivory
    (0.56, 0.65, 0.53),  # artisan matcha-sage accent
    (0.66, 0.71, 0.61),  # celadon sage
]
glaze_weights = [0.27, 0.21, 0.24, 0.15, 0.13]
glazes = []
for i, base in enumerate(glaze_colors):
    glaze, bsdf = principled(
        f"glaze{i}",
        Base_Color=(*base, 1),
        Roughness=0.10,
        Coat_Weight=0.80,
        Coat_Roughness=0.04,
    )
    tree = glaze.node_tree
    noise = tree.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 32
    bump = tree.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.20
    bump.inputs["Distance"].default_value = 0.003
    tree.links.new(noise.outputs[0], bump.inputs["Height"])
    tree.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    glazes.append(glaze)

TILE_W, TILE_H, GAP = 0.024, 0.083, 0.0024
tile_meshes = []
for glaze in glazes:
    t = box("tile_proto", (0, 0, 0), (TILE_W, 0.009, TILE_H), glaze, bevel=0.0018)
    bpy.context.view_layer.objects.active = t
    bpy.ops.object.modifier_apply(modifier="bevel")
    tile_meshes.append(t.data)
    bpy.data.objects.remove(t)

for row in range(2):
    for col in range(-52, 53):
        mesh = random.choices(tile_meshes, weights=glaze_weights, k=1)[0]
        tile = link(bpy.data.objects.new("tile", mesh))
        tile.location = (
            col * (TILE_W + GAP),
            WALL_Y + 0.004,
            TILE_H / 2 + 0.002 + row * (TILE_H + GAP),
        )
        tile.rotation_euler = (
            random.gauss(0, 0.009),
            random.gauss(0, 0.006),
            random.gauss(0, 0.009),
        )

# Warm walnut wood wainscot trim + floating cafe shelf with brushed brass brackets
brass, _ = principled(
    "brass",
    Base_Color=(0.85, 0.66, 0.36, 1),
    Metallic=0.92,
    Roughness=0.24,
)
SHELF_Z = 0.182
SHELF_Y = WALL_Y - 0.048
box("cafe_shelf", (0, SHELF_Y, SHELF_Z), (1.9, 0.115, 0.016), walnut, bevel=0.0025)
for bx in (-0.34, -0.115, 0.115, 0.34):
    box(f"bracket_{bx}", (bx, WALL_Y - 0.026, SHELF_Z - 0.013), (0.009, 0.075, 0.011), brass, bevel=0.0015)

# Warm hidden under-shelf LED cafe strip washing golden light down the glazed tiles
strip = emitter(
    "shelf_led",
    (0, SHELF_Y + 0.018, SHELF_Z - 0.0095),
    (1.5, 0.015),
    None,
    (1.0, 0.80, 0.52),
    13.5,
)
strip.rotation_euler = (math.pi, 0, 0)


# --- cafe props (framed for BOTH 9:16 mobile portrait and 16:9 landscape) ----


def place(name, location, height, spin=0.0):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ASSETS, name, f"{name}.gltf"))
    new = [o for o in bpy.data.objects if o not in before]
    bpy.context.view_layer.update()
    corners = [
        o.matrix_world @ Vector(c)
        for o in new
        if o.type == "MESH"
        for c in o.bound_box
    ]
    low = Vector(map(min, zip(*corners)))
    high = Vector(map(max, zip(*corners)))
    pivot = link(bpy.data.objects.new(f"{name}_pivot", None))
    pivot.location = ((low.x + high.x) / 2, (low.y + high.y) / 2, low.z)
    bpy.context.view_layer.update()
    for obj in new:
        if obj.parent is None:
            world = obj.matrix_world.copy()
            obj.parent = pivot
            obj.matrix_parent_inverse = pivot.matrix_world.inverted()
            obj.matrix_world = world
    pivot.scale = [height / (high.z - low.z)] * 3
    pivot.rotation_euler = (0, 0, spin)
    pivot.location = location
    return pivot


jar_glass, _ = principled(
    "jar_glass",
    Roughness=0.02,
    IOR=1.48,
    Transmission_Weight=1.0,
    Base_Color=(0.97, 0.99, 0.98, 1),
)
jar_pearl, _ = principled(
    "jar_pearl",
    Base_Color=(0.022, 0.012, 0.008, 1),
    Roughness=0.16,
    Coat_Weight=0.6,
)
sugar, _ = principled("sugar", Base_Color=(0.42, 0.19, 0.065, 1), Roughness=0.78)
matcha_powder, _ = principled("matcha", Base_Color=(0.24, 0.42, 0.16, 1), Roughness=0.85)
taro_powder, _ = principled("taro_p", Base_Color=(0.50, 0.37, 0.62, 1), Roughness=0.82)
cork, _ = principled("cork", Base_Color=(0.54, 0.35, 0.19, 1), Roughness=0.78)
ceramic_sage, _ = principled(
    "ceramic_sage",
    Base_Color=(0.56, 0.64, 0.54, 1),
    Roughness=0.22,
    Coat_Weight=0.5,
)
ceramic_cream, _ = principled(
    "ceramic_cream",
    Base_Color=(0.92, 0.87, 0.79, 1),
    Roughness=0.24,
    Coat_Weight=0.45,
)


def jar(x, y, z0, r, h, fill, fill_mat):
    parts = [
        lathe(
            "jar",
            [
                (0, 0),
                (r - 0.004, 0),
                (r, 0.004),
                (r, h - 0.012),
                (r - 0.006, h),
                (r - 0.009, h),
                (r - 0.0035, h - 0.013),
                (r - 0.0035, 0.007),
                (0, 0.007),
            ],
            jar_glass,
        ),
        lathe(
            "lid",
            [
                (0, h - 0.006),
                (r - 0.010, h - 0.006),
                (r - 0.009, h + 0.014),
                (r - 0.012, h + 0.017),
                (0, h + 0.017),
            ],
            cork,
        ),
        lathe(
            "fill",
            [
                (0, 0.0075),
                (r - 0.0042, 0.0075),
                (r - 0.0042, h * fill),
                (0, h * fill * 1.06),
            ],
            fill_mat,
        ),
    ]
    for part in parts:
        part.location = (x, y, z0)


def canister(x, y, z0, r, h, body_mat):
    parts = [
        lathe(
            "tin",
            [(0, 0), (r - 0.002, 0), (r, 0.003), (r, h), (r - 0.003, h), (0, h)],
            body_mat,
        ),
        lathe(
            "tin_lid",
            [
                (0, h),
                (r + 0.001, h),
                (r + 0.001, h + 0.012),
                (r - 0.001, h + 0.014),
                (0, h + 0.014),
            ],
            brass,
        ),
    ]
    for part in parts:
        part.location = (x, y, z0)


# Props within mobile portrait frame (x in [-0.21, +0.21]) — placed on counter & shelf
# so they create warm shallow-DOF cafe depth without blocking the clear glass silhouette:
place("potted_plant_04", (-0.172, 0.35, 0), 0.140, 0.5)
jar(0.152, 0.42, 0.0, 0.034, 0.118, 0.65, jar_pearl)
place("wooden_bowl_02", (0.210, 0.34, 0), 0.066, 0.9)

# Shelf props (z = SHELF_Z + 0.008 = 0.190) — visible right in the upper bokeh zone!
SHELF_TOP = SHELF_Z + 0.008
canister(-0.140, SHELF_Y - 0.004, SHELF_TOP, 0.026, 0.068, ceramic_sage)
canister(-0.076, SHELF_Y + 0.006, SHELF_TOP, 0.022, 0.056, ceramic_cream)
jar(0.088, SHELF_Y, SHELF_TOP, 0.024, 0.074, 0.70, sugar)
jar(0.152, SHELF_Y - 0.005, SHELF_TOP, 0.023, 0.068, 0.62, matcha_powder)
place("potted_plant_04", (-0.235, SHELF_Y, SHELF_TOP), 0.095, 1.9)

# Wider landscape wing props so 16:9 desktop view feels lush and complete
place("ceramic_vase_02", (-0.285, 0.43, 0), 0.150, 0.2)
place("ceramic_vase_04", (-0.385, 0.46, 0), 0.175, 0.6)
place("potted_plant_02", (-0.52, 0.40, 0), 0.27, 1.2)
jar(0.305, 0.455, 0.0, 0.036, 0.124, 0.72, sugar)
jar(0.395, 0.445, 0.0, 0.034, 0.112, 0.58, taro_powder)
place("wooden_cutting_board", (-0.32, 0.32, 0), 0.022, 0.35)

# Warm glowing bokeh cafe pendant bulbs hanging softly in the upper background
for px, py, pz in [(-0.145, 0.34, 0.248), (0.135, 0.36, 0.258), (-0.32, 0.38, 0.235), (0.33, 0.39, 0.242)]:
    emitter(f"bulb_{px}", (px, py, pz), (0.011,), None, (1.0, 0.76, 0.42), 20.0, shape="SPHERE")
    box(f"cord_{px}", (px, py, pz + 0.16), (0.002, 0.002, 0.30), brass)


# --- the cup, hidden from camera so only its shadow & amber caustic render ---

cup_glass, _ = principled(
    "cup_glass",
    Roughness=0.0,
    IOR=1.5,
    Transmission_Weight=1.0,
    Base_Color=(0.98, 1, 0.99, 1),
)
tea, _ = principled(
    "tea",
    Roughness=0.04,
    IOR=1.34,
    Transmission_Weight=0.88,
    Base_Color=(0.84, 0.48, 0.20, 1),
)
R_TOP, R_BOT, WALL = 0.043, 0.033, 0.0032


def inner(z):
    return R_BOT + (R_TOP - R_BOT) * (z - BASE) / FLOOR


cup = [
    lathe(
        "cup",
        [
            (0, 0),
            (R_BOT + WALL - 0.002, 0),
            (R_BOT + WALL, 0.002),
            (R_TOP + WALL, RIM_Z - 0.001),
            (R_TOP + WALL / 2, RIM_Z),
            (R_TOP, RIM_Z - 0.001),
            (R_BOT, BASE),
            (0, BASE),
        ],
        cup_glass,
    ),
    lathe(
        "cup_tea",
        [
            (0, BASE + 0.0002),
            (R_BOT - 0.0002, BASE + 0.0002),
            (inner(0.112) - 0.0002, 0.112),
            (0, 0.112),
        ],
        tea,
    ),
]
for i in range(20):
    a = i * 2.39996
    d = 0.024 * math.sqrt((i % 10 + 0.5) / 10)
    bpy.ops.mesh.primitive_uv_sphere_add(
        radius=0.008,
        segments=24,
        ring_count=12,
        location=(d * math.cos(a), d * math.sin(a), BASE + 0.0085 + (i // 10) * 0.013),
    )
    pearl = bpy.context.object
    pearl.data.materials.append(jar_pearl)
    cup.append(pearl)
for obj in cup:
    obj.visible_camera = False


# --- golden-hour cafe daylight -----------------------------------------------

world = bpy.data.worlds.new("room")
scene.world = world
world.use_nodes = True
nodes, links = world.node_tree.nodes, world.node_tree.links
env = nodes.new("ShaderNodeTexEnvironment")
env.image = bpy.data.images.load(os.path.join(ASSETS, "room.hdr"))
background = next(n for n in nodes if n.type == "BACKGROUND")
background.inputs["Strength"].default_value = 0.36
links.new(env.outputs["Color"], background.inputs["Color"])

# Four-pane sunlit cafe window up and to the right
window_center = Vector((1.05, 0.26, 0.70))
aim = Vector((0, 0, 0.08))
basis = (window_center - aim).to_track_quat("Z", "Y").to_matrix()
for u in (-1, 1):
    for v in (-1, 1):
        offset = basis @ Vector((u * 0.185, v * 0.235, 0))
        center = window_center + offset
        emitter(
            "window",
            center,
            (0.34, 0.44),
            center - (window_center - aim),
            (1.0, 0.935, 0.82),
            24.5,
        )

# Soft sky bounce fill from the left and warm interior bounce from above-front
emitter("fill", (-1.3, -0.7, 0.8), (0.95, 0.95), aim, (0.92, 0.96, 1.0), 1.25)
emitter("warm_front", (-0.35, -0.95, 0.65), (0.7, 0.5), aim, (1.0, 0.88, 0.72), 0.75)


# --- render setup ------------------------------------------------------------

scene.render.engine = "CYCLES"
cycles = scene.cycles
prefs = bpy.context.preferences.addons["cycles"].preferences
try:
    prefs.compute_device_type = "METAL"
    prefs.get_devices()
    for device in prefs.devices:
        device.use = device.type == "METAL"
    cycles.device = "GPU"
except TypeError:
    cycles.device = "CPU"

cycles.use_denoising = True
cycles.max_bounces = 10
cycles.transmission_bounces = 8
cycles.caustics_refractive = True
cycles.caustics_reflective = False
cycles.sample_clamp_indirect = 6
cycles.blur_glossy = 0.35

scene.view_settings.view_transform = "AgX"
scene.view_settings.look = "AgX - Medium High Contrast"
scene.view_settings.exposure = 0.58


def render_camera(spec):
    data = bpy.data.cameras.new("cam")
    cam = link(bpy.data.objects.new("cam", data))
    pitch = spec["pitch"]
    dist = spec["dist"]
    cam.location = spec["target"] + dist * Vector((0, -math.cos(pitch), math.sin(pitch)))
    cam.rotation_euler = (math.pi / 2 - pitch, 0, 0)
    data.sensor_fit = "VERTICAL"
    data.sensor_height = 24
    data.lens = 12 / math.tan(spec["vfov"] / 2)
    data.dof.use_dof = True
    data.dof.focus_distance = dist
    data.dof.aperture_fstop = spec["fstop"]
    data.clip_start = 0.01
    scene.camera = cam

    cycles.samples = 128 if FINAL else 96
    scene.render.resolution_x, scene.render.resolution_y = spec["res"]
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = os.path.join(OUT, spec["file"])
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam)
    bpy.data.cameras.remove(data)


render_camera(PORTRAIT_CAM)
render_camera(LANDSCAPE_CAM)

# Equirectangular reflection map seen from the middle of the cup
for obj in cup:
    obj.hide_render = True
pano = bpy.data.cameras.new("pano")
pano_camera = link(bpy.data.objects.new("pano", pano))
pano_camera.location = (0, 0, 0.09)
pano_camera.rotation_euler = (math.pi / 2, 0, 0)
pano.type = "PANO"
pano.panorama_type = "EQUIRECTANGULAR"
scene.camera = pano_camera
cycles.samples = 128 if FINAL else 64
scene.render.resolution_x, scene.render.resolution_y = 1024, 512
scene.render.image_settings.file_format = "HDR"
scene.render.filepath = os.path.join(OUT, "room.hdr")
bpy.ops.render.render(write_still=True)
