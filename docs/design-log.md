# FocusNFlow Design Log

Tracks changes between the proposal wireframes and the working app (evidence for UG-02).

| Date | Screen | Change | Reason / user feedback | Owner |
| --- | --- | --- | --- | --- |
| Nov 22, 2026 | All | Initial low-fidelity wireframes for 6 of 11 screens in the proposal | Baseline design | Saketh, Sai |

## Wireframe review plan

After Week 1, two classmates walk through five tasks:

1. Find a room with 4+ seats and a whiteboard, and check in.
2. Create a course group and join it from a second account.
3. Propose a session that conflicts, then revise it.
4. Start a shared focus timer, go offline, and reconnect.
5. Enter five tasks and generate a study plan.

Record what confused them and what changed here.

## Changes during the build (Dec 13, 2026)

| Date | Screen | Change | Reason | Owner |
| --- | --- | --- | --- | --- |
| Dec 13, 2026 | All | Cloud Functions replaced by Firestore security rules (capacity, membership, timer) | Project is on the Spark plan, which cannot deploy Functions | Saketh, Sai |
| Dec 13, 2026 | Sign in | Google sign-in removed; email/password + reset kept | Needs SHA-1 setup; time | Sai |
| Dec 13, 2026 | Rooms | Map view dropped, list only; "Available now" filter added | Maps API key + time; list answers "where can I sit" faster | Sai |
| Dec 13, 2026 | Profile | Availability as a 7 × 3 grid (morning / afternoon / evening) | Faster to fill than a free-form time picker | Sai |
| Dec 13, 2026 | Session scheduler | Conflict box names busy members but not the reason | Privacy: others see free/busy only | Saketh |
| Dec 13, 2026 | Focus timer | Added clock-offset display and "Reconnecting…" banner | Makes the server-authoritative sync visible in the demo | Saketh |
| Dec 13, 2026 | Planner | Daily-cap slider regenerates on release | Live input variation required for Featured AI Logic | Saketh |
| Dec 13, 2026 | Sign in | Google sign-in added back (Firebase Auth provider flow) | SHA-1 registered via CLI once the VPN issue was solved | Saketh |
| Dec 13, 2026 | Planner / Rooms | Remote Config: `planner_enabled` kill switch and `stale_minutes` threshold, updated live | Lets the demo show the fallback and the stale rule changing without a rebuild | Saketh |
| Dec 13, 2026 | Profile | Developer tools → Force test crash (Crashlytics) | Evidence for the Crashlytics service | Saketh |
