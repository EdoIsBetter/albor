# Licensed under GPL-3.0. See LICENSE.
#
# Albor's intro, "First light", as a real 3D scene in Blender (28-29 Nov 2026).
#
#   Blender --background --python build.py -- --mode dark --out /path/frames/ [--start 1 --end 480]
#                                             [--res 1600x1000] [--samples 64] [--save scene.blend]
#
# Paper cut-outs (the neutral paper textures beside this file) stand in real depth, tinted with the
# brand's warm neutrals; the only colour is the brand gold, on the sun, which is the Dawn mark cut
# from paper with a real light behind it shining through haze. The camera tracks backward a long
# way through the cards (the nearest hills start behind it), with depth of field and motion blur.
#
# Beats at 30 fps (16 s, sound first, picture to it):
#   0-2 s   anticipation: darkness, a first glint of gold on a paper edge
#   2-8 s   the journey: the camera tracks back, near cards sweep past the lens
#   5-12 s  the sun rises while the scene goes past; light and sound swell together
#   12-14 s the hold: the camera settles on the tableau, the logo-sun at full glow
#   14-16 s held still for the app's hand-off into onboarding

import bpy, math, os, sys
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import timeline as tl

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
def arg(name, default):
    return argv[argv.index(name) + 1] if name in argv else default

MODE = arg("--mode", "dark")
OUT = arg("--out", "/tmp/albor-intro/")
START = int(arg("--start", "1"))
END = int(arg("--end", "510"))
RES = arg("--res", "1600x1000")
SAMPLES = int(arg("--samples", "64"))
SAVE = arg("--save", "")
NOVOL = "--novol" in argv
HERE = os.path.dirname(os.path.abspath(__file__))
LAYERS_DIR = arg("--layers", os.path.join(HERE, "layers"))
FPS = 30
DARK = MODE == "dark"

def hex_rgb(v):
    def lin(c):
        c /= 255
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return (lin((v >> 16) & 255), lin((v >> 8) & 255), lin(v & 255), 1)

GOLD = hex_rgb(0xF2B95A if DARK else 0xEEB048)
TONES = dict(
    back=0x141210, sky=0x221F1C, cloud=0x3A352F, hill1=0x24211D, hill2=0x2C2925, hill3=0x37332E,
) if DARK else dict(
    back=0xE6DED2, sky=0xEDE6DB, cloud=0xFFFDF9, hill1=0xE9E1D5, hill2=0xF1EBE2, hill3=0xFFFDF9,
)

def sec(s):
    return 1 + round(s * FPS)

# ---------------------------------------------------------------- scene
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.frame_start, scene.frame_end = START, END
scene.render.fps = FPS
w, h = (int(x) for x in RES.split("x"))
scene.render.resolution_x, scene.render.resolution_y = w, h
scene.render.resolution_percentage = 100
for engine in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
    try:
        scene.render.engine = engine
        break
    except TypeError:
        pass
ee = scene.eevee
for prop, value in [("taa_render_samples", SAMPLES), ("use_volumetric_shadows", True), ("volumetric_tile_size", "2"),
                    ("volumetric_samples", 96), ("use_shadows", True), ("use_raytracing", True),
                    ("volumetric_light_clamp", 0.0), ("use_gtao", True), ("gtao_distance", 0.6),
                    ("volumetric_start", 0.05), ("volumetric_end", 45.0), ("volumetric_sample_distribution", 0.85),
                    ("volumetric_ray_depth", 8), ("volumetric_shadow_samples", 24)]:
    if hasattr(ee, prop):
        try:
            setattr(ee, prop, value)
        except Exception:
            pass
scene.render.use_motion_blur = True
if hasattr(scene.render, "motion_blur_shutter"):
    scene.render.motion_blur_shutter = 0.6
scene.view_settings.view_transform = "AgX"
try:
    scene.view_settings.look = "AgX - Medium High Contrast"
except Exception:
    pass
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_depth = "8"
scene.render.filepath = os.path.join(OUT, "f_")
scene.render.film_transparent = True     # no backdrop: the desktop shows through, blurred, in the app
scene.render.image_settings.color_mode = "RGBA"

# World: near black, with a thin haze for the light to show in.
world = bpy.data.worlds.new("World")
scene.world = world
world.use_nodes = True
wn = world.node_tree
wn.nodes.clear()
bg = wn.nodes.new("ShaderNodeBackground")
bg.inputs["Color"].default_value = hex_rgb(0x0C0B0A if DARK else 0xD9D0C3)
bg.inputs["Strength"].default_value = 0.12 if DARK else 0.35
vol = wn.nodes.new("ShaderNodeVolumePrincipled")
vol.inputs["Density"].default_value = 0.010 if DARK else 0.007
vol.inputs["Anisotropy"].default_value = 0.65
vol.inputs["Color"].default_value = hex_rgb(0xFFE6C0)
wout = wn.nodes.new("ShaderNodeOutputWorld")
wn.links.new(bg.outputs[0], wout.inputs["Surface"])
# No world haze: with nothing behind the paper it would fog the desktop. Depth comes from each
# sheet's own dawn air.

# ---------------------------------------------------------------- camera
FINAL_Y = tl.FINAL_Y
cam_data = bpy.data.cameras.new("Camera")
cam_data.lens = tl.FOCAL
cam_data.sensor_width = tl.SENSOR_W
cam_data.sensor_fit = "HORIZONTAL"
cam_data.clip_start = 0.03
cam_data.clip_end = 200
cam_data.dof.use_dof = True
cam_data.dof.aperture_fstop = 2.8
cam_data.dof.aperture_blades = 7
cam = bpy.data.objects.new("Camera", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam

def sec(s):
    return 1 + round(s * FPS)

# The dolly: baked per frame from timeline.py, so the sound lands on the same frames.
for f in range(1, int(tl.LENGTH * FPS) + 2):
    t = (f - 1) / FPS
    cam.location = tl.camera(t)
    cam.keyframe_insert("location", frame=f)
    pitch = 91.2 - 1.2 * tl.progress(t)          # a touch of upward look early, level at the end
    cam.rotation_euler = (math.radians(pitch), 0, 0)
    cam.keyframe_insert("rotation_euler", index=0, frame=f)

def lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

def mixc(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3)) + (1,)

# Real paper in both modes: cream stock, a touch darker and warmer up close. Dark mode is dark
# because there is little light before the sun, not because the paper is black.
NEAR, FAR = hex_rgb(0xC9B79D), hex_rgb(0xEDE3D2)
FRINGE_LIFT = 1.12

