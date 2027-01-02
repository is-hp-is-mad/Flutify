import sys
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
def make(path,name,zero):
    W=600
    digits=[0x30,0x660,0x6F0]
    names=['.notdef','blank','none','block']
    cmap={0x3A:'none',0x20:'none',0x2E:'none',0x2D:'none',0x2212:'none'}
    for b in digits:
        for i in range(10): cmap[b+i]='blank' if i==0 else 'block'
    fb=FontBuilder(100,isTTF=True); fb.setupGlyphOrder(names); fb.setupCharacterMap(cmap)
    def empty(): return TTGlyphPen(None).glyph()
    p=TTGlyphPen(None); p.moveTo((0,-20)); p.lineTo((0,80)); p.lineTo((W,80)); p.lineTo((W,-20)); p.closePath()
    fb.setupGlyf({'.notdef':empty(),'blank':empty(),'none':empty(),'block':p.glyph()})
    fb.setupHorizontalMetrics({'.notdef':(0,0),'blank':(W if zero else 0,0),'none':(0,0),'block':(W,0)})
    fb.setupHorizontalHeader(ascent=80,descent=-20); fb.setupNameTable({'familyName':name,'styleName':'Regular','psName':name,'fullName':name})
    fb.setupOS2(sTypoAscender=80,sTypoDescender=-20,usWinAscent=80,usWinDescent=20); fb.setupPost(); fb.save(path)
make(sys.argv[1]+'/ZZMaskA.ttf','ZZMaskA',True); make(sys.argv[1]+'/ZZMaskB.ttf','ZZMaskB',False)
