import { APP_ABILITY, CARD_METHOD, CardData } from './CardModel';

/**
 * Pieces shared by the card pages. With a cover, all colors come from it
 * (white text on a dark background, whatever the system's mode); without one
 * the card follows light and dark mode.
 */

const WHITE = '#FFFFFF';

export function titleColor(data: CardData): ResourceColor {
  return data.base === '' ? $r('app.color.card_title') : WHITE;
}

export function subtitleColor(data: CardData): ResourceColor {
  return data.base === '' ? $r('app.color.card_subtitle') : '#C4FFFFFF';
}

/** Runs in the app, which the system starts in the background if needed. */
function callApp(component: Object, command: string, index: number, id: string): void {
  postCardAction(component, {
    action: 'call',
    abilityName: APP_ABILITY,
    params: { method: CARD_METHOD, command: command, index: index, id: id },
  });
}

export function press(component: Object, command: string): void {
  callApp(component, command, 0, '');
}

export function playQueueItem(component: Object, index: number, id: string): void {
  callApp(component, 'playQueueItem', index, id);
}

export function openApp(component: Object): void {
  postCardAction(component, { action: 'router', abilityName: APP_ABILITY, params: {} });
}

/** Background: the cover, blurred, under its own dark color. */
@Component
export struct CardBackdrop {
  @Prop data: CardData;

  build() {
    Stack() {
      if (this.data.cover !== '') {
        Image('memory://' + this.data.cover)
          .objectFit(ImageFit.Cover)
          .width('100%')
          .height('100%')
          .blur(40)
          .scale({ x: 1.3, y: 1.3 })
          .opacity(0.4)
          .draggable(false)
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: [['#00000000', 0], ['#59000000', 1]],
          })
      }
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .backgroundColor(this.data.base === '' ? $r('app.color.card_background') : this.data.base)
    .accessibilityLevel('no')
  }
}

/** Music note in place of a cover. */
@Component
export struct CoverPlaceholder {
  @Prop data: CardData;
  @Prop iconSize: number;

  build() {
    Stack() {
      Image($r('app.media.card_music'))
        .width(this.iconSize)
        .height(this.iconSize)
        .fillColor(this.data.base === '' ? $r('app.color.card_subtitle') : WHITE)
        .draggable(false)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.data.control === '' ? $r('app.color.card_control') : this.data.control)
  }
}

/** Small cover; opens the app. */
@Component
export struct CoverThumb {
  @Prop data: CardData;
  @Prop side: number;
  @Prop corner: number;

  build() {
    Stack() {
      if (this.data.cover !== '') {
        Image('memory://' + this.data.cover)
          .objectFit(ImageFit.Cover)
          .width('100%')
          .height('100%')
          .draggable(false)
      } else {
        CoverPlaceholder({ data: this.data, iconSize: this.side * 0.42 })
      }
    }
    .width(this.side)
    .height(this.side)
    .flexShrink(0)
    .borderRadius(this.corner)
    .clip(true)
    .accessibilityGroup(true)
    .accessibilityText(this.data.labels.openApp)
    .onClick(() => openApp(this))
  }
}

/** Title and artist, with "From xx" above if wanted; opens the app. */
@Component
export struct TrackText {
  @Prop data: CardData;
  @Prop titleSize: number;
  @Prop subtitleSize: number;
  @Prop titleLines: number = 1;
  @Prop showFrom: boolean = false;

  build() {
    Column({ space: 2 }) {
      if (this.showFrom && this.data.from !== '') {
        Text(this.data.from)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(subtitleColor(this.data))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      Text(this.data.title)
        .fontSize(this.titleSize)
        .fontWeight(FontWeight.Bold)
        .fontColor(titleColor(this.data))
        .maxLines(this.titleLines)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.data.artist !== '') {
        Text(this.data.artist)
          .fontSize(this.subtitleSize)
          .fontColor(subtitleColor(this.data))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .onClick(() => openApp(this))
  }
}

/** The one highlighted button. */
@Component
export struct PlayButton {
  @Prop data: CardData;
  @Prop side: number;

  build() {
    Stack() {
      Image(this.data.showsPause ? $r('app.media.card_pause') : $r('app.media.card_play'))
        .width(this.side * 0.52)
        .height(this.side * 0.52)
        .fillColor(this.data.base === '' ? $r('app.color.card_on_accent') : this.data.base)
        .draggable(false)
    }
    .width(this.side)
    .height(this.side)
    .flexShrink(0)
    .borderRadius(this.side / 2)
    .backgroundColor(this.data.base === '' ? $r('app.color.card_accent') : WHITE)
    .accessibilityGroup(true)
    .accessibilityText(this.data.labels.playPause)
    .onClick(() => press(this, 'toggle'))
  }
}

/** Previous or next, with a round background where there is room for it. */
@Component
export struct SkipButton {
  @Prop data: CardData;
  @Prop side: number;
  @Prop forward: boolean;
  @Prop filled: boolean = false;

  private container(): ResourceColor {
    if (!this.filled) {
      return Color.Transparent;
    }
    return this.data.control === '' ? $r('app.color.card_control') : this.data.control;
  }

  build() {
    Stack() {
      Image(this.forward ? $r('app.media.card_next') : $r('app.media.card_previous'))
        .width(this.side * (this.filled ? 0.5 : 0.62))
        .height(this.side * (this.filled ? 0.5 : 0.62))
        .fillColor(titleColor(this.data))
        .draggable(false)
    }
    .width(this.side)
    .height(this.side)
    .flexShrink(0)
    .borderRadius(this.side / 2)
    .backgroundColor(this.container())
    .accessibilityGroup(true)
    .accessibilityText(this.forward ? this.data.labels.next : this.data.labels.previous)
    .onClick(() => press(this, this.forward ? 'next' : 'previous'))
  }
}

/** Previous, play and next side by side. */
@Component
export struct TransportRow {
  @Prop data: CardData;
  @Prop skipSide: number;
  @Prop playSide: number;
  @Prop gap: number;

  build() {
    Row({ space: this.gap }) {
      SkipButton({ data: this.data, side: this.skipSide, forward: false })
      PlayButton({ data: this.data, side: this.playSide })
      SkipButton({ data: this.data, side: this.skipSide, forward: true })
    }
  }
}

/** Nothing to show: the app's name and a hint; opens the app. */
@Component
export struct EmptyCard {
  @Prop data: CardData;
  @Prop showHint: boolean;

  build() {
    Row({ space: 10 }) {
      Stack() {
        CoverPlaceholder({ data: this.data, iconSize: 18 })
      }
      .width(36)
      .height(36)
      .flexShrink(0)
      .borderRadius(10)
      .clip(true)

      Column() {
        Text($r('app.string.EntryAbility_label'))
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(titleColor(this.data))
          .maxLines(1)
        if (this.showHint && this.data.labels.empty !== '') {
          Text(this.data.labels.empty)
            .fontSize(12)
            .fontColor(subtitleColor(this.data))
            .maxLines(1)
        }
      }
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .onClick(() => openApp(this))
  }
}
