// Port of board/ui/mode.js: data-theme on the root is "light" or "dark", or
// absent for the system's mode. The mode is kept in localStorage under
// "board-mode"; "system" keeps nothing. An inline script in index.html applies
// the saved mode before the body is drawn; this module is the same behaviour
// for code running after load.

export type ThemeMode = "light" | "dark" | "system";

export const THEME_KEY = "board-mode";

export function savedTheme(): ThemeMode {
  try {
    const mode = localStorage.getItem(THEME_KEY);
    return mode === "light" || mode === "dark" ? mode : "system";
  } catch {
    return "system";
  }
}

export function applyTheme(mode: ThemeMode): void {
  const root = document.documentElement;
  if (mode === "light" || mode === "dark") {
    root.dataset.theme = mode;
  } else {
    delete root.dataset.theme;
  }
}

export function chooseTheme(mode: ThemeMode): void {
  applyTheme(mode);
  try {
    if (mode === "light" || mode === "dark") {
      localStorage.setItem(THEME_KEY, mode);
    } else {
      localStorage.removeItem(THEME_KEY);
    }
  } catch {
    /* Storage unavailable: the mode holds for this visit only. */
  }
}

export function applySavedTheme(): void {
  applyTheme(savedTheme());
}
