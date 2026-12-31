import { CardData, emptyCard } from '../CardModel';
import {
  CardBackdrop,
  CoverPlaceholder,
  EmptyCard,
  openApp,
  PlayButton,
  SkipButton,
  TrackText,
} from '../CardParts';

const storage = new LocalStorage();

/**
 * Square cover filling the card, its own color rising from the bottom behind
 * the text:
 * - 2x2: title and play button;
 * - 4x4: title and all three buttons.
 */
@Entry(storage)
@Component
struct CoverCard {
  @LocalStorageProp('card') card: CardData = emptyCard();
  @State cardWidth: number = 150;

  /** The cover's color, `alpha` as two hex digits. */
  private shade(alpha: string): string {
    return '#' + alpha + this.card.base.substring(1);
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      CardBackdrop({ data: this.card })
      if (!this.card.hasTrack) {
        EmptyCard({ data: this.card, showHint: this.cardWidth >= 180 })
      } else {
        Stack() {
          if (this.card.cover !== '') {
            Image('memory://' + this.card.cover)
              .objectFit(ImageFit.Cover)
              .width('100%')
              .height('100%')
              .draggable(false)
            Column()
              .width('100%')
              .height('100%')
              .linearGradient({
                direction: GradientDirection.Bottom,
                colors: [[this.shade('00'), 0.35], [this.shade('80'), 0.67], [this.shade('EB'), 1]],
              })
          } else {
            CoverPlaceholder({ data: this.card, iconSize: this.cardWidth * 0.32 })
          }
        }
        .width('100%')
        .height('100%')
        .accessibilityGroup(true)
        .accessibilityText(this.card.labels.openApp)
        .onClick(() => openApp(this))

        if (this.cardWidth < 250) {
          Row({ space: 8 }) {
            Column() {
              TrackText({ data: this.card, titleSize: 13, subtitleSize: 11 })
            }
            .layoutWeight(1)

            PlayButton({ data: this.card, side: 36 })
          }
          .width('100%')
          .alignItems(VerticalAlign.Bottom)
          .padding(12)
        } else {
          Column({ space: 10 }) {
            TrackText({ data: this.card, titleSize: 16, subtitleSize: 13 })
            Row() {
              SkipButton({ data: this.card, side: 40, forward: false })
              PlayButton({ data: this.card, side: 48 })
              SkipButton({ data: this.card, side: 40, forward: true })
            }
            .width('100%')
            .justifyContent(FlexAlign.SpaceBetween)
          }
          .width('100%')
          .padding(16)
        }
      }
    }
    .width('100%')
    .height('100%')
    .onSizeChange((_: SizeOptions, size: SizeOptions) => {
      this.cardWidth = Number(size.width);
    })
  }
}
