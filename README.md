# FocusNFlow — Campus Study Organizer

> Find an open study room, form a course study group, agree on a time, and run a shared focus timer — all in one Flutter + Firebase app.

**Course:** Mobile App Development — Flutter & Firebase Final Group Project (Georgia State University, Winter 2026)
**Track:** Undergraduate (required presentation questions **FOC-U1** and **FOC-U2**)
**Team:** Saketh & Sai

| Member | Role / ownership |
| --- | --- |
| Saketh Sagar Kokkireni | Session scheduling, shared focus timer, Featured AI study planner + evaluation, Analytics, Crashlytics, CI |
| Sai Athota | Authentication & profiles, room discovery & occupancy, course groups, group chat, Storage, FCM, Remote Config |

Security rules, emulator tests, this README and the APK release are shared work.

---

## Deliverables

| Item | Link / location | Status |
| --- | --- | --- |
| Proposal | `docs/FocusNFlow_Proposal.pdf` | Submitted Nov 22, 2026 |
| Signed team acknowledgment | `docs/FocusNFlow_Team_Acknowledgment.pdf` (replace with the signed scan) | Nov 22, 2026 |
| Presentation deck (PowerPoint) | `docs/FocusNFlow_SakethSai_Deck.pptx` (18 slides incl. 4 demo slides, word-for-word speaker notes; script also in `docs/presentation-script.md`) | Dec 13, 2026 |
| Tested APK | GitHub Release `v1.0-final` | Due Dec 13, 2026 |
| Demo video (20–25 min) | _Link added before submission_ | Due Dec 13, 2026 |
| AI usage log | `docs/AI_Usage_Log.md` | Dec 13, 2026 |

---

## The problem

Group study breaks down at three points:

1. Nobody knows which campus rooms are free right now.
2. Finding a time that works for every member takes dozens of messages.
3. Focus sessions drift when members start and pause at different times.

**Primary user:** an undergraduate taking 4–5 courses who studies with classmates.

**Success:** a student signs in, finds a room with live occupancy, joins a course group, accepts a session that doesn't clash with their schedule, and starts a timer that stays in sync for everyone — in under two minutes.

---

## Features

| ID | Feature | Owner | Week |
| --- | --- | --- | --- |
| F1 | Sign in (email/password + Google), password reset, profile with courses, weekly availability, contact preferences | Sai | 1 |
| F2 | Room discovery by capacity, amenities and live occupancy (Available / Full / Stale / Unknown) | Sai | 2 |
| F3 | Course groups: create/join, capacity enforced server-side, owner removal, member exit | Sai | 2 |
| F4 | Members-only group chat with ordered, offline-safe messages and deleted-message handling | Sai | 3 |
| F5 | Propose, accept and revise sessions without schedule conflicts; push notifications to affected members | Saketh | 3 |
| F6 | Server-authoritative shared focus timer with synced pause/resume and reconnect recovery | Saketh | 3 |
| F7 | **Featured AI Logic:** study-sequence planner compared against deadline-first sorting | Saketh | 3 |

### Must-Solve Challenges

| ID | Challenge | Approach |
| --- | --- | --- |
| C1 | Real-time occupancy tracking | Check-ins expire after 2 h; opening a room clears expired check-ins (rules allow deleting only *expired* ones); `occupancyUpdatedAt` older than 15 min shows *Stale*, never a false *Available* |
| C2 | Course-centric data organization | Groups keyed by `courseCode`; profile courses drive group search and planner task tags |
| C3 | Coordinating group schedules | Proposal checks every member's public free/busy blocks and names who is busy (never why); accepting is blocked if it overlaps a session you already accepted, naming the clash |
| C4 | Synchronized shared timer | Timer doc stores `startedAt`, `elapsedMs`, `state` as server timestamps; rules check them against `request.time`; each client measures its clock offset to the server and computes remaining time from it |

> **Disclosure:** there is no real campus sensor or booking integration. Room data is seeded and occupancy comes from user check-ins. All demo accounts and data are synthetic.

---

## What was built vs. the proposal

We built the core loop end to end. The table is honest about what was cut, so nothing in the demo claims a service we did not ship.

