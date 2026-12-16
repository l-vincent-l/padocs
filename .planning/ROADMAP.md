# Roadmap

Prioritized **shortest-job-first**: fastest, lowest-effort wins come first,
progressing toward larger multi-day features and externally blocked items.
Prerequisites are noted inline where order matters.

When starting a task or group of tasks, create a numbered directory under
[phases/](phases/README.md) (`01-<slug>/PLAN.md`) and update
[STATE.md](STATE.md).

---

## Milestone 1 — Quick wins (XS, < 1 h each)

Small, isolated fixes and UX tweaks with immediate impact.

- [ ] **Document actions button blank when open** — [backlog/interface/README.md](backlog/interface/README.md#document-actions-button-turns-blank-when-open)
- [ ] **Share modal public link layout & `"(you)"` spacing** — [backlog/interface/README.md](backlog/interface/README.md#share-modal-public-link-and-you-label)
- [ ] **Remember the sidebar's selected list** — [backlog/interface/README.md](backlog/interface/README.md#remember-the-sidebars-list)
- [ ] **Focus on the title of a new document** — [backlog/interface/README.md](backlog/interface/README.md#focus-on-the-title-of-a-new-document)
- [ ] **Open imported document automatically** — [backlog/import/README.md](backlog/import/README.md#open-what-is-imported)
- [ ] **Dark theme in BlockNote** — [backlog/interface/README.md](backlog/interface/README.md#dark-theme-in-blocknote)
- [ ] **Auto-dismiss info flashes** — [backlog/interface/README.md](backlog/interface/README.md#auto-dismiss-info-flashes)
- [ ] **SQLite pool `queue_target: 500` tuning** — [backlog/performance/README.md](backlog/performance/README.md#the-pool-drops-requests-under-load)
- [ ] **Tags under the title on mobile (`+N`)** — [backlog/interface/README.md](backlog/interface/README.md#tags-under-the-title-on-mobile)
- [ ] **Mobile metadata row & small-text contrast review** — [backlog/interface/README.md](backlog/interface/README.md#metadata-row-on-mobile) · [typography](backlog/interface/README.md#typography-contrast-and-weight)
- [ ] **Empty document deletion notice** — [backlog/interface/README.md](backlog/interface/README.md#empty-document-deletion-notice)

---

## Milestone 2 — Short tasks (S, 1–3 h each)

Focused, self-contained improvements across UI, maintenance, exports, and ops verification.

- [ ] **Multi-line auto-growing document title** — [backlog/interface/README.md](backlog/interface/README.md#multi-line-document-title)
- [ ] **Local dates and times in browser timezone** — [backlog/interface/README.md](backlog/interface/README.md#local-dates-and-times)
- [ ] **Filter in the move modal** — [backlog/interface/README.md](backlog/interface/README.md#filter-in-the-move-modal)
- [ ] **Sign-in page simplification & header spacing** — [backlog/interface/README.md](backlog/interface/README.md#sign-in-page-simplification-and-header-spacing)
- [ ] **Collaborator identity (stable colors across avatars & cursors)** — [backlog/interface/README.md](backlog/interface/README.md#collaborator-identity)
- [ ] **Menu keyboard navigation (`↑`/`↓`) & `aria-expanded`** — [backlog/interface/confirmation-modals-and-a11y.md](backlog/interface/confirmation-modals-and-a11y.md#menu-keyboard-navigation-and-aria-expanded)
- [ ] **Purge expired `users_tokens` periodically** — [backlog/security-and-maintenance/README.md](backlog/security-and-maintenance/README.md#purge-expired-users_tokens)
- [ ] **Automatic trash emptying (e.g. 30 days)** — [backlog/trash/README.md](backlog/trash/README.md#no-automatic-emptying)
- [ ] **Production email adapter in `config/runtime.exs`** — [backlog/security-and-maintenance/README.md](backlog/security-and-maintenance/README.md#production-email-adapter)
- [ ] **Auth HTTP test coverage (`OAuthController`, `UserAuth`)** — [backlog/security-and-maintenance/README.md](backlog/security-and-maintenance/README.md#auth-http-test-coverage)
- [ ] **Up-to-date server exports (flush / read live `DocServer`)** — [backlog/export/README.md](backlog/export/README.md#up-to-date-server-exports)
- [ ] **Hierarchy (parent titles) in flat lists & search results** — [backlog/sub-documents/README.md](backlog/sub-documents/README.md#hierarchy-in-the-lists)
- [ ] **Progress counter & cancel for archive/folder import** — [backlog/import/README.md](backlog/import/README.md#progress-of-an-archive-or-folder-import)
- [ ] **Multi-node `:syn` conflict handler** — [backlog/security-and-maintenance/README.md](backlog/security-and-maintenance/README.md#multi-node-syn-conflict-handler)
- [ ] **Verify real services (Tigris S3, Bunny Storage, Bunny Database FTS5 & join latency)** — [backlog/files/README.md](backlog/files/README.md#against-real-services) · [backlog/performance/README.md](backlog/performance/README.md#search-on-bunny-database)

---

## Milestone 3 — Medium features (M, 0.5–2 days each)

Self-contained product, security, and performance features spanning multiple modules.

- [ ] **Replace native `data-confirm` dialogs & Undo trash flash** — [backlog/interface/confirmation-modals-and-a11y.md](backlog/interface/confirmation-modals-and-a11y.md#replace-native-data-confirm-dialogs)
- [ ] **CSP header & authentication rate limiting** — [backlog/security-and-maintenance/csp-and-rate-limiting.md](backlog/security-and-maintenance/csp-and-rate-limiting.md)
- [ ] **Sub-documents tree directly in the sidebar** — [backlog/interface/sidebar-tree.md](backlog/interface/sidebar-tree.md)
- [ ] **Table of contents of a document** — [backlog/interface/table-of-contents.md](backlog/interface/table-of-contents.md)
- [ ] **DOCX embedded fonts & PDF embedded images** — [backlog/export/README.md](backlog/export/README.md#images-in-the-pdf) · [DOCX fonts](backlog/export/README.md#fonts-in-the-word-file)
- [ ] **External images copied beyond imports (URL paste / inline)** — [backlog/files/README.md](backlog/files/README.md#external-images-beyond-imports)
- [ ] **Live sidebar updates for other users** — [backlog/sub-documents/live-sidebar.md](backlog/sub-documents/live-sidebar.md)
- [ ] **Sub-documents access query benchmark on large trees** — [backlog/sub-documents/README.md](backlog/sub-documents/README.md#performance)
- [ ] **Batched edit broadcasts & crowded document joins** — [backlog/performance/batched-edit-broadcast.md](backlog/performance/batched-edit-broadcast.md) · [crowded joins](backlog/performance/crowded-document-joins.md)
- [ ] **Load tests against real hosts (Fly & Bunny)** — [backlog/performance/README.md](backlog/performance/README.md#load-tests-on-the-real-hosts)
- [ ] **Search spellfix (trigram suggestions)** — [backlog/performance/README.md](backlog/performance/README.md#search-misspelled-words)
- [ ] **An administrator role (`ADMIN_EMAILS`)** *(prerequisite for registrations/invitations)* — [backlog/administration/admin-role.md](backlog/administration/admin-role.md)
- [ ] **A link received among "Shared with me"** — [backlog/sharing/received-links.md](backlog/sharing/received-links.md)
- [ ] **Archive a document** *(resolve open decisions first)* — [backlog/archive/README.md](backlog/archive/README.md)
- [ ] **Named versions in history** — [backlog/history/README.md](backlog/history/README.md#named-versions)
- [ ] **Bunny Storage pull zone with token auth** — [backlog/files/README.md](backlog/files/README.md#bunny-storage-pull-zone)
- [ ] **Compact v2 Yjs update storage** — [backlog/history/compact-v2-storage.md](backlog/history/compact-v2-storage.md)

---

## Milestone 4 — Larger features (L, multi-day)

Cross-cutting systems and multi-step epics.

- [ ] **A link to write** *(resolve guest vs account & sub-doc scope first)* — [backlog/sharing/write-link.md](backlog/sharing/write-link.md)
- [ ] **Registrations, invitations, approvals & allowed domains** *(depends on Administrator role)* — [backlog/administration/registrations-and-invitations.md](backlog/administration/registrations-and-invitations.md)
- [ ] **Export all user documents + Import Padocs archive** — [backlog/export/user-archive.md](backlog/export/user-archive.md) · [import](backlog/import/README.md#import-a-padocs-archive)
- [ ] **Visual diff between history versions** — [backlog/history/visual-diff.md](backlog/history/visual-diff.md)
- [ ] **Tags in the content** *(prerequisite for tag pages)* — [backlog/tags-and-blocks/tags-in-content.md](backlog/tags-and-blocks/tags-in-content.md)
- [ ] **Mentions (`@` person), mentions page & notifications** *(reuses inline node pattern from Tags in content)* — [backlog/mentions/README.md](backlog/mentions/README.md) · [mentions page](backlog/tags-and-blocks/README.md#a-page-of-the-mentions-of-a-person)
- [ ] **A page per tag (listing, then tag document)** *(depends on Tags in content)* — [backlog/tags-and-blocks/tag-pages.md](backlog/tags-and-blocks/tag-pages.md)
- [ ] **Hosts to try & document + non-container releases & YunoHost** — [backlog/hosts/README.md](backlog/hosts/README.md) · [bare machine](backlog/hosts/bare-machine-without-containers.md)
- [ ] **Several nodes sharing a database** — [backlog/hosting-multi-node/shared-database.md](backlog/hosting-multi-node/shared-database.md) · [cross-node updates](backlog/hosting-multi-node/README.md#updates-of-the-other-node)

---

## Milestone 5 — Big bets, optional, or blocked upstream (XL / Deferred)

Heavy R&D, conditional items, or features waiting on upstream libraries.

- [ ] **Deep links to blocks (S/M) & single-block pages (XL)** — [backlog/tags-and-blocks/deep-links-and-block-pages.md](backlog/tags-and-blocks/deep-links-and-block-pages.md)
- [ ] **Block embeds `((block))` & page backlinks `[[page]]`** *(depends on block pages)* — [backlog/tags-and-blocks/README.md](backlog/tags-and-blocks/README.md#references)
- [ ] **Suggestions (document branches & merge)** — [backlog/history/README.md](backlog/history/README.md#suggestions)
- [ ] **Object store for Yjs log** — [backlog/hosting-multi-node/object-store-log.md](backlog/hosting-multi-node/object-store-log.md)
- [ ] **Server-side import** *(only if needed for very large archives)* — [backlog/import/README.md](backlog/import/README.md#import-on-the-server)
- [ ] **Export a whole instance** *(hesitating)* — [backlog/export/instance-export.md](backlog/export/instance-export.md)
- [ ] **Restoring a sub-document under a purged parent** *(only if standalone restore is added)* — [backlog/trash/README.md](backlog/trash/README.md#restoring-under-a-parent-since-deleted-for-good)
- [ ] **Accessible PDF (PDF/UA-1)** *(blocked upstream on `:typst` package)* — [backlog/export/README.md](backlog/export/README.md#accessible-pdf)
- [ ] **Who wrote what (attributions & per-user undo)** *(blocked upstream on Yjs 14 in `yrs` & BlockNote)* — [backlog/history/README.md](backlog/history/README.md#who-wrote-what)
