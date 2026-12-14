# AI Usage Log — FocusNFlow (Saketh & Sai)

We used Claude Code (Anthropic) as a coding assistant. Every AI-produced change was read, run and tested by us before it was merged. The planner ("Featured AI Logic") is our own on-device algorithm; it does not call any AI service at runtime.

| Area | What we asked the AI for | What we kept / changed | How we verified |
|---|---|---|---|
| Project setup | Flutter + Firebase scaffolding, Riverpod providers, 4-tab navigation | Kept the structure; we chose the feature scope and screen flow | `flutter analyze` clean, app run on Android emulator |
| Firestore rules | Draft rules for rooms, groups, sessions, timer, chat (Spark plan, no Cloud Functions) | Tightened field checks ourselves (capacity, owner-only rename, member-only chat) | 32 emulator tests in `rules-test/` |
| Room status | Check-in / check-out logic and stale detection | Stale threshold moved to Remote Config (`stale_minutes`) | Live run-through; stale verified with `stale_minutes=1` |
| Study groups & chat | Group create/join/leave, offline-friendly chat | Sai's PR #1–#3: rename, error messages, owner label, confirm dialogs, check-in countdown | Widget/unit tests + manual offline → reconnect test |
| Sessions & timer | Conflict check, server-authoritative shared timer | We found and fixed a bug where the timer stream was recreated every build (stuck spinner) | Release APK tested on emulator |
| Planner (F7) | Help implementing a constraint scheduler and a deadline-first baseline for comparison | We designed the metrics (misses, uncovered hours, balance) and the failure case | Unit tests + `docs/planner_results.md` |
| Google sign-in | Provider sign-in and a fix for the spinner that never stopped | Added a resume-time fallback message | Manual sign-in test |
| Docs & deck | README, design log, slide deck, speaker script | We edited wording, checked every number against the app | Script claims checked against the live app |

## Limits we noticed
- The AI sometimes wrote claims that did not match the app (e.g. test counts, a conflict message). We checked each against real output and corrected them.
- AI code was never merged without passing `flutter analyze`, `flutter test` (29) and the rules tests (32).
- No API keys, `google-services.json` or `firebase_options.dart` were shared or committed.
