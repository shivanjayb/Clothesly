"""The showroom behind the clothes: a plaster wall and a wooden floor.

    python room.py --out DIR [--scale .4]

Writes room.png, lit for an overcast day. `pack.py` adds the sunshine, and the
app draws the rail and the clothes.
"""
import argparse, math, os

import bpy
from mathutils import Vector

W, H = 1290, 1720


def linear(c): return tuple((x / 12.92 if x <= .04045 else ((x + .055) / 1.055) ** 2.4) for x in c)


def nodes(name, rough):
    m = bpy.data.materials.new(name); m.use_nodes = True
    n, l = m.node_tree.nodes, m.node_tree.links
    b = n['Principled BSDF']; b.inputs['Roughness'].default_value = rough
    b.inputs['Specular IOR Level'].default_value = .25
    return m, n, l, b


def plaster():
    m, n, l, b = nodes('plaster', .9)
    at = n.new('ShaderNodeTexCoord')
    big = n.new('ShaderNodeTexNoise'); big.inputs['Scale'].default_value = 1.6; big.inputs['Detail'].default_value = 6; big.inputs['Roughness'].default_value = .62
    l.new(at.outputs['Object'], big.inputs['Vector'])
    ramp = n.new('ShaderNodeValToRGB')
    ramp.color_ramp.elements[0].color = (*linear((.945, .928, .902)), 1); ramp.color_ramp.elements[1].color = (*linear((.968, .953, .930)), 1)
    ramp.color_ramp.elements[0].position = .25; ramp.color_ramp.elements[1].position = .75
    l.new(big.outputs['Fac'], ramp.inputs['Fac']); l.new(ramp.outputs['Color'], b.inputs['Base Color'])
    fine = n.new('ShaderNodeTexNoise'); fine.inputs['Scale'].default_value = 9; fine.inputs['Detail'].default_value = 9; fine.inputs['Distortion'].default_value = .6
    l.new(at.outputs['Object'], fine.inputs['Vector'])
    bump = n.new('ShaderNodeBump'); bump.inputs['Strength'].default_value = .22; bump.inputs['Distance'].default_value = .012
    l.new(fine.outputs['Fac'], bump.inputs['Height']); l.new(bump.outputs['Normal'], b.inputs['Normal'])
    return m


def oak():
    m, n, l, b = nodes('oak', .42)
    at = n.new('ShaderNodeTexCoord')
    plank = n.new('ShaderNodeTexBrick')
    plank.inputs['Scale'].default_value = 1; plank.inputs['Brick Width'].default_value = 1.7; plank.inputs['Row Height'].default_value = .16
    plank.inputs['Mortar Size'].default_value = .0015; plank.inputs['Mortar'].default_value = (.16, .10, .06, 1)
    plank.inputs['Color1'].default_value = (.50, .335, .20, 1); plank.inputs['Color2'].default_value = (.60, .42, .265, 1)
    l.new(at.outputs['Object'], plank.inputs['Vector'])
    stretch = n.new('ShaderNodeMapping'); stretch.inputs['Scale'].default_value = (1.2, 22, 1)
    l.new(at.outputs['Object'], stretch.inputs['Vector'])
    grain = n.new('ShaderNodeTexNoise'); grain.inputs['Scale'].default_value = 3; grain.inputs['Detail'].default_value = 8
    l.new(stretch.outputs['Vector'], grain.inputs['Vector'])
    mix = n.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.blend_type = 'MULTIPLY'; mix.inputs['Factor'].default_value = .5
    l.new(plank.outputs['Color'], mix.inputs['A']); l.new(grain.outputs['Color'], mix.inputs['B'])
    bright = n.new('ShaderNodeBrightContrast'); bright.inputs['Bright'].default_value = .10
    l.new(mix.outputs['Result'], bright.inputs['Color']); l.new(bright.outputs['Color'], b.inputs['Base Color'])
    return m


def box(size, at, mat):
    bpy.ops.mesh.primitive_cube_add(size=1, location=at); o = bpy.context.object
    o.scale = size; o.data.materials.append(mat); return o


def scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = 'CYCLES'; s.cycles.device = 'CPU'; s.cycles.samples = 40; s.cycles.use_denoising = True; s.cycles.max_bounces = 6
    s.view_settings.view_transform = 'Standard'
    s.world = bpy.data.worlds.new('w'); s.world.use_nodes = True
    bg = s.world.node_tree.nodes['Background']; bg.inputs[0].default_value = (.985, .99, 1, 1)
    bg.inputs[1].default_value = 1.0
    bpy.ops.mesh.primitive_plane_add(size=12, location=(0, 0, 3), rotation=(math.pi / 2, 0, 0)); bpy.context.object.data.materials.append(plaster())
    bpy.ops.mesh.primitive_plane_add(size=12, location=(0, -6, 0)); bpy.context.object.data.materials.append(oak())
    white, *_ = nodes('trim', .5); white.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (*linear((.93, .915, .89)), 1)
    b = box((12, .018, .11), (0, -.009, .055), white); m = b.modifiers.new('b', 'BEVEL'); m.width = .003

    def light(kind, loc, target, power, **kw):
        d = bpy.data.lights.new('l', kind); d.energy = power
        for k, v in kw.items(): setattr(d, k, v)
        o = bpy.data.objects.new('l', d); o.location = loc
        o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
        bpy.context.collection.objects.link(o)
    # Two ceiling spots wash the wall where the clothes hang.
    for x in (-.62, .62):
        light('SPOT', (x, -1.25, 3.1), (x, 0, 1.2), 26, spot_size=math.radians(74), spot_blend=1, shadow_soft_size=.12, color=(1, .93, .84))
    cam = bpy.data.cameras.new('c'); cam.lens = 50; cam.sensor_fit = 'VERTICAL'; cam.sensor_height = 24
    for l in bpy.data.objects:
        if l.type == 'LIGHT': l.visible_camera = False
    o = bpy.data.objects.new('c', cam); bpy.context.collection.objects.link(o)
    tall = 2.36                                                  # metres of wall from top to bottom of the picture
    dist = tall / 2 / (12 / 50)
    o.location = (0, -dist, 1.02); o.rotation_euler = (math.pi / 2, 0, 0)
    s.camera = o
    s.render.resolution_x, s.render.resolution_y = W, H
    return s


if __name__ == '__main__':
    a = argparse.ArgumentParser(); a.add_argument('--out', default='out'); a.add_argument('--scale', type=float, default=1)
    o = a.parse_args(); os.makedirs(o.out, exist_ok=True)
    s = scene()
    s.render.resolution_percentage = round(100 * o.scale)
    s.render.filepath = os.path.join(os.path.abspath(o.out), 'room.png')
    bpy.ops.render.render(write_still=True)