def layer_tone(layer):
    t = tl.depth01(layer) ** 0.75
    return mixc(NEAR, FAR, t)

# ---------------------------------------------------------------- paper
rim_values = []                                   # (value node, strength) for the rim's keyframes
air_values = []                                   # (emission strength socket, layer)
self_values = []                                  # light mode's self-lit paper
AIR = mixc(FAR, GOLD, 0.22)

def paper_material(layer, tone):
    name = layer["name"]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    if hasattr(mat, "surface_render_method"):
        mat.surface_render_method = "DITHERED"
    for prop in ("use_transparent_shadow", "use_shadow_transparency"):
        if hasattr(mat, prop):
            setattr(mat, prop, True)
    nt = mat.node_tree
    nt.nodes.clear()
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(os.path.join(LAYERS_DIR, name + ".png"))
    tex.extension = "CLIP"
    tex.interpolation = "Cubic"
    fx = nt.nodes.new("ShaderNodeTexImage")
    fx.image = bpy.data.images.load(os.path.join(LAYERS_DIR, name + "-fx.png"))
    fx.image.colorspace_settings.name = "Non-Color"
    fx.extension = "CLIP"
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(fx.outputs["Color"], sep.inputs[0])
    # paper: its grain times the layer's tone, lightened along the torn fibre fringe
    tint = nt.nodes.new("ShaderNodeMix")
    tint.data_type = "RGBA"
    tint.blend_type = "MULTIPLY"
    tint.inputs[0].default_value = 1.0
    nt.links.new(tex.outputs["Color"], tint.inputs[6])
    tint.inputs[7].default_value = tone
    fringe = nt.nodes.new("ShaderNodeMix")
    fringe.data_type = "RGBA"
    nt.links.new(sep.outputs[1], fringe.inputs[0])
    nt.links.new(tint.outputs[2], fringe.inputs[6])
    fringe.inputs[7].default_value = tuple(min(1, c * FRINGE_LIFT + 0.02) for c in tone[:3]) + (1,)
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.95
    nt.links.new(fringe.outputs[2], bsdf.inputs["Base Color"])
    # real relief: the grain catches grazing light
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.12
    bump.inputs["Distance"].default_value = 0.02
    nt.links.new(tex.outputs["Color"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    trans = nt.nodes.new("ShaderNodeBsdfTranslucent")
    nt.links.new(fringe.outputs[2], trans.inputs["Color"])
    mix = nt.nodes.new("ShaderNodeMixShader")
    mix.inputs[0].default_value = 0.78          # light passes through the paper from behind
    nt.links.new(bsdf.outputs[0], mix.inputs[1])
    nt.links.new(trans.outputs[0], mix.inputs[2])
    # the rim: sunlight through the thin torn edge, gold, growing as the sun rises
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Color"].default_value = GOLD
    strength = nt.nodes.new("ShaderNodeValue")
    mul = nt.nodes.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    nt.links.new(sep.outputs[0], mul.inputs[0])
    nt.links.new(strength.outputs[0], mul.inputs[1])
    nt.links.new(mul.outputs[0], em.inputs["Strength"])
    rim_values.append((strength, layer.get("rim", 0.5), layer, em))
    add = nt.nodes.new("ShaderNodeAddShader")
    nt.links.new(mix.outputs[0], add.inputs[0])
    nt.links.new(em.outputs[0], add.inputs[1])
    # the dawn air between the lens and this sheet: the farther, the more it glows
    air = nt.nodes.new("ShaderNodeEmission")
    air.inputs["Color"].default_value = AIR
    air_mul = nt.nodes.new("ShaderNodeMix")
    air_mul.data_type = "RGBA"
    air_mul.blend_type = "MULTIPLY"
    air_mul.inputs[0].default_value = 1.0
    nt.links.new(tex.outputs["Color"], air_mul.inputs[6])
    air_mul.inputs[7].default_value = AIR
    nt.links.new(air_mul.outputs[2], air.inputs["Color"])
    air_values.append((air.inputs["Strength"], layer, air_mul))
    # light mode: the paper shows its own tone, softly lit, like papercraft in daylight
    selfl = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(fringe.outputs[2], selfl.inputs["Color"])
    self_values.append((selfl.inputs["Strength"], layer))
    add_air = nt.nodes.new("ShaderNodeAddShader")
    nt.links.new(add.outputs[0], add_air.inputs[0])
    nt.links.new(air.outputs[0], add_air.inputs[1])
    add_self = nt.nodes.new("ShaderNodeAddShader")
    nt.links.new(add_air.outputs[0], add_self.inputs[0])
    nt.links.new(selfl.outputs[0], add_self.inputs[1])
    last = add_self
    if layer["kind"] == "back":
        # the back sheet holds the dawn glow itself
        glow = nt.nodes.new("ShaderNodeEmission")
        glow_mul = nt.nodes.new("ShaderNodeMix")
        glow_mul.data_type = "RGBA"
        glow_mul.blend_type = "MULTIPLY"
        glow_mul.inputs[0].default_value = 1.0
        if DARK:
            nt.links.new(tex.outputs["Color"], glow_mul.inputs[6])
        else:
            # daylight: the sky stays bright to the top, the glow only warms the horizon
            lift = nt.nodes.new("ShaderNodeMapRange")
            lift.inputs["To Min"].default_value = 0.62
            lift.inputs["To Max"].default_value = 1.0
            sep_l = nt.nodes.new("ShaderNodeRGBToBW")
            nt.links.new(tex.outputs["Color"], sep_l.inputs[0])
            nt.links.new(sep_l.outputs[0], lift.inputs["Value"])
            nt.links.new(lift.outputs["Result"], glow_mul.inputs[6])
        glow_mul.inputs[7].default_value = mixc(GOLD, hex_rgb(0x9A6430), 0.45) if DARK else mixc(GOLD, hex_rgb(0xFFF4E2), 0.6)
        nt.links.new(glow_mul.outputs[2], glow.inputs["Color"])
        mat["glow_node"] = glow.name
        add2 = nt.nodes.new("ShaderNodeAddShader")
        nt.links.new(add.outputs[0], add2.inputs[0])
        nt.links.new(glow.outputs[0], add2.inputs[1])
        last = add2
    clear = nt.nodes.new("ShaderNodeBsdfTransparent")
    cut = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(tex.outputs["Alpha"], cut.inputs[0])
    nt.links.new(clear.outputs[0], cut.inputs[1])
    nt.links.new(last.outputs[0], cut.inputs[2])
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(cut.outputs[0], out.inputs["Surface"])
    return mat

def plane(name, w_, h_, x, y, z):
    bpy.ops.mesh.primitive_plane_add(size=1)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = (w_, h_, 1)
    obj.rotation_euler = (math.radians(90), 0, 0)
    obj.location = (x, y, z)
    return obj

objects = {}
for layer in tl.LAYERS:
    d = tl.distance(layer)
    fw, fh = tl.frame_size(d)
    if layer["kind"] == "cloud":
        cw = layer["w"] * fw
        obj = plane(layer["name"], cw, cw * 600 / 1600, layer["x"] * fw, layer["y"], layer["z"] * fh)
    else:
        cw = fw * tl.CARD_WS
        obj = plane(layer["name"], cw, cw / tl.CARD_ASPECT, 0, layer["y"], 0)
    tone = (0, 0, 0, 1) if layer["kind"] == "back" else layer_tone(layer)
    obj.data.materials.append(paper_material(layer, tone))
    objects[layer["name"]] = obj

    # Arrival: each ridge rises a little into place as it comes into frame, like a sheet laid
    # onto the stack, then holds.
    t_in = tl.entry_time(layer)
    t_out = tl.exit_time(layer) if layer["kind"] != "back" else None
    z0, x0 = obj.location.z, obj.location.x
    def kz(frame, z, interp):
        obj.location.z = z
        obj.keyframe_insert("location", index=2, frame=frame)
        return frame, interp
    def kx(frame, x):
        obj.location.x = x
        obj.keyframe_insert("location", index=0, frame=frame)
    zkeys = []
    if t_in is not None and t_in > 0.1:
        zkeys.append(kz(max(1, sec(t_in - 0.4)), z0 - 0.07 * fh, ("EXPO", "EASE_OUT")))
        zkeys.append(kz(sec(t_in + 1.9), z0, ("LINEAR", "AUTO")))
    side = {"L": -1, "R": 1}.get(layer.get("side"), 0)
    if layer["kind"] == "cloud":
        side = -1 if layer["x"] < 0 else 1
    if t_out is not None:
        # The stage clears from the lens outward, each sheet leaving the way it came:
        # ridges sink out of the bottom (wings swing out to their side), clouds slide away.
        if not zkeys:
            zkeys.append(kz(1, z0, ("LINEAR", "AUTO")))
        zkeys.append(kz(sec(t_out), z0, ("CUBIC", "EASE_IN")))
        rise = 0.12 * fh if layer["kind"] == "cloud" else -0.95 * fh
        zkeys.append(kz(sec(t_out + tl.EXIT_LENGTH), z0 + rise, ("LINEAR", "AUTO")))
        if layer["kind"] == "cloud":
            drift = 0.012 * fw * (1 if layer["seed"] % 2 else -1)
            kx(1, x0 - drift)
            kx(sec(t_out), x0 + drift * (t_out / tl.LENGTH))
            kx(sec(t_out + tl.EXIT_LENGTH), x0 + side * 0.75 * fw)
        elif side:
            kx(sec(t_out), x0)
            kx(sec(t_out + tl.EXIT_LENGTH), x0 + side * 0.3 * fw)
    if obj.animation_data and obj.animation_data.action:
        interp = {f: i for f, i in zkeys}
        for fc in getattr(obj.animation_data.action, "fcurves", []):
            for kp in fc.keyframe_points:
                f = round(kp.co[0])
                if fc.array_index == 2 and f in interp:
                    kp.interpolation, ease = interp[f]
                    if ease != "AUTO":
                        kp.easing = ease
                elif fc.array_index == 0:
                    kp.interpolation = "CUBIC"
                    kp.easing = "EASE_IN"
        if layer["kind"] == "cloud":
            for fc in getattr(obj.animation_data.action, "fcurves", []):
                if fc.array_index == 0 and len(fc.keyframe_points):
                    fc.keyframe_points[0].interpolation = "LINEAR"

# ---------------------------------------------------------------- fog
# Real fog physics (Mantaflow smoke). Heavy fog pours from a source that stays just behind and
# below the lens; a fan at the back (a wind field) drives it through the scene toward the sun and
# out of the open far side. Every ridge is a solid collider cut to its silhouette, so the fog
# piles against the paper, spills over the lower edges, curls around the wings and trees and
# drops into the valleys behind them.
SIM_RES = int(arg("--simres", "128"))
CACHE = arg("--cache", os.path.join(OUT, "fogcache"))
FPS_SIM = FPS
DOM_MIN = Vector((-15.0, -13.0, -5.5))
DOM_MAX = Vector((15.0, 24.0, 0.6))

def ridge_collider(layer, card):
    """A solid with the ridge's torn outline, following its card's moves."""
    import numpy as np
    fw_, fh_ = tl.frame_size(tl.distance(layer))
    fx = np.linspace(-0.675, 0.675, 140)
    prof = tl.ridge_profile(layer, fx)
    bottom = DOM_MIN.z - 0.5
    verts = [(float(x * fw_), 0.0, float(max(z * fh_, bottom + 0.05))) for x, z in zip(fx, prof)]
    verts += [(float(fx[-1] * fw_), 0.0, bottom), (float(fx[0] * fw_), 0.0, bottom)]
    mesh = bpy.data.meshes.new(layer["name"] + "-solid")
    mesh.from_pydata(verts, [], [list(range(len(verts)))])
    obj = bpy.data.objects.new(layer["name"] + "-solid", mesh)
    scene.collection.objects.link(obj)
    solid = obj.modifiers.new("solid", "SOLIDIFY")
    solid.thickness = 0.35
    solid.offset = 0
    obj.hide_render = True
    obj.display_type = "WIRE"
    # ride along with the card (its rise into place and its exit)
    scene.frame_set(sec(12.5))                    # the card at rest
    obj.location = (0, layer["y"], 0)
    obj.parent = card
    obj.matrix_parent_inverse = card.matrix_world.inverted()
    fl = obj.modifiers.new("fluid", "FLUID")
    fl.fluid_type = "EFFECTOR"
    fl.effector_settings.effector_type = "COLLISION"
    fl.effector_settings.use_effector = True
    if hasattr(fl.effector_settings, "use_plane_init"):
        fl.effector_settings.use_plane_init = False
    return obj

for layer in tl.LAYERS:
    if layer["kind"] == "ridge":
        ridge_collider(layer, objects[layer["name"]])

CLOUD_TOP = -1.42               # the cloud sea's surface: under the peaks, over the camera's start
# the cloud sea at the start: the whole valley filled, the camera inside it
def flow_box(name, lo, hi, velocity, frames=None):
    bpy.ops.mesh.primitive_cube_add(size=1)
    o = bpy.context.active_object
    o.name = name
    o.location = (Vector(lo) + Vector(hi)) / 2
    o.scale = Vector(hi) - Vector(lo)
    o.hide_render = True
    o.display_type = "WIRE"
    m = o.modifiers.new("fluid", "FLUID")
    m.fluid_type = "FLOW"
    f_ = m.flow_settings
    f_.flow_type = "SMOKE"
    f_.flow_behavior = "INFLOW"
    f_.flow_source = "MESH"
    f_.surface_distance = 0.4
    f_.volume_density = 1.0            # emit from the whole inside of the box
    f_.density = 1.0
    f_.temperature = 0.0
    f_.use_initial_velocity = True
    f_.velocity_coord = velocity
    if frames:
        f_.use_inflow = True
        f_.keyframe_insert("use_inflow", frame=frames[0])
        f_.use_inflow = False
        f_.keyframe_insert("use_inflow", frame=frames[1])
    return o
flow_box("cloud-fill", (DOM_MIN.x + 0.3, DOM_MIN.y + 0.3, DOM_MIN.z + 0.2), (DOM_MAX.x - 0.3, DOM_MAX.y - 2, CLOUD_TOP),
         (0.0, 2.0, 0.0), frames=(1, 4))
# and fresh cloud flowing in from behind everything, all along
src_box = flow_box("cloud-source", (DOM_MIN.x + 0.3, DOM_MIN.y + 0.2, DOM_MIN.z + 0.4), (DOM_MAX.x - 0.3, DOM_MIN.y + 1.2, CLOUD_TOP - 0.35),
         (0.0, 4.5, 0.0))
src_box.modifiers["fluid"].flow_settings.density = 0.6

# the domain
bpy.ops.mesh.primitive_cube_add(size=1)
dom = bpy.context.active_object
dom.name = "fog"
dom.location = (DOM_MIN + DOM_MAX) / 2
dom.scale = DOM_MAX - DOM_MIN
df = dom.modifiers.new("fluid", "FLUID")
df.fluid_type = "DOMAIN"
ds = df.domain_settings
ds.domain_type = "GAS"
ds.resolution_max = SIM_RES
ds.use_adaptive_domain = False
ds.alpha = 0.0
ds.beta = 0.0
ds.vorticity = 0.4              # curls as it spills past the edges
ds.use_dissolve_smoke = True
ds.dissolve_speed = 90
ds.time_scale = 1.0
ds.use_noise = True              # turbulent detail on top of the base flow
ds.noise_scale = 2
ds.noise_strength = 1.6
for side in ("use_collision_border_front", "use_collision_border_back", "use_collision_border_right",
             "use_collision_border_left"):
    if hasattr(ds, side):
        setattr(ds, side, False)  # open: the fan carries it out past the sun
for side in ("use_collision_border_bottom", "use_collision_border_top"):
    if hasattr(ds, side):
        setattr(ds, side, True)
ds.cache_directory = CACHE
ds.cache_type = "ALL"
ds.cache_frame_start = 1
ds.cache_frame_end = END
if hasattr(ds, "cache_data_format"):
    ds.cache_data_format = "OPENVDB"
ds.effector_weights.wind = 1.0

# the fan: a wind field behind everything, blowing toward the sun
bpy.ops.object.effector_add(type="WIND")
fan = bpy.context.active_object
fan.name = "fan"
fan.location = (0, DOM_MIN.y - 1, -2.0)
fan.rotation_euler = (math.radians(-90), 0, 0)     # its +Z points along +Y
fan.field.strength = 4.5
fan.field.flow = 0.0

# how it looks: real fog, lit by the dawn
fog_mat = bpy.data.materials.new("fog")
fog_mat.use_nodes = True
fn = fog_mat.node_tree
fn.nodes.clear()
fattr = fn.nodes.new("ShaderNodeAttribute")
fattr.attribute_name = "density"
# a defined, billowy surface: thin wisps at the edge, dense body inside (like a cloud sea)
body = fn.nodes.new("ShaderNodeMapRange")
fn.links.new(fattr.outputs["Fac"], body.inputs["Value"])
body.inputs["From Min"].default_value = 0.004
body.inputs["From Max"].default_value = 0.05
body.interpolation_type = "SMOOTHSTEP"
# the cloud sea's surface: a defined top just under the peaks that bulges where the simulated
# cloud is thick and dips where it thins, plus fine billows, so it churns as the flow moves
cgeo = fn.nodes.new("ShaderNodeNewGeometry")
cpos = fn.nodes.new("ShaderNodeSeparateXYZ")
fn.links.new(cgeo.outputs["Position"], cpos.inputs[0])
billow = fn.nodes.new("ShaderNodeTexNoise")
billow.inputs["Scale"].default_value = 0.55
billow.inputs["Detail"].default_value = 6
billow.inputs["Roughness"].default_value = 0.55
fn.links.new(cgeo.outputs["Position"], billow.inputs["Vector"])
rise = fn.nodes.new("ShaderNodeMath"); rise.operation = "MULTIPLY_ADD"
fn.links.new(body.outputs["Result"], rise.inputs[0]); rise.inputs[1].default_value = 1.1
rise.inputs[2].default_value = CLOUD_TOP - 0.95
rise2 = fn.nodes.new("ShaderNodeMath"); rise2.operation = "MULTIPLY_ADD"
fn.links.new(billow.outputs["Fac"], rise2.inputs[0]); rise2.inputs[1].default_value = 1.0
fn.links.new(rise.outputs[0], rise2.inputs[2])
below = fn.nodes.new("ShaderNodeMath"); below.operation = "SUBTRACT"
fn.links.new(rise2.outputs[0], below.inputs[0]); fn.links.new(cpos.outputs["Z"], below.inputs[1])
surf = fn.nodes.new("ShaderNodeMapRange")
fn.links.new(below.outputs[0], surf.inputs["Value"])
surf.inputs["From Min"].default_value = -0.05
surf.inputs["From Max"].default_value = 0.25
surf.interpolation_type = "SMOOTHSTEP"
shape = fn.nodes.new("ShaderNodeMath"); shape.operation = "MULTIPLY"
fn.links.new(surf.outputs["Result"], shape.inputs[0])
wisp = fn.nodes.new("ShaderNodeMath"); wisp.operation = "MAXIMUM"   # thin wisps where the flow lifts it
fn.links.new(body.outputs["Result"], wisp.inputs[0]); wisp.inputs[1].default_value = 0.35
fn.links.new(wisp.outputs[0], shape.inputs[1])
dmul = fn.nodes.new("ShaderNodeMath"); dmul.operation = "MULTIPLY"
fn.links.new(shape.outputs[0], dmul.inputs[0])
fog_density = dmul.inputs[1]
fvol = fn.nodes.new("ShaderNodeVolumePrincipled")
fvol.inputs["Color"].default_value = (0.96, 0.95, 0.94, 1)
fvol.inputs["Anisotropy"].default_value = 0.3
fn.links.new(dmul.outputs[0], fvol.inputs["Density"])
gmul = fn.nodes.new("ShaderNodeMath"); gmul.operation = "MULTIPLY"
fn.links.new(shape.outputs[0], gmul.inputs[0])
fog_glow = gmul.inputs[1]
fn.links.new(gmul.outputs[0], fvol.inputs["Emission Strength"])
fog_glow_colour = fvol.inputs["Emission Color"]
fout = fn.nodes.new("ShaderNodeOutputMaterial")
fn.links.new(fvol.outputs[0], fout.inputs["Volume"])
dom.data.materials.append(fog_mat)
fog = dom

def bake_fog():
    if "--nobake" in argv:
        return
    os.makedirs(CACHE, exist_ok=True)
    with bpy.context.temp_override(active_object=dom, object=dom, selected_objects=[dom]):
        bpy.ops.fluid.free_all()
        bpy.ops.fluid.bake_all()

# ---------------------------------------------------------------- the sun
def sun_material(image, tone):
    mat = bpy.data.materials.new("sun")
    mat.use_nodes = True
    if hasattr(mat, "surface_render_method"):
        mat.surface_render_method = "DITHERED"
    nt = mat.node_tree
    nt.nodes.clear()
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(os.path.join(HERE, image))
    tex.extension = "CLIP"
    tint = nt.nodes.new("ShaderNodeMix")
    tint.data_type = "RGBA"
    tint.blend_type = "MULTIPLY"
    tint.inputs[0].default_value = 1.0
    nt.links.new(tex.outputs["Color"], tint.inputs[6])
    tint.inputs[7].default_value = tone
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(tint.outputs[2], em.inputs["Color"])
    mat["emission_node"] = em.name
    clear = nt.nodes.new("ShaderNodeBsdfTransparent")
    cut = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(tex.outputs["Alpha"], cut.inputs[0])
    nt.links.new(clear.outputs[0], cut.inputs[1])
    nt.links.new(em.outputs[0], cut.inputs[2])
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(cut.outputs[0], out.inputs["Surface"])
    return mat

SUN_Y = tl.SUN_Y
sun_d = SUN_Y - FINAL_Y
_, sun_fh = tl.frame_size(sun_d)
SUN_SIZE = sun_fh * 0.30
sun = plane("sun", SUN_SIZE, SUN_SIZE, 0, SUN_Y, 0)
sun.data.materials.append(sun_material("paper-sun-mark.png", GOLD))
sun.visible_shadow = False

sun_rest_z = sun_fh * tl.SUN_REST_FZ
sun_low_z = -sun_fh * 0.36
key_sun = lambda t, z: (setattr(sun.location, "z", z), sun.keyframe_insert("location", index=2, frame=sec(t)))
key_sun(0, sun_low_z)
key_sun(tl.SUN_RISE[0], sun_low_z)
key_sun(tl.SUN_RISE[1], sun_rest_z)
for fc in getattr(sun.animation_data.action, "fcurves", []):
    for kp in fc.keyframe_points:
        kp.interpolation = "SINE"
        kp.easing = "EASE_IN_OUT"
cam_data.dof.focus_object = sun
sun.hide_render = False
sun.keyframe_insert("hide_render", frame=sec(tl.SUN_SWAP) - 1)
sun.hide_render = True
sun.keyframe_insert("hide_render", frame=sec(tl.SUN_SWAP))

# A soft halo around the sun, travelling with it: with no sky behind the paper, the glow has to
# be something of its own. Wide, like light spreading along a horizon.
halo_mat = bpy.data.materials.new("halo")
halo_mat.use_nodes = True
if hasattr(halo_mat, "surface_render_method"):
    halo_mat.surface_render_method = "BLENDED"
hn = halo_mat.node_tree
hn.nodes.clear()
uv = hn.nodes.new("ShaderNodeTexCoord")
mp = hn.nodes.new("ShaderNodeMapping")
mp.inputs["Location"].default_value = (-1, -1, 0)
mp.inputs["Scale"].default_value = (2, 2, 1)
hn.links.new(uv.outputs["UV"], mp.inputs["Vector"])
grad = hn.nodes.new("ShaderNodeTexGradient")
grad.gradient_type = "SPHERICAL"
hn.links.new(mp.outputs["Vector"], grad.inputs["Vector"])
soft = hn.nodes.new("ShaderNodeMath")
soft.operation = "POWER"
hn.links.new(grad.outputs["Fac"], soft.inputs[0])
soft.inputs[1].default_value = 2.6
# hollow in the middle: nothing bright shows through the mark's opening; the mark is the light
hollow = hn.nodes.new("ShaderNodeMapRange")
hn.links.new(grad.outputs["Fac"], hollow.inputs["Value"])
hollow.inputs["From Min"].default_value = 0.72
hollow.inputs["From Max"].default_value = 0.93
hollow.inputs["To Min"].default_value = 1.0
hollow.inputs["To Max"].default_value = 0.3
hollow.clamp = True
soft2 = hn.nodes.new("ShaderNodeMath")
soft2.operation = "MULTIPLY"
hn.links.new(soft.outputs[0], soft2.inputs[0])
hn.links.new(hollow.outputs["Result"], soft2.inputs[1])
soft = soft2
halo_em = hn.nodes.new("ShaderNodeEmission")
halo_em.inputs["Color"].default_value = GOLD
hstr = hn.nodes.new("ShaderNodeMath")
hstr.operation = "MULTIPLY"
hn.links.new(soft.outputs[0], hstr.inputs[0])
hn.links.new(hstr.outputs[0], halo_em.inputs["Strength"])
halo_strength = hstr.inputs[1]
hclear = hn.nodes.new("ShaderNodeBsdfTransparent")
hmix = hn.nodes.new("ShaderNodeMixShader")
afac = hn.nodes.new("ShaderNodeMath")
afac.operation = "MULTIPLY"
hn.links.new(soft.outputs[0], afac.inputs[0])
halo_alpha = afac.inputs[1]
hn.links.new(afac.outputs[0], hmix.inputs[0])
hn.links.new(hclear.outputs[0], hmix.inputs[1])
hn.links.new(halo_em.outputs[0], hmix.inputs[2])
hout = hn.nodes.new("ShaderNodeOutputMaterial")
hn.links.new(hmix.outputs[0], hout.inputs["Surface"])
bpy.ops.mesh.primitive_plane_add(size=1)
halo = bpy.context.active_object
halo.name = "halo"
halo.data.materials.append(halo_mat)
halo.parent = sun
halo.scale = (4.2, 2.0, 1)                     # relative to the sun's own scale
halo.location = (0, 0, -0.08)                  # just behind the mark
halo.visible_shadow = False

light_data = bpy.data.lights.new("SunLight", "POINT")
light_data.color = GOLD[:3]
light_data.shadow_soft_size = 0.6
light = bpy.data.objects.new("SunLight", light_data)
scene.collection.objects.link(light)
light.parent = sun
light.location = (0, 0, -0.5)       # behind the mark (local -Z is away from the camera)
# Its glow in the haze would sit inside the mark's opening as a hot spot; the mark is the light.
if hasattr(light_data, "volume_factor"):
    light_data.volume_factor = 0.5

# A soft key that travels with the camera: the paper nearest the lens shows its grain as it
# sweeps past, then falls back into silhouette as it recedes.
fill_data = bpy.data.lights.new("Fill", "AREA")
fill_data.size = 5
fill_data.color = (1, 0.92, 0.82)
fill = bpy.data.objects.new("Fill", fill_data)
scene.collection.objects.link(fill)
fill.parent = cam
fill.location = (0.8, 1.6, 0.8)
fill.rotation_euler = (math.radians(-28), math.radians(10), 0)

# The sunrise itself: a real sun lamp from behind the scene, shining toward the lens, its height
# following the logo-sun. Each ridge shadows the sheets in front of it up to its own edge, so as
# the sun climbs the shadow lines slide down and the paper lights up, glowing through.
dawn_data = bpy.data.lights.new("Dawn", "SUN")
dawn_data.angle = math.radians(1.6)
if hasattr(dawn_data, "volume_factor"):
    dawn_data.volume_factor = 0.22          # rays through the fog, without flooding it
dawn = bpy.data.objects.new("Dawn", dawn_data)
scene.collection.objects.link(dawn)
dawn.location = (0, 40, 2)

AMBIENT = [(hex_rgb(0x26303F), 0.16), (hex_rgb(0x4A392A), 0.14)] if DARK else \
          [(hex_rgb(0xC6CEDA), 0.85), (hex_rgb(0xF5EADA), 1.15)]

# Light rays: a thin haze in the air around the sun. The logo blocks the light just behind it,
# so beams stream out around the mark; the clouds cut shafts through the sun lamp's light.
haze_mat = bpy.data.materials.new("haze")
haze_mat.use_nodes = True
zn = haze_mat.node_tree
zn.nodes.clear()
zc = zn.nodes.new("ShaderNodeTexCoord")
zno = zn.nodes.new("ShaderNodeTexNoise")
zno.inputs["Scale"].default_value = 0.35
zno.inputs["Detail"].default_value = 3
zn.links.new(zc.outputs["Object"], zno.inputs["Vector"])
zr = zn.nodes.new("ShaderNodeMapRange")
zn.links.new(zno.outputs["Fac"], zr.inputs["Value"])
zr.inputs["From Min"].default_value = 0.3
zr.inputs["From Max"].default_value = 0.7
zr.inputs["To Min"].default_value = 0.4
zsep = zn.nodes.new("ShaderNodeSeparateXYZ")
zn.links.new(zc.outputs["Object"], zsep.inputs[0])
zabs = zn.nodes.new("ShaderNodeMath"); zabs.operation = "ABSOLUTE"
zn.links.new(zsep.outputs["Z"], zabs.inputs[0])
zfall = zn.nodes.new("ShaderNodeMapRange")          # soft at its top and bottom, no edges
zn.links.new(zabs.outputs[0], zfall.inputs["Value"])
zfall.inputs["From Min"].default_value = 1.0
zfall.inputs["From Max"].default_value = 0.0
zfall.interpolation_type = "SMOOTHSTEP"
zsoft = zn.nodes.new("ShaderNodeMath"); zsoft.operation = "MULTIPLY"
zn.links.new(zr.outputs["Result"], zsoft.inputs[0]); zn.links.new(zfall.outputs["Result"], zsoft.inputs[1])
zmul = zn.nodes.new("ShaderNodeMath"); zmul.operation = "MULTIPLY"
zn.links.new(zsoft.outputs[0], zmul.inputs[0])
haze_density = zmul.inputs[1]
zvol = zn.nodes.new("ShaderNodeVolumePrincipled")
zvol.inputs["Color"].default_value = (1, 0.96, 0.9, 1)
zvol.inputs["Anisotropy"].default_value = 0.75
zn.links.new(zmul.outputs[0], zvol.inputs["Density"])
zout = zn.nodes.new("ShaderNodeOutputMaterial")
zn.links.new(zvol.outputs[0], zout.inputs["Volume"])
bpy.ops.mesh.primitive_cube_add(size=2)
haze = bpy.context.active_object
haze.name = "haze"
haze.data.materials.append(haze_mat)
# a thin layer of air just over the cloud sea, below the logo: the sun's light, broken by the
# peaks and clouds, shows in it as rays
haze.scale = (16, 13, 0.6)
haze.location = (0, 9.0, CLOUD_TOP + 0.45)
haze.visible_shadow = False
sun.visible_shadow = True            # the logo blocks the light behind it: rays around its edges
if hasattr(light_data, "volume_factor"):
    light_data.volume_factor = 0.35

# ---------------------------------------------------------------- light over time
# The light follows the sun. Before it breaks over the far ridge there is only a low red-orange
# glow; the moment it clears that ridge, its light catches the farthest torn edges first and
# rakes toward the lens, layer by layer, and its colour climbs from deep orange to gold.
def smooth01(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)

def sun_up(t):
    a, b = tl.SUN_RISE
    return 0.5 - 0.5 * math.cos(math.pi * min(max((t - a) / (b - a), 0), 1))     # the SINE ease above

GLYPH_TOP = 0.30 * (512 - 191) / 1024          # the mark's top above its centre, in frame heights
def sun_top_fz(t):
    z = sun_low_z + (sun_rest_z - sun_low_z) * sun_up(t)
    return z / sun_fh + GLYPH_TOP

import numpy as _np
HORIZON = float(tl.ridge_profile(next(l for l in tl.LAYERS if l["name"] == "ridge1"), _np.array([0.0]))[0])
T_BREAK = next(t / 100 for t in range(0, 1700) if sun_top_fz(t / 100) > HORIZON)
print(f"sun breaks the horizon at {T_BREAK:.2f} s")

def lit_time(layer):
    """When the sun's light reaches this sheet: far first, then toward the lens."""
    near = 1 - tl.depth01(layer)
    if layer["kind"] == "cloud":
        return T_BREAK - 0.9 + 1.4 * near        # clouds catch it from below, a little earlier
    return T_BREAK + 0.1 + 2.6 * near

def sun_colour(t):
    """Deep red-orange while low, gold as it climbs."""
    deep = hex_rgb(0xD2482A) if DARK else hex_rgb(0xE0683A)
    amber = hex_rgb(0xE88A3C)
    climb = smooth01((sun_top_fz(t) - HORIZON) / 0.22)
    if climb < 0.5:
        return mixc(deep, amber, climb * 2)
    return mixc(amber, GOLD, (climb - 0.5) * 2)

key_times = [i * 0.25 for i in range(0, int(tl.LENGTH * 4) + 1)]
for t in key_times:
    f = sec(t)
    up = sun_up(t)
    pre = smooth01((t - 0.6) / 2.4)                     # the first glow before the sun shows
    col = sun_colour(t)
    light_data.energy = (20 + 1100 * (0.25 * pre + 0.75 * up)) * (1 if DARK else 0.8)
    # the sun lamp: below the horizon it gives nothing; once the sun breaks, it rises with it
    climb = smooth01((sun_top_fz(t) - HORIZON) / 0.30)
    elev = math.radians(0.6 + 13.0 * climb)
    dawn.rotation_euler = (-(math.pi / 2 - elev), 0, 0)
    dawn.keyframe_insert("rotation_euler", index=0, frame=f)
    dawn_data.energy = (16.0 if DARK else 11.0) * smooth01((t - T_BREAK + 0.6) / 2.2) * (0.55 + 0.45 * climb)
    dawn_data.keyframe_insert("energy", frame=f)
    dawn_data.color = col[:3]
    dawn_data.keyframe_insert("color", frame=f)
    # fog: its front runs in from behind the lens to past the sun in the first 2.6 s; it keeps
    # streaming toward the sun; it thins away as the stage clears
    leave = 1 - smooth01((t - tl.CLEAR_START - 0.1) / 1.1)
    fog_density.default_value = 5.0 * leave
    fog_density.keyframe_insert("default_value", frame=f)
    fog_glow.default_value = 0.8 * (0.5 + 0.4 * pre + 0.3 * up) * leave * (1 if DARK else 1.5)
    fog_glow.keyframe_insert("default_value", frame=f)
    dawnlit = smooth01((t - T_BREAK + 1.0) / 4.0)
    fog_glow_colour.default_value = mixc(hex_rgb(0x7E8AA0), mixc(col, (1, 0.95, 0.88), 0.5), dawnlit)   # cool blue before dawn
    fog_glow_colour.keyframe_insert("default_value", frame=f)
    haze_density.default_value = 0.035 * smooth01((t - T_BREAK + 0.5) / 2.5) * (1 - smooth01((t - tl.CLEAR_START) / 1.2))
    haze_density.keyframe_insert("default_value", frame=f)
    # the sky's own light: cool before dawn, warming with the sun
    warm = smooth01((t - T_BREAK + 1.0) / 4.0)
    amb = mixc(AMBIENT[0][0], AMBIENT[1][0], warm)
    bg.inputs["Color"].default_value = amb
    bg.inputs["Color"].keyframe_insert("default_value", frame=f)
    bg.inputs["Strength"].default_value = (AMBIENT[0][1] + (AMBIENT[1][1] - AMBIENT[0][1]) * warm) * (0.35 + 0.65 * pre)
    bg.inputs["Strength"].keyframe_insert("default_value", frame=f)
    # focus: wide open while sheets sweep past the lens (soft), closing down as the scene settles
    cam_data.dof.aperture_fstop = 1.2 + 4.4 * smooth01((t - 6.0) / 6.5)
    cam_data.dof.keyframe_insert("aperture_fstop", frame=f)
    light_data.keyframe_insert("energy", frame=f)
    light_data.color = col[:3]
    light_data.keyframe_insert("color", frame=f)
    for node, k, layer, rim_em in rim_values:
        far = tl.depth01(layer)
        lit = smooth01((t - lit_time(layer)) / 0.9)
        glow = 0.5 * pre * (0.4 + 0.6 * far)               # the low glow before the light arrives
        node.outputs[0].default_value = 0.22 * k * (glow + 7.0 * lit * (0.35 + 0.65 * up)) * (0.6 + 0.6 * far)
        node.outputs[0].keyframe_insert("default_value", frame=f)
        rim_em.inputs["Color"].default_value = col
        rim_em.inputs["Color"].keyframe_insert("default_value", frame=f)
    fill_data.energy = (0 if t < 0.8 else 35 * min(1, (t - 0.8) / 2.5) * (1 - 0.6 * up)) * (1 if DARK else 1.6)
    fill_data.keyframe_insert("energy", frame=f)
    em = sun.data.materials[0].node_tree.nodes[sun.data.materials[0]["emission_node"]]
    em.inputs["Strength"].default_value = 0.3 + 1.25 * up if DARK else 0.6 + 2.6 * up
    em.inputs["Strength"].keyframe_insert("default_value", frame=f)
    halo_strength.default_value = (0.15 * pre + 2.2 * up) * (1 if DARK else 1.4)
    halo_strength.keyframe_insert("default_value", frame=f)
    halo_alpha.default_value = min(1.0, 0.2 * pre + 0.75 * up)
    halo_alpha.keyframe_insert("default_value", frame=f)
    halo_em.inputs["Color"].default_value = col
    halo_em.inputs["Color"].keyframe_insert("default_value", frame=f)
    for socket, layer in self_values:
        socket.default_value = 0 if DARK else (0.08 + 0.06 * pre)
        socket.keyframe_insert("default_value", frame=f)
    for socket, layer, air_mul in air_values:
        lit = smooth01((t - lit_time(layer)) / 1.4)
        dep = tl.depth01(layer) ** 1.3 * (0.6 if layer["kind"] == "cloud" else 1.0)
        socket.default_value = dep * (0.02 + 0.05 * pre + 0.16 * up * (0.4 + 0.6 * lit)) * (1 if DARK else 0.4)
        socket.keyframe_insert("default_value", frame=f)
        air_mul.inputs[7].default_value = mixc(FAR, col, 0.3)
        air_mul.inputs[7].keyframe_insert("default_value", frame=f)
    scene.view_settings.exposure = (-1.4 + 1.2 * pre + 0.4 * up) if DARK else (-0.7 + 0.6 * pre + 0.3 * up)
    scene.view_settings.keyframe_insert("exposure", frame=f)

# ---------------------------------------------------------------- compositing
def setup_compositor():
    tree = None
    if hasattr(scene, "compositing_node_group"):
        tree = bpy.data.node_groups.new("AlborComp", "CompositorNodeTree")
        scene.compositing_node_group = tree
        grp_out = tree.nodes.new("NodeGroupOutput")
        tree.interface.new_socket("Image", in_out="OUTPUT", socket_type="NodeSocketColor")
        out_node, out_socket = grp_out, 0
    else:
        scene.use_nodes = True
        tree = scene.node_tree
        tree.nodes.clear()
        out_node = tree.nodes.new("CompositorNodeComposite")
        out_socket = 0
    rl = tree.nodes.new("CompositorNodeRLayers")
    glare = tree.nodes.new("CompositorNodeGlare")
    streak = tree.nodes.new("CompositorNodeGlare")
    def set_in(node, name, value):
        if name in node.inputs:
            try:
                node.inputs[name].default_value = value
            except Exception as error:
                print("compositor input", name, error)
    # Blender 5: the glare type is an input (a menu), not a property.
    set_in(glare, "Type", "Bloom")
    set_in(glare, "Threshold", 1.1)
    set_in(glare, "Size", 0.7)
    set_in(glare, "Strength", 0.9)
    set_in(streak, "Type", "Streaks")
    set_in(streak, "Streaks", 2)                 # left and right: one horizontal anamorphic line
    set_in(streak, "Streaks Angle", 0.0)
    set_in(streak, "Threshold", 2.0)
    set_in(streak, "Strength", 0.25)
    set_in(streak, "Fade", 0.96)
    set_in(streak, "Color Modulation", 0.5)
    def set_input_or_attr(node, name, value):
        if name in node.inputs:
            node.inputs[name].default_value = value
    lens = tree.nodes.new("CompositorNodeLensdist")
    set_input_or_attr(lens, "Dispersion", 0.012)
    set_input_or_attr(lens, "Distortion", -0.01)
    tree.links.new(rl.outputs["Image"], glare.inputs["Image"])
    tree.links.new(glare.outputs["Image"], streak.inputs["Image"])
    tree.links.new(streak.outputs["Image"], lens.inputs["Image"])
    # With a transparent film the bloom lands where there's no paper: raise the alpha to cover
    # it (alpha = max(alpha, brightest channel)), so the glow survives onto the desktop.
    def node(*names):
        for n in names:
            try:
                return tree.nodes.new(n)
            except Exception:
                pass
        raise RuntimeError(names)
    sep = node("CompositorNodeSeparateColor", "CompositorNodeSepRGBA")
    tree.links.new(lens.outputs["Image"], sep.inputs[0])
    def mx(a_sock, b_sock):
        m = node("ShaderNodeMath", "CompositorNodeMath")
        m.operation = "MAXIMUM"
        tree.links.new(a_sock, m.inputs[0])
        tree.links.new(b_sock, m.inputs[1])
        return m.outputs[0]
    peak = mx(mx(sep.outputs[0], sep.outputs[1]), sep.outputs[2])
    alpha = mx(peak, rl.outputs["Alpha"])
    clamp = node("ShaderNodeMath", "CompositorNodeMath")
    clamp.operation = "MINIMUM"
    tree.links.new(alpha, clamp.inputs[0])
    clamp.inputs[1].default_value = 1.0
    setalpha = node("CompositorNodeSetAlpha")
    if "Type" in setalpha.inputs:
        try:
            setalpha.inputs["Type"].default_value = "Replace Alpha"
        except Exception as error:
            print("set alpha type", error)
    elif hasattr(setalpha, "mode"):
        setalpha.mode = "REPLACE_ALPHA"
    tree.links.new(lens.outputs["Image"], setalpha.inputs["Image"])
    tree.links.new(clamp.outputs[0], setalpha.inputs["Alpha"])
    tree.links.new(setalpha.outputs["Image"], out_node.inputs[out_socket])

try:
    if "--nocomp" not in argv:
        setup_compositor()
except Exception as error:
    print("compositor skipped:", error)

if "--nofog" in argv:
    # the scene without the fog: drop the simulation, its sources, colliders, fan and haze
    for o in list(bpy.data.objects):
        if o.name in ("fog", "fan", "haze") or o.name.startswith("cloud-") or o.name.endswith("-solid"):
            bpy.data.objects.remove(o, do_unlink=True)
if SAVE:
    bpy.ops.wm.save_as_mainfile(filepath=SAVE)
    if "--saveonly" in argv:
        sys.exit(0)
os.makedirs(OUT, exist_ok=True)
import time as _time
_t0 = _time.time()
bake_fog()
print(f"fog baked in {_time.time() - _t0:.0f} s")
print(f"Albor intro: rendering {MODE} frames {START}-{END} at {w}x{h}")
if "--sidecam" in argv:
    # debug: an orthographic side view of the whole domain, paper hidden, fog bright
    side = bpy.data.cameras.new("side")
    side.type = "ORTHO"
    side.ortho_scale = 40
    sc = bpy.data.objects.new("side", side)
    scene.collection.objects.link(sc)
    sc.location = (40, 5.5, -1.5)
    sc.rotation_euler = (math.radians(90), 0, math.radians(90))
    scene.camera = sc
    scene.render.film_transparent = False
    for name, o in objects.items():
        o.hide_render = True
    for o in bpy.data.objects:
        if o.name.endswith("-solid"):
            o.hide_render = False
FRAMES = arg("--frames", "")
if FRAMES:
    for f in [int(v) for v in FRAMES.split(",")]:
        scene.frame_set(f)
        scene.render.filepath = os.path.join(OUT, f"f_{f:04d}.png")
        bpy.ops.render.render(write_still=True)
else:
    bpy.ops.render.render(animation=True)
