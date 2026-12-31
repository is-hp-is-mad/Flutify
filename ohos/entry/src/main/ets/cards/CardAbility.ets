import { Want } from '@kit.AbilityKit';
import { formBindingData, FormExtensionAbility, formInfo } from '@kit.FormKit';
import { CardStore } from './CardStore';

/**
 * Fills the home screen cards when the app isn't there to do it: when one is
 * added, after a restart of the phone, and every half hour, which also turns
 * a "playing" that is no longer true into "paused". Everything else comes from
 * the app itself (`HomeCardsPlugin`).
 *
 * The system closes this process after 10 seconds without work.
 */
export default class CardAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const store = new CardStore(this.context);
    const formId = want.parameters?.[formInfo.FormParam.IDENTITY_KEY];
    if (formId !== undefined) {
      store.add(formId.toString());
    }
    // The system reads the cover after this returns; the file is closed with
    // the process.
    return store.binding(store.load(), true, []);
  }

  onUpdateForm(formId: string): void {
    const store = new CardStore(this.context);
    // Also brings back a card that was added before the files were there.
    store.add(formId);
    store.showOn(formId, store.load(), true);
  }

  onRemoveForm(formId: string): void {
    new CardStore(this.context).remove(formId);
  }
}
