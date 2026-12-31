// Added to flutter_inappwebview_ohos by tool/ohos_prepare.cjs, which also
// routes the plugin's setCustomUserAgent calls through applyUserAgent.
//
// ArkWeb's setCustomUserAgent changes the User-Agent string only. The User-Agent
// Client Hints (navigator.userAgentData and the sec-ch-ua headers) stay empty,
// so a page that is told "Chrome on Android" sees a browser without the hints
// Chrome always has. Spotify's sign-in refuses to send its code to such a page.
import web_webview from '@ohos.web.webview';
import deviceInfo from '@ohos.deviceInfo';
import { Log } from '@ohos/flutter_ohos';

const TAG = 'UserAgentClientHints';

/** First system with the client hints API. */
const MIN_API = 24;

/** What a "Chrome on Android" user agent says about itself. */
export class AndroidChrome {
  /** As written in the user agent, like "144.0.0.0". */
  chromeVersion: string = '';
  chromeMajor: string = '';
  /** Always three parts, like "14.0.0". */
  androidVersion: string = '';
  mobile: boolean = false;
}

/**
 * Reads a "Chrome on Android" user agent. Null for every other one: ArkWeb's
 * own (it already has matching hints), desktop browsers, Android WebView and
 * browsers that name themselves next to Chrome.
 */
export function parseAndroidChrome(userAgent: string): AndroidChrome | null {
  const android = userAgent.match(/^Mozilla\/5\.0 \(Linux; Android (\d+(?:\.\d+){0,2})[;)]/);
  const chrome = userAgent.match(/ Chrome\/((\d+)(?:\.\d+){0,3})(?= |$)/);
  if (android == null || chrome == null) {
    return null;
  }
  if (/OpenHarmony|HarmonyOS|ArkWeb|; wv\)| (?:EdgA?|OPR|SamsungBrowser|Firefox|YaBrowser|HuaweiBrowser)\//.test(userAgent)) {
    return null;
  }
  const parts: string[] = android[1].split('.');
  while (parts.length < 3) {
    parts.push('0');
  }
  const result = new AndroidChrome();
  result.chromeVersion = chrome[1];
  result.chromeMajor = chrome[2];
  result.androidVersion = parts.join('.');
  result.mobile = /\bMobile\b/.test(userAgent);
  return result;
}

function brand(name: string, major: string, full: string): web_webview.UserAgentBrandVersion {
  const result = new web_webview.UserAgentBrandVersion();
  result.setBrand(name);
  result.setMajorVersion(major);
  result.setFullVersion(full);
  return result;
}

function createMetadata(browser: AndroidChrome): web_webview.UserAgentMetadata {
  const metadata = new web_webview.UserAgentMetadata();
  metadata.setBrandVersionList([
    brand('Not?A_Brand', '99', '99.0.0.0'),
    brand('Chromium', browser.chromeMajor, browser.chromeVersion),
    brand('Google Chrome', browser.chromeMajor, browser.chromeVersion),
  ]);
  metadata.setFullVersion(browser.chromeVersion);
  metadata.setPlatform('Android');
  metadata.setPlatformVersion(browser.androidVersion);
  metadata.setMobile(browser.mobile);
  // Left alone, a HarmonyOS PC would add "Desktop" to an Android phone's hints.
  metadata.setFormFactors([
    browser.mobile ? web_webview.UserAgentFormFactor.MOBILE : web_webview.UserAgentFormFactor.TABLET,
  ]);
  return metadata;
}

// Every WebView of the app uses the same user agent, so the last one is enough.
let cachedUserAgent: string = '';
let cachedMetadata: web_webview.UserAgentMetadata | null = null;

function metadataFor(userAgent: string): web_webview.UserAgentMetadata | null {
  if (userAgent !== cachedUserAgent) {
    const browser = parseAndroidChrome(userAgent);
    cachedMetadata = browser == null ? null : createMetadata(browser);
    cachedUserAgent = userAgent;
  }
  return cachedMetadata;
}

/**
 * Sets a custom user agent together with the client hints that belong to it.
 * The controller must be attached, as for setCustomUserAgent. Without the API,
 * or when it fails, only the user agent is set.
 */
export function applyUserAgent(controller: web_webview.WebviewController, userAgent: string): void {
  if (deviceInfo.sdkApiVersion >= MIN_API) {
    try {
      const metadata = metadataFor(userAgent);
      if (metadata != null) {
        web_webview.WebviewController.setUserAgentClientHintsEnabled(true);
        // ArkWeb looks the hints up by user agent, so they have to be there first.
        controller.setUserAgentMetadata(userAgent, metadata);
      }
    } catch (error) {
      Log.w(TAG, 'client hints not set: ' + (error as Error).message);
    }
  }
  controller.setCustomUserAgent(userAgent);
}
