#!/bin/bash
# TEMPORARY. Makes a small project of only the cards: $1 = target, $2 = preview|build
set -e
src=$PWD/ohos; p=$1; mkdir -p $p/entry/src/main/ets
cp -r $src/AppScope $src/hvigor $src/build-profile.json5 $p/
cp -r $src/entry/build-profile.json5 $p/entry/
cp -r $src/entry/src/main/{resources,module.json5} $p/entry/src/main/
cp -r $src/entry/src/main/ets/cards $p/entry/src/main/ets/
sed -i -E "s/\"runtimeOS\": \"HarmonyOS\"/\"runtimeOS\": \"OpenHarmony\", \"compileSdkVersion\": \"26.0.0\"/; s/\"[0-9.]+\(([0-9]+)\)\"/\1/" $p/build-profile.json5
sed -i 's/"phone"/"default"/' $p/entry/src/main/module.json5
echo 'import { appTasks } from "@ohos/hvigor-ohos-plugin"; export default { system: appTasks, plugins: [] };' > $p/hvigorfile.ts
echo 'import { hapTasks } from "@ohos/hvigor-ohos-plugin"; export default { system: hapTasks, plugins: [] };' > $p/entry/hvigorfile.ts
echo '{ "modelVersion": "6.0.0", "name": "p", "version": "1.0.0", "description": "", "dependencies": {} }' > $p/oh-package.json5
echo '{ "name": "entry", "version": "1.0.0", "description": "", "main": "", "author": "", "license": "", "dependencies": {} }' > $p/entry/oh-package.json5
mkdir -p $p/entry/src/main/ets/entryability $p/entry/src/main/ets/pages
cat > $p/entry/src/main/ets/entryability/EntryAbility.ets <<'E'
import { UIAbility } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
export default class EntryAbility extends UIAbility {
  onWindowStageCreate(stage: window.WindowStage): void { stage.loadContent('pages/Index'); }
}
E
node - $p <<'E'
const fs = require('fs'); const p = process.argv[2] + '/entry/src/main/ets/';
const names = { NowPlayingCard: 'Now', AlbumCard: 'Album', CoverCard: 'Cover', UpNextCard: 'Next' };
let imports = '';
fs.mkdirSync(p + 'preview');
for (const f of ['CardParts', ...Object.keys(names).map((n) => 'pages/' + n)]) {
  let s = fs.readFileSync(p + 'cards/' + f + '.ets', 'utf8');
  s = s.replace("'memory://' + this.data.cover + BLURRED", "$r('app.media.backdrop')").replace(/'memory:\/\/' \+ [\w.]+/g, "$$r('app.media.cover')").replace(/'\.\.\/Card/g, "'./Card")
    .replace(/'\.\/CardModel'/g, "'../cards/CardModel'")
    .replace("@Entry(storage)\n", '').replace(/const storage.*\n/, '').replace("@LocalStorageProp('card') card", '@Prop card').replace(/^struct/m, 'export struct');
  const n = f.replace('pages/', '');
  fs.writeFileSync(p + 'preview/' + n + '.ets', s);
  if (names[n]) imports += `import { ${n} } from '../preview/${n}';\n`;
}
const card = (over) => over;
fs.writeFileSync(p + 'pages/Index.ets', `${imports}import { CardData, CardTrack, emptyCard } from '../cards/CardModel';
function labels(card: CardData): void {
  card.labels = { playPause: '播放或暂停', previous: '上一首', next: '下一首', openApp: '打开', empty: '未在播放', upNext: '接下来播放', queueEmpty: '队列里没有歌曲' };
}
function sample(cover: boolean, long: boolean): CardData {
  const card = emptyCard(); labels(card);
  card.hasTrack = true; card.title = long ? '一首名字特别特别长的歌曲用来看看会不会换行 (Extended Version)' : '夜曲'; card.artist = '周杰伦';
  card.from = '来自 深夜驾驶'; card.showsPause = long;
  if (cover) { card.cover = 'x'; card.base = '#1a2d6b'; card.control = '#3f4f83'; }
  card.queue = ['七里香', '以父之名', '一路向北', '晴天', '搁浅', '简单爱'].map((t: string): CardTrack => { return { id: t, title: t, artist: '周杰伦' }; });
  return card;
}
function none(): CardData { const card = emptyCard(); labels(card); return card; }
@Entry @Component struct Index {
  private a: CardData = sample(true, false); private b: CardData = sample(true, true); private c: CardData = sample(false, false); private d: CardData = none();
  @Builder frame(w: number, h: number, which: number, card: CardData) {
    Stack() {
      if (which === 0) { NowPlayingCard({ card: card }) } else if (which === 1) { AlbumCard({ card: card }) } else if (which === 2) { CoverCard({ card: card }) } else { UpNextCard({ card: card }) }
    }.width(w).height(h).borderRadius(18).clip(true).margin(6)
  }
  build() {
    Flex({ wrap: FlexWrap.Wrap }) {
      this.frame(150, 64, 0, this.a) this.frame(150, 64, 0, this.d) this.frame(150, 64, 0, this.c)
      this.frame(150, 150, 0, this.a) this.frame(318, 150, 0, this.b) this.frame(318, 150, 0, this.c)
      this.frame(150, 150, 1, this.b) this.frame(318, 150, 1, this.b) this.frame(318, 150, 1, this.a) this.frame(150, 150, 1, this.d)
      this.frame(318, 340, 1, this.b) this.frame(318, 340, 2, this.b) this.frame(318, 340, 3, this.a)
      this.frame(150, 150, 2, this.a) this.frame(150, 150, 2, this.b) this.frame(150, 150, 2, this.c) this.frame(150, 150, 2, this.d)
      this.frame(318, 340, 3, this.c) this.frame(318, 150, 3, this.a) this.frame(318, 340, 1, this.c)
    }.width('100%').height('100%').backgroundColor('#8899AA')
  }
}
`.replace(/\) this\./g, ')\n      this.'));
E
echo '{ "src": ["pages/Index"] }' > $p/entry/src/main/resources/base/profile/main_pages.json
python3 -c "
from PIL import Image, ImageDraw
im=Image.new('RGB',(480,480))
px=im.load()
for y in range(480):
  for x in range(480): px[x,y]=(30+x//4,60+y//6,200-y//4)
d=ImageDraw.Draw(im); d.ellipse((120,90,360,330),fill=(250,190,60)); d.rectangle((0,380,480,480),fill=(20,20,60))
im.save('$p/entry/src/main/resources/base/media/cover.png')
from PIL import ImageFilter
im=im.resize((64,64))
for _ in range(3): im=im.filter(ImageFilter.BoxBlur(4))
im.save('$p/entry/src/main/resources/base/media/backdrop.png')"
