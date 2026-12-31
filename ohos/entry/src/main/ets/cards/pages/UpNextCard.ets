import { CardData, CardTrack, emptyCard, QUEUE_ROW_HEIGHT, queueRows } from '../CardModel';
import {
  CardBackdrop,
  CoverThumb,
  EmptyCard,
  playQueueItem,
  PlayButton,
  SkipButton,
  subtitleColor,
  titleColor,
  TrackText,
} from '../CardParts';

const storage = new LocalStorage();

/**
 * Up next: the current track with its buttons, and as many of the following
 * tracks as fit. Pressing one plays it.
 */
@Entry(storage)
@Component
struct UpNextCard {
  @LocalStorageProp('card') card: CardData = emptyCard();
  @State cardHeight: number = 320;

  build() {
    Stack() {
      CardBackdrop({ data: this.card })
      if (!this.card.hasTrack) {
        EmptyCard({ data: this.card, showHint: true })
      } else {
        Column() {
          Row() {
            CoverThumb({ data: this.card, side: 48, corner: 10 })
            Column() {
              TrackText({ data: this.card, titleSize: 14, subtitleSize: 12 })
            }
            .layoutWeight(1)
            .margin({ left: 12, right: 6 })

            PlayButton({ data: this.card, side: 38 })
            SkipButton({ data: this.card, side: 34, forward: true })
              .margin({ left: 2 })
          }
          .width('100%')

          if (queueRows(this.cardHeight) > 0) {
            Text(this.card.labels.upNext)
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(subtitleColor(this.card))
              .maxLines(1)
              .margin({ top: 10, left: 4, bottom: 4 })
            if (this.card.queue.length === 0) {
              Text(this.card.labels.queueEmpty)
                .fontSize(13)
                .fontColor(subtitleColor(this.card))
                .maxLines(1)
                .margin({ top: 8, left: 4 })
            }
            ForEach(this.card.queue.slice(0, queueRows(this.cardHeight)), (item: CardTrack, index: number) => {
              Row() {
                Text((index + 1).toString())
                  .fontSize(12)
                  .fontColor(subtitleColor(this.card))
                  .textAlign(TextAlign.Center)
                  .width(24)
                  .margin({ right: 6 })
                Column() {
                  Text(item.title)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(titleColor(this.card))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (item.artist !== '') {
                    Text(item.artist)
                      .fontSize(11)
                      .fontColor(subtitleColor(this.card))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .height(QUEUE_ROW_HEIGHT)
              .onClick(() => playQueueItem(this, index, item.id))
            }, (item: CardTrack, index: number) => index.toString() + ':' + item.id + ':' + this.card.base)
          }
        }
        .width('100%')
        .height('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(12)
      }
    }
    .width('100%')
    .height('100%')
    .onSizeChange((_: SizeOptions, size: SizeOptions) => {
      this.cardHeight = Number(size.height);
    })
  }
}
