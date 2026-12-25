#!/usr/bin/env python3
# Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
# Copyright 1998-2011 by Bill Spitzak and others.
# Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
# see COPYING at the top of the repository.

# Makes small fonts with glyphs in colors, of every kind that is read. Needs fontTools:
#   python3 emoji.py DIRECTORY
#
# emoji_colr.ttf has layers and gradients, emoji_cbdt.ttf and emoji_sbix.ttf have pictures.

import struct, sys, zlib
from fontTools.colorLib.builder import buildCOLR, buildCPAL
from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import newTable
from fontTools.ttLib.tables import otTables as ot
from fontTools.ttLib.tables import BitmapGlyphMetrics, C_B_D_T_, E_B_L_C_, sbixGlyph, sbixStrike

names = ['old', 'linear', 'radial', 'sweep', 'mixed', 'turned', 'clipped', 'endless', 'ink', 'repeated']
codes = {0x1f600 + i: n for i, n in enumerate(names)}
others = {0x31: 'one', 0x200d: 'joiner', 0x20e3: 'keycap', 0x1f1e9: 'letterD', 0x1f1ea: 'letterE', 0x1f468: 'man', 0x1f469: 'woman', 0x1f3fd: 'skin'}
ligatures = {'both': 'man joiner woman', 'flag': 'letterD letterE', 'oneKey': 'one keycap', 'manSkin': 'man skin'}
shapes = {'whole': (0, 0, 1000, 1000), 'half': (0, 0, 500, 1000), 'middle': (250, 250, 750, 750)}

def start(order, characters, boxes):
    fb = FontBuilder(1000, isTTF=True)
    fb.setupGlyphOrder(order)
    fb.setupCharacterMap(characters)
    glyphs = {}
    for name in order:
        pen = TTGlyphPen(None)
        if name in boxes:
            x0, y0, x1, y1 = boxes[name]
            pen.moveTo((x0, y0)); pen.lineTo((x0, y1)); pen.lineTo((x1, y1)); pen.lineTo((x1, y0)); pen.closePath()
        glyphs[name] = pen.glyph()
    fb.setupGlyf(glyphs)
    fb.setupHorizontalMetrics({n: (0 if n == 'joiner' else 1000, boxes.get(n, [0])[0]) for n in order})
    fb.setupHorizontalHeader(ascent=1000, descent=0)
    fb.setupOS2(sTypoAscender=1000, usWinAscent=1000, usWinDescent=0)
    fb.setupPost()
    addOpenTypeFeaturesFromString(fb.font, 'languagesystem DFLT dflt; feature ccmp {' + ''.join(f'sub {parts} by {name};' for name, parts in ligatures.items()) + '} ccmp;')
    return fb

def save(fb, family):
    fb.setupNameTable(dict(familyName=family, styleName='Regular'))
    fb.font['head'].created = fb.font['head'].modified = 0
    fb.font.recalcTimestamp = False
    fb.font.save(f'{sys.argv[1]}/{family}.ttf')

everything = ['.notdef'] + names + list(others.values()) + list(ligatures)

# Layers

fb = start(everything + list(shapes), codes | others, shapes)
palette = [(1, 0, 0, 1), (0, 0, 1, 1), (0, 1, 0, 1), (1, 1, 1, 0.5)]
red, blue, green, pale, ink = 0, 1, 2, 3, 0xffff
P = ot.PaintFormat
def solid(color, alpha=1): return dict(Format=P.PaintSolid, PaletteIndex=color, Alpha=alpha)
def glyph(name, paint): return dict(Format=P.PaintGlyph, Glyph=name, Paint=paint)
def line(*stops, extend='pad'): return dict(Extend=extend, ColorStop=[dict(StopOffset=o, PaletteIndex=c, Alpha=a) for o, c, a in stops])
def layers(*list): return dict(Format=P.PaintColrLayers, Layers=[*list])
def one(name): return dict(Format=P.PaintColrGlyph, Glyph=name)
new = {
    'linear': glyph('whole', dict(Format=P.PaintLinearGradient, ColorLine=line((0, red, 1), (1, blue, 1)), x0=0, y0=0, x1=1000, y1=0, x2=0, y2=1000)),
    'radial': glyph('whole', dict(Format=P.PaintRadialGradient, ColorLine=line((0, red, 1), (1, blue, 1)), x0=500, y0=500, r0=0, x1=500, y1=500, r1=500)),
    'sweep': glyph('whole', dict(Format=P.PaintSweepGradient, ColorLine=line((0, red, 1), (0.5, red, 1), (0.5, blue, 1), (1, blue, 1)), centerX=500, centerY=500, startAngle=0, endAngle=360)),
    # The second one is left out where the first one is.
    'mixed': dict(Format=P.PaintComposite, CompositeMode='src_out', SourcePaint=glyph('whole', solid(green)), BackdropPaint=glyph('half', solid(red))),
    'turned': dict(Format=P.PaintRotateAroundCenter, angle=90, centerX=500, centerY=500, Paint=glyph('half', solid(red))),
    'clipped': layers(glyph('whole', solid(blue)), dict(Format=P.PaintScaleAroundCenter, scaleX=0.5, scaleY=0.5, centerX=0, centerY=0, Paint=one('linear'))),
    'endless': layers(glyph('whole', solid(red)), one('endless')),
    'ink': layers(glyph('whole', solid(ink)), glyph('middle', solid(red, 0.5))),
    'repeated': glyph('whole', dict(Format=P.PaintLinearGradient, ColorLine=line((0, red, 1), (0.25, blue, 1), extend='reflect'), x0=0, y0=0, x1=1000, y1=0, x2=0, y2=1000)),
    'both': glyph('whole', solid(green)), 'flag': glyph('whole', solid(blue)), 'oneKey': glyph('whole', solid(red)), 'manSkin': glyph('half', solid(green)),
    'man': glyph('middle', solid(red)), 'woman': glyph('middle', solid(blue)),
}
fb.font['CPAL'] = buildCPAL([palette])
fb.font['COLR'] = buildCOLR(new | {'old': [('whole', red), ('middle', blue), ('half', pale)]}, glyphMap=fb.font.getReverseGlyphMap(),
    clipBoxes={'linear': (0, 0, 1000, 500)}, allowLayerReuse=False)
