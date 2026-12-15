# Phases

Execution directories for scheduled work from [ROADMAP.md](../ROADMAP.md).

## Convention

Create one numbered directory per phase:

```text
phases/
└── 01-short-slug/
    ├── PLAN.md          # Scope, files touched, step-by-step tasks, acceptance criteria
    ├── SUMMARY.md       # What was actually built and any deviations
    └── VERIFICATION.md  # Tests run, manual checks, performance/security notes
```

Keep [STATE.md](../STATE.md) updated as a phase moves from planned → in
progress → verified → done.
