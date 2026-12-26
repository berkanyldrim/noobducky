#!/usr/bin/env python3
"""Fetches the free surfaces and farm things and cuts them down to phone size.

python3 app/tools/assets.py, then build the models with tools/bake.gd.
Needs numpy, pillow and bpy (Blender as a module). Everything is CC0, from
polyhaven.com but for the shield; app/textures/LICENSE.txt lists the pieces.
"""
import io, json, os, tempfile, urllib.request

import bpy
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "textures")
SHAPES = os.path.join(HERE, "props")
SIZE = 512
CACHE = os.environ.get("ASSET_CACHE", os.path.join(tempfile.gettempdir(), "polyhaven"))

# name: (source, turn by 90 degrees, how much of the contrast stays).
# These become grey, because the game's themes colour them.
SURFACES = {
    "wood": ("hinoki_planks", 0, .8),
    "paint": ("green_rough_planks", 0, .7),
    "plank": ("brown_planks_03", 1, 1),
    "shingles": ("roof_slates_02", 0, 1),
    "grass": ("leafy_grass", 0, 1),
    "bark": ("bark_brown_02", 0, 1),
    "straw": ("thatch_roof_angled", 0, 1),
}
# name: (source, triangles that stay)
PROPS = {
    "barrel": ("wine_barrel_01", 1500),
    "bucket": ("wooden_bucket_02", 1200),
    "basket": ("wicker_basket_01", 2400),
    "can": ("watering_can_metal_01", 1800),
    "crate": ("wooden_crate_02", 1300),
    "stump": ("tree_stump_01", 1200),
    "ladder": ("wooden_ladder", 900),
    "apple": ("food_apple_01", 160),
}

KAYKIT = "https://raw.githubusercontent.com/KayKit-Game-Assets/KayKit-Character-Pack-Adventures-1.0/%s/addons/kaykit_character_pack_adventures/Assets/gltf/" % (
    "672074b73ba276876a19e8816ecdc5241817ab47")


def fetch(url):
    path = os.path.join(CACHE, url.split("/ph-assets/")[-1].replace("/", "_") if "ph-assets" in url else url.split("/")[-1] + ".json")
    if not os.path.exists(path):
        os.makedirs(CACHE, exist_ok=True)
        ask = urllib.request.Request(url, headers={"User-Agent": "game-asset-script"})
        with urllib.request.urlopen(ask, timeout=120) as answer, open(path, "wb") as f:
            f.write(answer.read())
    with open(path, "rb") as f:
        return f.read()


def files(source):
    return json.loads(fetch("https://api.polyhaven.com/files/" + source))


def picture(url, size=SIZE):
    return Image.open(io.BytesIO(fetch(url))).convert("RGB").resize((size, size), Image.LANCZOS)


def save(image, name):
    image.save(os.path.join(OUT, name + ".jpg"), quality=88)


def surface(name, source, turn, contrast):
    have = files(source)
    grey = np.asarray(picture(have["Diffuse"]["1k"]["jpg"]["url"]).convert("L")).astype(float)
    # The middle of the range lands near .8, so that a theme's colour stays that colour.
    grey = 200 + (grey - np.median(grey)) * contrast * 32 / max(8, grey.std())
    normal = np.asarray(picture(have["nor_gl"]["1k"]["jpg"]["url"])).astype(float)
    if turn:
        grey = np.rot90(grey)
        normal = np.rot90(normal)
        normal = np.stack([255 - normal[..., 1], normal[..., 0], normal[..., 2]], -1)
    save(Image.fromarray(grey.clip(30, 255).astype(np.uint8)), name)
    save(Image.fromarray(normal.astype(np.uint8)), name + "_n")


def prop(name, source, triangles):
    have = files(source)["gltf"]["1k"]["gltf"]
    with tempfile.TemporaryDirectory() as folder:
        for path, part in [(source + ".gltf", have), *have["include"].items()]:
            target = os.path.join(folder, path)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(target, "wb") as f:
                f.write(fetch(part["url"]))
            for kind, called in [("_diff_", name), ("_nor_gl_", name + "_n")]:
                if kind in path:
                    save(picture(part["url"], 256 if triangles < 1000 else SIZE), called)
        shape(name, os.path.join(folder, source + ".gltf"), triangles)


def shield():
    """KayKit's knight shield; its red becomes the blue of the dome that it opens."""
    with tempfile.TemporaryDirectory() as folder:
        for part in ["shield_badge_color.gltf", "shield_badge_color.bin", "knight_texture.png"]:
            with open(os.path.join(folder, part), "wb") as f:
                f.write(fetch(KAYKIT + part))
        paint = Image.open(os.path.join(folder, "knight_texture.png")).convert("RGB")
        hue, strong, light = paint.convert("HSV").split()
        red = hue.point(lambda h: 255 if h < 12 or h > 225 else 0)
        hue.paste(152, mask=red)
        paint = Image.merge("HSV", (hue, strong, light)).convert("RGB")
        save(paint.resize((SIZE, SIZE), Image.LANCZOS), "shield")
        shape("shield", os.path.join(folder, "shield_badge_color.gltf"), 1000)


def shape(name, path, triangles):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    parts = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = whole = parts[0]
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    if len(parts) > 1:
        bpy.ops.object.join()
    bpy.ops.object.transform_apply()
    whole.data.materials.clear()
    now = sum(len(p.vertices) - 2 for p in whole.data.polygons)
    # Standing on the ground, one unit across its longest side.
    box = np.array([v.co for v in whole.data.vertices])
    low, high = box.min(0), box.max(0)
    whole.location = [-(low[0] + high[0]) / 2, -(low[1] + high[1]) / 2, -low[2]]
    bpy.ops.object.transform_apply()
    whole.scale = [1 / (high - low).max()] * 3
    bpy.ops.object.transform_apply()
    less = whole.modifiers.new("less", "DECIMATE")
    less.ratio = min(1, triangles / now)
    bpy.ops.export_scene.gltf(filepath=os.path.join(SHAPES, name + ".glb"), use_selection=True, export_apply=True,
                              export_tangents=True, export_materials="NONE")
    print(name, now, (high - low).round(2))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(SHAPES, exist_ok=True)
    for name, spec in SURFACES.items():
        surface(name, *spec)
    for name, spec in PROPS.items():
        prop(name, *spec)
    shield()
    with open(os.path.join(OUT, "LICENSE.txt"), "w") as f:
        f.write("All but the shield from Poly Haven, CC0 (https://polyhaven.com/license): free for commercial use, no credit asked.\n"
                "Made smaller and partly grey by tools/assets.py. The same goes for the shapes in tools/props.\n\n")
        f.write("shield: Kay Lousberg, KayKit Adventurers 1.0, CC0, https://github.com/KayKit-Game-Assets/KayKit-Character-Pack-Adventures-1.0\n")
        for name, spec in {**SURFACES, **PROPS}.items():
            f.write("%s: https://polyhaven.com/a/%s\n" % (name, spec[0]))