save(fb, 'emoji_colr')

# Pictures

def png(size, color):
    def part(kind, data): return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    # The left half is empty.
    rows = b''.join(b'\0' + bytes(4) * (size // 2) + bytes(color) * (size - size // 2) for _ in range(size))
    return b'\x89PNG\r\n\x1a\n' + part(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0)) + part(b'IDAT', zlib.compress(rows, 9)) + part(b'IEND', b'')

colors = {8: (255, 0, 0, 255), 16: (0, 255, 0, 255), 32: (0, 0, 255, 255)}
with_picture = ['old', 'linear', 'both']

def metrics(size, big):
    m = (BitmapGlyphMetrics.BigGlyphMetrics if big else BitmapGlyphMetrics.SmallGlyphMetrics)()
    m.height = m.width = size
    if big:
        m.horiBearingX, m.horiBearingY, m.horiAdvance = 1, size - 2, size
        m.vertBearingX, m.vertBearingY, m.vertAdvance = 0, 0, size
    else: m.BearingX, m.BearingY, m.Advance = 1, size - 2, size
    return m

fb = start(everything, codes | others, {})
cblc, cbdt = newTable('CBLC'), newTable('CBDT')
cblc.version = cbdt.version = 3.0
cblc.strikes, cbdt.strikeData = [], []
for (size, color), index_format, image_format in zip(colors.items(), (1, 3, 5), (17, 18, 19)):
    strike = E_B_L_C_.Strike()
    b = strike.bitmapSizeTable
    b.colorRef, b.ppemX, b.ppemY, b.bitDepth, b.flags = 0, size, size, 32, 1
    for direction in ('hori', 'vert'):
        l = E_B_L_C_.SbitLineMetrics()
        for field in ('ascender', 'descender', 'widthMax', 'caretSlopeNumerator', 'caretSlopeDenominator', 'caretOffset', 'minOriginSB', 'minAdvanceSB', 'maxBeforeBL', 'minAfterBL', 'pad1', 'pad2'): setattr(l, field, 0)
        l.ascender = l.widthMax = size
        setattr(b, direction, l)
    data = {}
    for name in with_picture:
        g = getattr(C_B_D_T_, f'cbdt_bitmap_format_{image_format}')(b'', fb.font)
        if image_format != 19: g.metrics = metrics(size, image_format == 18)
        g.imageData = png(size, color)
        data[name] = g
    # One for glyphs next to each other, except for the last kind that has a list.
    for group in ([with_picture] if index_format == 5 else [with_picture[:2], with_picture[2:]]):
        s = getattr(E_B_L_C_, f'eblc_index_sub_table_{index_format}')(b'', fb.font)
        s.names, s.indexFormat, s.imageFormat = group, index_format, image_format
        if index_format == 5: s.metrics, s.imageSize = metrics(size, True), 4 + len(png(size, color))
        strike.indexSubTables.append(s)
    cblc.strikes.append(strike)
    cbdt.strikeData.append(data)
fb.font['CBLC'], fb.font['CBDT'] = cblc, cbdt
fb.font['maxp'].tableVersion = 0x5000
del fb.font['glyf'], fb.font['loca']
save(fb, 'emoji_cbdt')

fb = start(everything, codes | others, {})
sbix = newTable('sbix')
for size, color in colors.items():
    strike = sbixStrike.Strike(ppem=size, resolution=72)
    for name in with_picture:
        strike.glyphs[name] = sbixGlyph.Glyph(glyphName=name, graphicType='png ', originOffsetX=1, originOffsetY=-2, imageData=png(size, color))
    strike.glyphs['radial'] = sbixGlyph.Glyph(glyphName='radial', graphicType='dupe', referenceGlyphName='old')
    sbix.strikes[size] = strike
fb.font['sbix'] = sbix
save(fb, 'emoji_sbix')
