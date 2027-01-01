/** Called with 'trust', 'connected' or 'sent' and, for 'sent', the share 0..1. */
export type InstallListener = (event: string, value: number) => void;

/** Checks signing files; answers JSON with code, alias, keyId, validUntil and more. */
export const inspect: (p12: string, cer: string, p7b: string, password: string, keyPassword: string,
  bundleName: string) => Promise<string>;

/** Signs input into output; answers ok or what went wrong. */
export const sign: (p12: string, cer: string, p7b: string, alias: string, password: string, keyPassword: string,
  input: string, output: string) => Promise<string>;

/** Connects to this device's debugging service and installs hap unless it is empty. */
export const connect: (keyPath: string, hap: string, port: number, listener: InstallListener) => Promise<string>;

export const cancel: () => void;
