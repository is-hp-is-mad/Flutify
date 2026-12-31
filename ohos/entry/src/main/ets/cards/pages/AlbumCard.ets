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
 * Album card:
 * - 2x2: cover and play button on top, title below;
 * - 2x4: cover as high as the card, title and buttons beside it;
 * - 4x4: cover and title on top, large buttons below.
 */
@Entry(storage)
@Component
struct AlbumCard {
  @LocalStorageProp('card') card: CardData = emptyCard();
  @State cardWidth: number = 320;
  @State cardHeight: number = 150;

  build() {
    Stack() {
      CardBackdrop({ data: this.card })
      if (!this.card.hasTrack) {
        EmptyCard({ data: this.card, showHint: true })
      } else if (this.cardWidth < 250) {
        Column() {
          Row() {
            CoverThumb({ data: this.card, side: 52, corner: 10 })
            Blank()
            PlayButton({ data: this.card, side: 40 })
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)

          Blank()
          TrackText({ data: this.card, titleSize: 14, subtitleSize: 12 })
        }
        .width('100%')
        .height('100%')
        .padding(14)
      } else if (this.cardHeight < 200) {
        Row({ space: 14 }) {
          CoverThumb({
            data: this.card,
            side: Math.min(Math.max(this.cardHeight - 28, 64), this.cardWidth * 0.42),
            corner: 12,
          })
          Column() {
            TrackText({ data: this.card, titleSize: 16, subtitleSize: 13, titleLines: 2, showFrom: true })
            Blank()
            TransportRow({ data: this.card, skipSide: 36, playSide: 42, gap: 8 })
          }
          .layoutWeight(1)
          .height('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .height('100%')
        .padding(14)
      } else {
        Column() {
          Row({ space: 16 }) {
            CoverThumb({ data: this.card, side: Math.min(140, Math.max(88, this.cardHeight * 0.5)), corner: 14 })
            Column() {
              TrackText({ data: this.card, titleSize: 18, subtitleSize: 14, titleLines: 2, showFrom: true })
            }
            .layoutWeight(1)
          }
          .width('100%')

          Blank()
          Row() {
            SkipButton({ data: this.card, side: 44, forward: false, filled: true })
            PlayButton({ data: this.card, side: 56 })
            SkipButton({ data: this.card, side: 44, forward: true, filled: true })
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceEvenly)
        }
        .width('100%')
        .height('100%')
        .padding(16)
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
