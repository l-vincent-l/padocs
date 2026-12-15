# Confirmation modals, focus traps, and keyboard navigation

## Replace native `data-confirm` dialogs

Destructive actions (trash, purge, empty trash, remove member,
regenerate/disable public link, restore version) currently use
`window.confirm()`, breaking the visual style.

- Use a styled confirmation modal for irreversible actions.
- Make "Put in the trash" an immediate action with an "Undo" button in the
  flash instead of prompting beforehand.

## Modal focus trap and menu keyboard navigation

- Dialogs (`SearchModal`, `#move-modal`, `#share-modal`, `#history-panel`)
  lack a `Tab` focus trap and do not restore focus to their trigger on close.
- `#document-actions-menu` declares `role="menu"` without `↑`/`↓` arrow
  navigation.
- `#new-document-more` and `#sidebar-scope-button` do not toggle
  `aria-expanded`.
