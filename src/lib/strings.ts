/**
 * Every sentence a person reads in Lathe's screens, in one place. English only for now; a translation would replace this
 * object and nothing else. Screens import `S` and show `S.something`; a message with a changing part is a function.
 *
 * `strings.test.tsx` fails when a screen or component gains new hardcoded text, so new wording is added here.
 */
export const S = {
  common: {
    close: "Close",
    tryAgain: "Try again",
  },
} as const
