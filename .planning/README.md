# Planning

Project planning, execution state, and detailed backlog for Padocs.

## Structure

```text
.planning/
├── PROJECT.md     # Vision, stack, architectural constraints
├── ROADMAP.md     # Ordered milestones and planned phases
├── STATE.md       # Current session state, active phase, next action
├── phases/        # Execution plans & summaries for active/completed phases
└── backlog/       # Detailed backlog organized by area (16 directories)
```

## Workflow

1. **Explore & detail** ideas inside [backlog/](backlog/README.md) (one folder
   per area; promote larger topics to their own `.md` file inside that folder).
2. **Schedule** work by adding a phase to [ROADMAP.md](ROADMAP.md).
3. **Execute** in [phases/](phases/README.md) (`NN-<slug>/PLAN.md`,
   `SUMMARY.md`, `VERIFICATION.md`) while keeping [STATE.md](STATE.md) up to
   date.
4. **Graduate** finished work: remove completed items from `backlog/`, record
   lasting architectural choices in [docs/adr/](../docs/adr/README.md), and
   update user/operator docs in [docs/](../docs/).