| Area | Status | Notes |
| --- | --- | --- |
| F1 Auth & profile | ✅ Built | Email/password, password reset, inline validation, courses, weekly availability grid, contact preference, persists across relaunch |
| F1 Google sign-in | ✅ Built | Firebase Auth Google provider (Custom Tab flow); app SHA-1/SHA-256 registered. The Google provider must be enabled under Authentication → Sign-in method |
| F2 Rooms + C1 occupancy | ✅ Built | Filters (seats, amenities, available now); Available / Full / Stale / Unknown / Unavailable; 2 h check-in expiry; one check-in per user |
| F3 Groups + C2 | ✅ Built | Create/join by course, my courses ranked first, capacity enforced by **security rules**, owner removal, member exit, "Join to view" for non-members |
| F4 Chat | ✅ Built | Members only (rules), ordered by server timestamp, *Pending…* while offline, *message removed* on delete |
| F5 Sessions + C3 | ✅ Built (partial) | Propose / accept / decline / revise / cancel; conflict box names busy members and your clashing session. **No FCM push**: members see changes live in the group screen |
| F6 Shared timer + C4 | ✅ Built | Start / pause / resume / end for everyone, presence count, *Reconnecting…* banner, clock-offset resync on reconnect |
| F7 AI planner | ✅ Built | On-device planner vs deadline-first, 8 scenarios, metrics, failure case, live daily-cap variation, deadline-first fallback on error |
| Analytics | ✅ Built | `room_checkin`, `group_join`, `session_accept`, `timer_start`, `plan_generated` |
| Cloud Functions | ❌ Replaced | Project is on the free **Spark** plan, which cannot deploy Functions. Server-side enforcement moved into `firestore.rules` (see below) |
| Remote Config | ✅ Built | `planner_enabled` (AI kill switch → deadline-first), `stale_minutes` (room Stale threshold), `seasonal_theme` (`default` / `winter`). Real-time updates, so a console change shows in the running app. Template: `remoteconfig.template.json` |
| Crashlytics | ✅ Built | Flutter and async errors reported; **Profile → Developer tools → Force test crash** |
| Cloud Storage | ❌ Cut | New Firebase projects need the Blaze plan for a Storage bucket |
| FCM push | ❌ Cut | Sending pushes needs a server (Cloud Functions), which Spark cannot deploy |
| Maps, App Check | ❌ Cut | Maps needs a separate API key; App Check was a stretch goal |

### Why rules instead of Cloud Functions

On the Spark plan the security rules are the server-side authority. They run on Google's servers and validate every write, so a modified client still cannot:

- **overfill a group**: a join must add exactly the caller, increase `memberCount` by 1, and keep it ≤ `capacity` (T3);
- **read a group's chat or sessions without membership** (T2);
- **fake timer progress**: `startedAt` / `updatedAt` must equal `request.time`, and a pause must report elapsed time within 3 s of `elapsed + (request.time − startedAt)`;
- **raise a room's occupancy** without creating their own check-in in the same write.

The session-overlap check (T5) runs on the client before accepting; rules cannot query other documents to compare time ranges. With Blaze this check would move into `onSessionWrite`.

