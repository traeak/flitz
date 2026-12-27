# Part of the Zig port of FLTK 2; see COPYING at the top of the repository.
# Makes variable.ttf, and prints what the test "fonts that vary" expects:
#   python3 variable.py DIRECTORY
# A font of our own with a weight and an italic axis. Its glyphs have straight and curved parts, points that move along with
# their neighbors, and one is made of others.
from fontTools.designspaceLib import AxisDescriptor, DesignSpaceDocument, InstanceDescriptor, SourceDescriptor
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.areaPen import AreaPen
from fontTools.pens.boundsPen import ControlBoundsPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont
from fontTools.varLib import build
import sys

order = ['.notdef', 'A', 'B', 'C', 'space']

def master(stem, lean, wide):
    fb = FontBuilder(1000, isTTF=True)
    fb.setupGlyphOrder(order)
    fb.setupCharacterMap({ord('A'): 'A', ord('B'): 'B', ord('C'): 'C', ord(' '): 'space', 0x10fff3: 'A'})
    glyphs = {}
    at = lambda x, y: (x + lean * y // 700, y)
    # A frame, with points in its sides that need nothing of their own.
    pen = TTGlyphPen(None)
    outer = [(50, 0), (50, 350), (50, 700), (250, 700), (450 + wide, 700), (450 + wide, 350), (450 + wide, 0), (250, 0)]
    inner = [(50 + stem, stem), (450 + wide - stem, stem), (450 + wide - stem, 700 - stem), (50 + stem, 700 - stem)]
    for points in (outer, inner):
        pen.moveTo(at(*points[0]))
        for p in points[1:]: pen.lineTo(at(*p))
        pen.closePath()
    glyphs['A'] = pen.glyph()
    pen = TTGlyphPen(None)
    pen.moveTo(at(100, 0)); pen.lineTo(at(100, 500)); pen.lineTo(at(100 + stem, 500))
    pen.qCurveTo(at(300 + stem, 500), at(300 + stem, 250), at(200 + stem, 100)); pen.lineTo(at(100 + stem, 0)); pen.closePath()
    glyphs['B'] = pen.glyph()
    pen = TTGlyphPen({k: None for k in order})
    pen.addComponent('A', (1, 0, 0, 1, 0, 0)); pen.addComponent('B', (0.5, 0, 0, 0.5, 500 + wide, 100 + stem))
    glyphs['C'] = pen.glyph()
    for k in ('.notdef', 'space'): glyphs[k] = TTGlyphPen(None).glyph()
    fb.setupGlyf(glyphs)
    widths = {'.notdef': 500, 'A': 500 + wide, 'B': 400 + stem, 'C': 900 + wide, 'space': 200 + stem}
    fb.setupHorizontalMetrics({g: (widths[g], fb.font['glyf'][g].xMin if hasattr(fb.font['glyf'][g], 'xMin') else 0) for g in order})
    fb.setupHorizontalHeader(ascent=800, descent=-200)
    fb.setupNameTable({'familyName': 'Outline Vary Normal', 'styleName': 'Regular', 'typographicFamily': 'Outline Vary'})
    fb.setupOS2(); fb.setupPost(keepGlyphNames=False)
    return fb.font

d = DesignSpaceDocument()
d.addAxis(AxisDescriptor(name='Weight', tag='wght', minimum=200, default=400, maximum=900, map=[(200, 200), (400, 400), (700, 620), (900, 900)]))
d.addAxis(AxisDescriptor(name='Italic', tag='ital', minimum=0, default=0, maximum=1))
for weight, italic, stem, lean, wide in [(400, 0, 80, 0, 0), (200, 0, 30, 0, -40), (620, 0, 140, 0, 30), (900, 0, 170, 0, 120), (400, 1, 70, 140, -10), (900, 1, 150, 170, 90)]:
    d.addSource(SourceDescriptor(font=master(stem, lean, wide), location={'Weight': weight, 'Italic': italic}))
for name, weight, italic in [('Light', 200, 0), ('Regular', 400, 0), ('Bold', 620, 0), ('Black', 900, 0), ('Light Italic', 200, 1), ('Italic', 400, 1), ('Black Italic', 900, 1)]:
    d.addInstance(InstanceDescriptor(styleName=name, familyName='Outline Vary', location={'Weight': weight, 'Italic': italic}))
font, _, _ = build(d)
for tag in ('STAT', 'DSIG'):
    if tag in font: del font[tag]
path = sys.argv[1] + '/variable.ttf'
font.save(path)
font = TTFont(path)
print('//', sorted(font.keys()))
for weight, italic in [(400, 0), (200, 0), (300, 0), (500, 0), (700, 0), (800, 0), (900, 0), (400, 1), (700, 1), (900, 1)]:
    glyphs = font.getGlyphSet(location={'wght': weight, 'ital': italic})
    for k in 'ABC ':
        name = font.getBestCmap()[ord(k)]
        box = ControlBoundsPen(glyphs); glyphs[name].draw(box)
        area = AreaPen(glyphs); glyphs[name].draw(area)
        print(".{ .weight = %d, .is_italic = %s, .c = '%s', .width = %g, .box = .{ %s }, .area = %.0f }," % (weight, 'true' if italic else 'false', k, round(glyphs[name].width, 2), ', '.join('%g' % round(v, 2) for v in (box.bounds or (0, 0, 0, 0))), abs(area.value)))
