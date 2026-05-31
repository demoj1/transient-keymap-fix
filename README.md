# transient-keymap-fix

Non-Latin keyboard layout support for Emacs [transient](https://github.com/magit/transient) menus (Magit, Forge, and others).

## The Problem

When a transient menu is open (e.g. Magit's main dispatch `C-c g`), it captures all keystrokes via `overriding-terminal-local-map`. The popular [`reverse-im`](https://github.com/a13/reverse-im) package translates Cyrillic (or other non-Latin) characters to their Latin equivalents via `function-key-map` — but that translation is **silently skipped** for keys that would otherwise resolve through `overriding-terminal-local-map`.

Result: pressing the physical `l` key while in a Russian OS layout sends `л` (U+043B) to the transient, which has no binding for it, so the transient closes and the character is inserted into the buffer.

This is a known limitation documented in `reverse-im`'s own README ("Incompatibility with single key shortcuts in Hydra") — transient uses the same mechanism.

## Why the Obvious Fix Doesn't Work

The standard approach — advising `transient--make-transient-map` or `transient--init-keymaps` — **stopped working** once transient gained a natively-compiled (`.eln`) build.

Natively-compiled Elisp functions that live in the same compilation unit call each other via **direct C-level references**, completely bypassing symbol lookup. Since `advice-add` works by wrapping the symbol, advice on those internal functions is never invoked from the native code path:

```
transient--init-transient  ──(direct call)──▶  transient--init-keymaps
                                                      │
                                               (direct call)
                                                      ▼
                                          transient--make-transient-map
```

All three functions live in the same `.eln` file. Any advice placed on the inner two is silently ignored.

## What This Package Does

It hooks into **`transient-setup`**, which is always called from user-defined prefix commands through normal symbol lookup — so `:after` advice fires reliably even on natively-compiled Emacs.

A lightweight `post-command-hook` handles the case where a `:transient t` suffix triggers an internal keymap rebuild (also via direct native calls that bypass advice).

```
user command ──(symbol lookup)──▶ transient-setup ──▶ [advice fires] ──▶ patch map
post-command-hook                                      ──▶ re-patch map (for refreshes)
```

## Installation

### Manual

```elisp
(add-to-list 'load-path "/path/to/transient-keymap-fix")
(require 'transient-keymap-fix)
(transient-keymap-fix-mode 1)
```

### use-package

```elisp
(use-package transient-keymap-fix
  :after (transient reverse-im)
  :config (transient-keymap-fix-mode 1))
```

### straight.el

```elisp
(use-package transient-keymap-fix
  :straight (:host github :repo "demoj1/transient-keymap-fix")
  :after (transient reverse-im)
  :config (transient-keymap-fix-mode 1))
```

### Elpaca

```elisp
(use-package transient-keymap-fix
  :elpaca (:host github :repo "demoj1/transient-keymap-fix")
  :after (transient reverse-im)
  :config (transient-keymap-fix-mode 1))
```

## Usage

Enable the global minor mode once, after both `transient` and `reverse-im` are loaded:

```elisp
(transient-keymap-fix-mode 1)
```

To disable:

```elisp
(transient-keymap-fix-mode -1)
```

Once enabled, every transient menu will accept key presses from the active non-Latin OS keyboard layout in addition to the standard Latin bindings.

## Configuration

### `transient-keymap-fix-translate-function`

The function used to translate a Latin character to its non-Latin equivalent.

**Type:** `function`  
**Default:** `transient-keymap-fix--auto-translate` (uses `reverse-im` when loaded)

The function receives one argument — a character code (integer) in the Latin a–z / A–Z range — and should return either the corresponding non-Latin character code, or the original character if no translation exists.

#### Using `reverse-im` (default)

If `reverse-im` is loaded, the default auto-detect function uses it automatically. No extra configuration needed.

#### Hardcoded Russian ЙЦУКЕН table (no `reverse-im` dependency)

```elisp
(setq transient-keymap-fix-translate-function
      (let ((ru-table
             '((?q . ?й) (?w . ?ц) (?e . ?у) (?r . ?к) (?t . ?е)
               (?y . ?н) (?u . ?г) (?i . ?ш) (?o . ?щ) (?p . ?з)
               (?a . ?ф) (?s . ?ы) (?d . ?в) (?f . ?а) (?g . ?п)
               (?h . ?р) (?j . ?о) (?k . ?л) (?l . ?д) (?\; . ?ж)
               (?z . ?я) (?x . ?ч) (?c . ?с) (?v . ?м) (?b . ?и)
               (?n . ?т) (?m . ?ь)
               (?Q . ?Й) (?W . ?Ц) (?E . ?У) (?R . ?К) (?T . ?Е)
               (?Y . ?Н) (?U . ?Г) (?I . ?Ш) (?O . ?Щ) (?P . ?З)
               (?A . ?Ф) (?S . ?Ы) (?D . ?В) (?F . ?А) (?G . ?П)
               (?H . ?Р) (?J . ?О) (?K . ?Л) (?L . ?Д)
               (?Z . ?Я) (?X . ?Ч) (?C . ?С) (?V . ?М) (?B . ?И)
               (?N . ?Т) (?M . ?Ь))))
        (lambda (char)
          (or (cdr (assq char ru-table)) char))))
```

#### Ukrainian QWERTY table

```elisp
(setq transient-keymap-fix-translate-function
      (let ((ua-table
             '((?q . ?й) (?w . ?ц) (?e . ?у) (?r . ?к) (?t . ?е)
               (?y . ?н) (?u . ?г) (?i . ?ш) (?o . ?щ) (?p . ?з)
               (?a . ?ф) (?s . ?і) (?d . ?в) (?f . ?а) (?g . ?п)
               (?h . ?р) (?j . ?о) (?k . ?л) (?l . ?д) (?\; . ?ж)
               (?z . ?я) (?x . ?ч) (?c . ?с) (?v . ?м) (?b . ?и)
               (?n . ?т) (?m . ?ь))))
        (lambda (char)
          (or (cdr (assq char ua-table)) char))))
```

#### Custom function example

```elisp
(setq transient-keymap-fix-translate-function
      (lambda (char)
        ;; your custom mapping logic here
        char))
```

---

### `transient-keymap-fix-latin-ranges`

The character code ranges considered "Latin keys" for translation purposes.

**Type:** `(repeat (cons integer integer))`  
**Default:** `((65 . 90) (97 . 122))` — ASCII A–Z and a–z

Only characters within these ranges that appear as direct bindings in the transient keymap will have non-Latin equivalents added. Bindings outside this range (digits, punctuation, etc.) are left untouched.

If your transient uses bindings outside the default range that you also want translated, add the appropriate range:

```elisp
;; Also translate digit keys 0–9
(add-to-list 'transient-keymap-fix-latin-ranges '(48 . 57))
```

## How It Works (Technical)

1. **`advice-add 'transient-setup :after`** — fires after every transient is initialized. `transient-setup` is always called from user-defined prefix commands via symbol lookup, so advice works even when transient itself is natively compiled.

2. **`post-command-hook`** — re-patches the keymap on every command while a transient is active. This handles `transient--refresh-transient`, which rebuilds the keymap internally via direct native-to-native calls that bypass all advice.

3. **`map-keymap-internal`** — iterates only direct (non-inherited) bindings in the transient keymap. For each Latin character key found, the translated non-Latin key is added — but only if the non-Latin binding doesn't already exist (explicit bindings are never clobbered).

4. **Character cache** — `transient-keymap-fix--char-cache` memoizes translation results so `transient-keymap-fix-translate-function` is called at most once per distinct character per session.

## Compatibility

| Emacs | transient | Works |
|-------|-----------|-------|
| 28.x  | any       | ✓     |
| 29.x  | any       | ✓     |
| 30.x  | any       | ✓     |
| 31.x  | natively compiled | ✓ |

The package was specifically developed and tested against **GNU Emacs 31.0.60** with **transient 20260518** (natively compiled `.eln`), which is the environment where all previous approaches break.

## Requirements

- Emacs 28.1 or later
- [transient](https://github.com/magit/transient) 0.4.0 or later

`reverse-im` is **optional** — the package detects it automatically. Without it, you need to set `transient-keymap-fix-translate-function` to a custom function.

## License

GPL-3.0-or-later. See [COPYING](COPYING) or the file header.
