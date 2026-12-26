"""Bake a local, symmetric shooting gallery for the offline armory preview.

Run with Blender's bpy module. The exact center of the image is the sight line.
"""
import argparse
import math
from pathlib import Path

import bpy
import studio
from catalog import GUNS
from geometry import Model, PALETTE, X, Y


def gallery():
    PALETTE.update({
        'wall': ('5b6c73', .05, .92, 6), 'tiles': ('374650', .13, .77, 6),
        'ceiling': ('283039', .05, .80, 6), 'tread': ('313e46', .23, .54, 6),
        'paint': ('ffe9ba', .02, .57, 6), 'cork': ('946443', .03, .77, 7),
        'lamp': ('fff6de', .0, .6, 3), 'light': ('ff8932', .0, .6, 3),
        'pale': ('77e5f2', .0, .6, 3), 'signal': ('ef4615', .0, .60, 6),
        'ring': ('141f29', .03, .79, 6),
    })
    room = Model(GUNS[0])
    box, cyl = room.box, room.cylinder

    # Ribbed acoustic treatment, suspended luminaires and steel target carriers.
    box('void', (0, 0, -11.05), (15, 5.8, .14))
    box('ceiling', (0, 2.4, -5.3), (15, .22, 12))
    box('void', (0, -1.85, -5.3), (15, .17, 12))
    for i in range(-14, 15):
        box('tiles', (i * .50, .25, -10.9), (.485, 4.8, .15), .014)
        for y in (-1.12, 1.45):
            cyl('black', (i * .5, y, -10.8), .025, .05)
    for i in range(13):
        for j in range(-4, 5):
            box('tread', (j * 1.61, -1.72, -.86 * i), (1.596, .09, .848), .006)
    for i in range(15):
        z = -.6 - i * .72
        box('black', (0, 2.21, z), (14.7, .15, .19))
        box('carbon', (0, 2.08, z), (14.7, .27, .10), .014, rx=.39)
        if i % 3 == 0:
            for x in (-3, 0, 3):
                box('steel', (x, 1.91, z), (2.04, .09, .30))
                box('lamp', (x, 1.85, z), (1.88, .04, .23))
                studio.light((x, 1.77, z), (x, -1.6, z - .8), 60, 1.8, .26, (.82, .93, 1.))
    for sign in (-1, 1):
        box('wall', (sign * 6.45, 0, -5.3), (.19, 7, 12))
        for i in range(48):
            z = -10.85 + i * .23
            box('cork' if i % 3 == 0 else 'walnut', (sign * 6.21, .35, z), (.31, 3.95, .15), .014)
        for y in (-1.13, .93):
            box('black', (sign * 6.0, y, -5.4), (.17, .18, 11.3))
            box('light', (sign * 5.90, y, -5.4), (.037, .035, 11.3))
            studio.light((sign * 5.76, y + .03, -6), (sign * 6.4, y + .5, -6), 156, 8, .12, (1., .41, .12))
        for x in (1.51, 4.55):
            x *= sign
            box('steel', (x, 0, -10.55), (.33, 5., .48), .018)
            box('light', (x, .32, -10.30), (.041, 3.7, .03))
            box('black', (x, -1.64, -5.4), (.18, .115, 11))
            box('pale', (x, -1.57, -5.4), (.025, .021, 11))
            for i in range(12):
                box('paint', (x + sign * .17, -1.67, -i * .8 - .67), (.118, .006, .039))
        for i in range(5):
            box('black', (sign * 5.88, .16, -10 + i * 2.34), (.24, 4.3, .20))
    for x, z, scale in ((-3, -9.75, .76), (0, -7.90, 1), (3, -9.75, .76)):
        box('steel', (x, 1.78, -5.4), (.11, .13, 11))
        box('black', (x, 1.65, z), (.60, .21, .40))
        box('pale', (x, 1.65, z + .212), (.26, .029, .04))
        for dx in (-.18, .18):
            cyl('steel', (x + dx, 1, z), .016, 1.2, Y)
        box('rubber', (x, .78 * scale, z), (.81, .18, .105))
        cyl('steel', (x, 0, z), .855 * scale, .12, n=112)
        for i, (radius, mat) in enumerate(((.839, 'ring'), (.78, 'paint'), (.694, 'ring'),
                                           (.68, 'paint'), (.57, 'ring'), (.49, 'paint'),
                                           (.474, 'ring'), (.353, 'paint'), (.335, 'ring'),
                                           (.21, 'signal'), (.065, 'paint'))):
            cyl(mat, (x, 0, z + .067 + i * .005), radius * scale, .006, n=144)
        for sign in (-1, 1):
            cyl('rim', (x + sign * .19, .797 * scale, z + .087), .017, .03)
        studio.light((x, 1.45, z + 1.42), (x, -.18, z), 115, 1.6, .5, (1., .87, .72))
    studio.light((0, 1., -9.3), (0, .5, -10.73), 158, 8., .43, (.39, .78, 1.))
    studio.assemble(room)


def render(out, width, samples, gpu):
    scene = studio.setup(samples, gpu, (width, round(width * .60)), alpha=False)
    lens = studio.camera((0, 0, 0), (0, 0, -10), 10).data
    lens.type = 'PERSP'
    lens.sensor_fit = 'VERTICAL'
    lens.sensor_height = 24
    lens.lens = 12 / math.tan(math.radians(26))
    gallery()
    scene.render.image_settings.file_format = "JPEG"
    scene.render.image_settings.quality = 93
    scene.render.filepath = str(out.resolve())
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', type=Path)
    parser.add_argument('--width', type=int, default=2304)
    parser.add_argument('--samples', type=int, default=48)
    parser.add_argument('--gpu')
    render(**vars(parser.parse_args()))