> **Disclosure:** there is no campus sensor or booking integration. Rooms are synthetic (seeded from the app's *Load synthetic demo rooms* button), and occupancy comes from in-app check-ins. All accounts and data are synthetic.

---

## Tech stack (as built)

| Layer | Choice |
| --- | --- |
| UI | Flutter 3.47 (Dart), Material 3 |
| State | Riverpod (`authProvider`, `meProvider`) + Firestore streams |
| Navigation | Navigator + bottom `NavigationBar` (go_router dropped, since there are no push deep links without FCM) |
| Backend | Firebase Auth (email/password + Google), Cloud Firestore (offline persistence on), Remote Config, Crashlytics, Analytics |
| Server authority | `firestore.rules` |
| AI logic | `lib/planner/planner.dart`, a pure-Dart, on-device constraint scheduler |
| Tests | `flutter_test`, Firestore emulator + `@firebase/rules-unit-testing` |

---

## Featured AI Logic — Study Sequence Planner (F7)

| Item | Definition |
| --- | --- |
| Inputs | Tasks (title, course, deadline, estimated hours, priority 1 = high … 3 = low), weekly availability, accepted group sessions (busy), 7-day horizon, daily cap (default 6 h, adjustable live) |
| Output | Study blocks (task, date, start, end), each with a one-line reason; unscheduled tasks with shortfall, reason and suggestion; metrics panel |
| Method | Score = (hours needed ÷ free hours before deadline) × priority weight. Tasks split into 30–90 min chunks; each chunk goes to the lightest day that respects the deadline and cap; a repair pass moves chunks off the busiest day |
| Baseline | Deadline-first: sort by deadline, fill the earliest free slots, no balancing, no deadline check |
| Test data | 8 synthetic JSON scenarios in `test/planner_scenarios/` |
| Metrics | Conflicts · Deadline misses · Balance (std-dev of daily hours) · Uncovered hours |
| Failure case | Scenario 8: the AI plan drops 9.5 h and says why; the baseline schedules 6 blocks past their deadlines |
| Fallback | Missing estimate → 2 h, block marked *estimated*; past deadline → unscheduled; planner error or Remote Config `planner_enabled = false` → deadline-first list |
| Privacy | Runs on device; tasks and plans stay under `users/{uid}`; no external AI service |

Full results: [`docs/planner_results.md`](docs/planner_results.md), regenerated by `flutter test test/planner_eval_test.dart`.

---

## Getting started

```bash
git clone https://github.com/SakethSagar05/Project-2.git
cd Project-2
flutter pub get
```

Firebase config is **not committed**. Either run `flutterfire configure --project=project-2-ea251`, or download `google-services.json` for package `com.focusnflow.focusnflow` from the Firebase console into `android/app/` and create `lib/firebase_options.dart` from it.

Deploy the rules (Firebase console → Firestore → Rules, paste `firestore.rules`, Publish; or `firebase deploy --only firestore:rules`), then:

```bash
flutter run
flutter build apk --release   # build/app/outputs/flutter-apk/app-release.apk
```

First run: register, fill in your profile, then on **Rooms** tap *Load synthetic demo rooms*.

---

## Testing

```bash
flutter test                                 # all unit tests
flutter test test/planner_eval_test.dart     # F7 evaluation table → docs/planner_results.md
```

| ID | Case | How it is verified |
| --- | --- | --- |
| T1 | Invalid email / 5-char password | `test/logic_test.dart` + inline form errors |
| T2 | Non-member opens group chat | `rules-test`: non-member read/post denied; app shows "Join to view" |
| T3 | 7th user joins a group of 6 | `rules-test`: join of a full group denied; app shows "Group is full" |
| T4 | Occupancy updated 20 min ago | `logic_test.dart`: shows *Stale* |
| T5 | Accept an overlapping session | `logic_test.dart` (clash named) + manual demo |
| T6 | Timer remaining time after reconnect | `logic_test.dart` timer maths + two-device / airplane-mode demo |
| T7 | Task exceeds free time | `planner_eval_test.dart` scenario 8 |
| T8 | Chat message sent offline | Manual demo: *Pending…* then delivered |

Security rules are tested in the Firestore emulator with owner, member and non-member accounts: **32 tests** covering T2, T3, group rename, session acceptance, timer authority, check-ins and privacy.

```bash
cd rules-test && npm install
export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"   # any JDK 11+
npm run emulator-test
```

---

## Project structure

```
lib/
  main.dart                 auth gate, bottom navigation, error helpers
  firebase_options.dart     (gitignored)
  data/repo.dart            all Firestore reads/writes + analytics events
  logic/logic.dart          validation, room status, conflicts, timer maths
  planner/planner.dart      F7 planner + deadline-first baseline + metrics
  planner/scenario.dart     scenario JSON loader
  screens/                  auth, profile, rooms, groups (+chat), session (+timer), planner
test/
  logic_test.dart
  planner_eval_test.dart
  planner_scenarios/        8 fixed scenarios
firestore.rules
firebase.json
docs/
```

## Data model (Firestore)

| Collection | Key fields | Access (enforced in rules) |
| --- | --- | --- |
| `users/{uid}` (+ `tasks`, `plans`, `meta`) | name, email, courses[], availability[], contactPrefs, role, checkedInRoomId | Owner only; role immutable |
| `publicProfiles/{uid}` | displayName, courses[], freeBlocks[] | Signed-in read; owner write |
| `rooms/{roomId}` | name, building, capacity, amenities[], occupancy, occupancyUpdatedAt, status | Signed-in read; occupancy ±1 only, +1 tied to own check-in |
| `rooms/{roomId}/checkins/{uid}` | uid, checkedInAt, expiresAt (≤ 3 h) | Owner creates; owner or anyone-if-expired deletes |
| `groups/{groupId}` | courseCode, name, ownerId, capacity, memberCount, memberIds[], memberNames | Signed-in read; join/leave/remove validated |
| `groups/{groupId}/messages/{id}` | senderId, text, createdAt, deleted | Members only |
| `groups/{groupId}/sessions/{id}` | start, end, room, proposedBy, status, acceptedBy[] | Members; proposer/owner edit; members accept/decline only themselves |
| `timers/{sessionId}` (+ `presence`) | groupId, state, startedAt, elapsedMs, durationMs, updatedBy | Members; transitions validated against `request.time` |

## Known limitations

- Occupancy depends on students checking in and out; it is not sensor data.
- No push notifications; session changes appear live in the app only.
- Session-overlap checks run on the client (see *Why rules instead of Cloud Functions*).
- Android only. Planner hours are user estimates, not measured workload.

Design changes are tracked in [`docs/design-log.md`](docs/design-log.md).
