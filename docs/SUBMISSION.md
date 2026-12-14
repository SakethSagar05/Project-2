# FocusNFlow — Final Submission

**Course:** CSC 4360 Mobile App Development — Flutter & Firebase Final Group Project (GSU)
**Track:** Undergraduate · **Team:** Saketh & Sai
**Members:** Saketh Sagar Kokkireni · Sai Athota

## Links

| Deliverable | Link |
| --- | --- |
| Demo video (presentation + live demo) | https://youtu.be/sm1YhDkeWcc |
| GitHub repository | https://github.com/SakethSagar05/Project-2 |
| Tested APK (release `v1.0-final`) | https://github.com/SakethSagar05/Project-2/releases/tag/v1.0-final |
| APK direct download | https://github.com/SakethSagar05/Project-2/releases/download/v1.0-final/app-release.apk |
| Presentation deck (18 slides, speaker notes) | https://github.com/SakethSagar05/Project-2/blob/main/docs/FocusNFlow_SakethSai_Deck.pptx |
| Speaker script | https://github.com/SakethSagar05/Project-2/blob/main/docs/presentation-script.md |
| AI usage log | https://github.com/SakethSagar05/Project-2/blob/main/docs/AI_Usage_Log.md |
| Design log | https://github.com/SakethSagar05/Project-2/blob/main/docs/design-log.md |
| Planner evaluation results | https://github.com/SakethSagar05/Project-2/blob/main/docs/planner_results.md |
| Proposal | https://github.com/SakethSagar05/Project-2/blob/main/docs/FocusNFlow_Proposal.pdf |

## What's in the app
- Study room discovery with live check-in occupancy and stale detection (Remote Config `stale_minutes`)
- Course study groups with owner controls and offline-friendly group chat
- Session scheduling with conflict detection and a server-synced shared focus timer
- Featured AI logic: on-device study-sequence planner compared against a deadline-first baseline
- Email/password and Google sign-in, Firestore offline persistence, Analytics, Crashlytics

## Verification
- `flutter analyze`: no issues
- `flutter test`: 29 passing
- Firestore security rules: 32 emulator tests passing (`rules-test/`)
- Release APK installed and tested on an Android emulator against live Firebase (project `project-2-ea251`)

## Running it
See the README: https://github.com/SakethSagar05/Project-2#readme
