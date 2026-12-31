import plistlib,sys,uuid
p=sys.argv[1]; s=plistlib.load(open(p,'rb'))
def w(kind,size):
    ext='com.flutify.music.flutifyApp.Widgets'
    return {'iconType':'custom','gridSize':size,'uniqueIdentifier':str(uuid.uuid4()).upper(),'elements':[{'elementType':'widget','uniqueIdentifier':str(uuid.uuid4()).upper(),'widgetIdentifier':kind,'kind':kind,'bundleIdentifier':ext,'extensionBundleIdentifier':ext,'containerBundleIdentifier':'com.flutify.music.flutifyApp'}]}
s['iconLists']=[[w('UpNext','large'),w('AlbumCard','medium')],[w('Cover','small'),w('AlbumCard','small'),w('UpNext','medium'),w('NowPlaying','small'),w('NowPlaying','medium')],[w('AlbumCard','large'),w('Cover','small')],[w('Cover','large')]]+s['iconLists']
plistlib.dump(s,open(p,'wb'),fmt=plistlib.FMT_BINARY)
