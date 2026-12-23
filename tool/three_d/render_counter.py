"""Renders the backdrop and room light for the live 3D cup.

  Blender -b --factory-startup --python tool/three_d/render_counter.py -- \
      <asset dir> <out dir> [preview|final]

Same counter as the 2.5D version, but the shadow comes from the 3D cup models.
It runs tool/two_d/render_counter.py with only the hidden cup swapped out, so
the two counters stay in step. Assets come from tool/two_d/fetch_assets.py.
"""

import os

HERE = os.path.dirname(os.path.abspath(__file__))
MODELS = os.path.join(HERE, "..", "..", "assets", "models")
START = "# --- the cup, seen only by light"
END = "# --- daylight"

CUP = '''
cup_glass, _ = principled("cup_glass", Roughness=0.03, IOR=1.49,
                          Transmission_Weight=1.0, Base_Color=(0.98, 1, 0.99, 1))
tea, _ = principled("tea", Roughness=0.3, IOR=1.33, Transmission_Weight=0.45,
                    Base_Color=(0.72, 0.42, 0.20, 1))
lid_mat, _ = principled("cup_lid", Roughness=0.35, Base_Color=(0.9, 0.87, 0.8, 1))
cup = []
for file, mat in (("boba_cup", cup_glass), ("boba_liquid", tea), ("boba_lid", lid_mat)):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(MODELS, file + ".glb"))
    for obj in set(bpy.data.objects) - before:
        if obj.type == "MESH":
            obj.data.materials.clear()
            obj.data.materials.append(mat)
        cup.append(obj)
for obj in cup:
    obj.visible_camera = False


'''

with open(os.path.join(HERE, "..", "two_d", "render_counter.py")) as f:
    source = f.read()
head, rest = source.split(START)
_, tail = rest.split(END)
exec(compile(head + CUP + END + tail, "render_counter_3d", "exec"),
     {"__name__": "__main__", "MODELS": MODELS})
