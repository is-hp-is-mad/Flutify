import { CardData, emptyCard } from '../CardModel';
import {
  CardBackdrop,
  CoverThumb,
  EmptyCard,
  PlayButton,
  SkipButton,
  TrackText,
  TransportRow,
} from '../CardParts';

const storage = new LocalStorage();

/**
 * Playback bar. The system has no 1x4 card, so the slim form is two cells
 * wide and leaves out the title:
 * - 1x2: cover, play and next;
 * - 2x2: cover and play button on top, title below;
 * - 2x4: large cover, title and all three buttons.
 */
@Entry(storage)
@Component
struct NowPlayingCard {
  @LocalStorageProp('card') card: CardData = emptyCard();
  @State cardWidth: number = 150;
  @State cardHeight: number = 60;

  build() {
    Stack() {
      CardBackdrop({ data: this.card })
      if (!this.card.hasTrack) {
        EmptyCard({ data: this.card, showHint: true })
      } else if (this.cardHeight < 100) {
        Row() {
          CoverThumb({ data: this.card, side: Math.min(40, this.cardHeight - 16), corner: 9 })
          Blank()
          PlayButton({ data: this.card, side: 36 })
          SkipButton({ data: this.card, side: 34, forward: true })
        }
        .width('100%')
        .height('100%')
        .padding({ left: 12, right: 8 })
      } else if (this.cardWidth < 250) {
        Column() {
          Row() {
            CoverThumb({ data: this.card, side: 48, corner: 10 })
            Blank()
            PlayButton({ data: this.card, side: 40 })
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)

          Blank()
          TrackText({ data: this.card, titleSize: 13, subtitleSize: 11 })
        }
        .width('100%')
        .height('100%')
        .padding(12)
      } else {
        Row({ space: 14 }) {
          CoverThumb({ data: this.card, side: 76, corner: 12 })
          Column() {
            TrackText({ data: this.card, titleSize: 15, subtitleSize: 12, showFrom: true })
            Blank()
            TransportRow({ data: this.card, skipSide: 34, playSide: 38, gap: 6 })
          }
          .layoutWeight(1)
          .height('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .height('100%')
        .padding(14)
      }
    }
    .width('100%')
    .height('100%')
    .onSizeChange((_: SizeOptions, size: SizeOptions) => {
      this.cardWidth = Number(size.width);
      this.cardHeight = Number(size.height);
    })
  }
}
