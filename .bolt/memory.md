# Project memory

## Product intent & audience

- Web application with reservation/booking and settings/configuration features.
- French-speaking user base; UI and support communication in French.
- End users may be non-technical (requires plain-language guidance for install/deployment).

## Brand personality & voice

- Helpful, step-by-step, non-jargon tone in user-facing instructions.
- French-language responses expected.

## Visual design & UX direction

- Vite + React frontend (inferred from framework tag).
- No specific visual design details inferred yet.

## Decisions, constraints & rationale

- Project data (reservations, settings) lives in an online database, not bundled in the exported ZIP.
- ZIP export is only available via Bolt desktop UI, not mobile.
- Running locally requires Node.js installation on the user's machine.

## Open questions & assumptions

- Assumption: the app includes a reservations/booking module and a settings module (inferred from assistant response).
- Assumption: there is a backend or hosted database service connected to the frontend.
- Unknown: specific UI framework, component library, styling approach, or design system.
- Unknown: deployment target and hosting provider.
- Unknown: authentication model.