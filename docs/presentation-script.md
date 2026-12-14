# FocusNFlow presentation script

Read the text as written. Lines in [brackets] are actions, not words to say.

## Slide 1 · Saketh · about 0:40

Hi, I'm Saketh Sagar Kokkireni, and this is Sai Athota. Our final project is FocusNFlow, a campus study organizer on the undergraduate track. In one sentence: it helps a student find an open room, form a group for their course, agree on a time, and then focus together on one shared timer. It's built in Flutter with Firebase Auth, Firestore, Remote Config, Crashlytics and Analytics. We'll answer FOC-U1, the core workflow, and FOC-U2, the featured AI logic, as we go, and each of us will answer our own lifecycle questions on the parts we built. Sai is going to start with the problem.

## Slide 2 · Sai · about 1:10

Thanks, Saketh. This slide also answers UG-01, planning and users.

Our primary user is an undergraduate taking four or five courses who studies with classmates. In the proposal we found group study breaks down at three points.

First, no one knows which rooms are free. Students walk from building to building, and when there is occupancy data, it's often old.

Second, scheduling takes dozens of messages. Four or five people each have a busy calendar, and there's no shared view of who is actually free.

Third, focus sessions drift. One person starts a timer, someone else pauses, and the group falls out of sync.

So we wrote down what success looks like as one requirement: a student gets a room, a group, an accepted session and a synced timer in under two minutes. Everything you'll see today is checked against that requirement. Back to Saketh for what we built.

## Slide 3 · Saketh · about 1:05

Here's the whole app on one slide, in the order a student uses it.

Find: the Rooms tab lists rooms with seat and amenity filters and a live status, and you can check in.
Join: course groups with a capacity limit. The owner can remove members, and members can leave.
Talk: a members-only chat that keeps working offline and sends when you reconnect.
Schedule: propose a session, accept it, or revise it, and the app names any clash before anyone commits.
Focus: one timer for the whole group, and the server is the source of truth.
Plan: an on-device AI study planner, which we compare against a simple deadline-first baseline.

That's eleven screens behind four tabs. To be clear about the data: the rooms are synthetic, occupancy comes from in-app check-ins rather than campus sensors, and every account in this demo is a test account.

## Slide 4 · Saketh · about 1:35

This is our biggest technical decision.

The proposal planned Cloud Functions, one to handle group joins and one to control the timer. But the free Spark plan can't deploy Cloud Functions. So instead of trusting the app, we made Firestore security rules our server.

On the left is the Flutter app. It uses Riverpod streams for the signed-in user and their profile, Firestore's offline cache, and plain Dart functions for room status, conflict checks and timer maths, so those can be unit tested. The AI planner also runs on the device.

In the middle are the rules. They enforce group capacity and membership, they make chat and sessions members-only, they require timer timestamps to equal the server's request time, and they only allow occupancy to go up by one if you also wrote your own check-in.

Why does that matter? Rules run on Google's servers for every write. So even a modified copy of the app can't overfill a group or fake timer progress. We'll prove that later with 32 automated rules tests. Sai, over to you for rooms.

## Slide 5 · Sai · about 1:25

This is the first part of FOC-U1: room discovery and stale occupancy.

The design goal is that a room never shows a false "Available". A room is in one of five states. Available means a fresh update and free seats. Full means occupancy equals capacity. Stale means no update for fifteen minutes or more. Unknown means nobody has ever checked in. And Unavailable means the room is closed.

Here's how occupancy stays honest. When you check in, the app writes your check-in document and adds one to the room's occupancy in a single transaction. You can only have one active check-in, and check-ins expire after two hours, so abandoned seats free up on their own. In my last pull request I added a countdown on the room screen so you can see when your check-in expires.

Stale isn't guessed. It comes from the time occupancy was last updated, so an old count is flagged, not trusted. That's unit test T4: occupancy updated twenty minutes ago shows Stale. Now let me show it live.

## Slide 6 · Sai · about 2:00

[Switch to the emulator. Rooms tab.]

This is also my lifecycle question, UG-04, Firebase integration. The workflow is checking in to a room.

[Tap Library 2-East. Tap Check in.]

I'm signed in with Firebase Auth, so the app knows my user ID. Tapping Check in runs a Firestore transaction that writes my check-in and adds one to this room. The rules only accept that plus one because my own check-in is in the same write. You can see it went to one of six, Available, updated just now. That check-in also logs a room_checkin event to Analytics.

[Open the Firebase console, Remote Config.]

Now the third service, Remote Config. Stale minutes is fifteen. I'll change it to one and publish.

[Edit stale_minutes to 1. Publish. Switch back to the app. Go back to the Rooms list.]

The app listens for config updates, so without a rebuild, rooms that haven't been updated in the last minute now show Stale. That's how the audience can verify each service: the count changed, the console changed, and the badge changed.

[Set stale_minutes back to 15 and publish. Switch back to the slides.]

## Slide 7 · Sai · about 1:20

This is the membership part of FOC-U1.

Course groups have a capacity, and the server refuses to overfill them. That's test T3. A join has to add exactly the person joining and keep the member count at or below capacity. In the app, the seventh student in a group of six sees "Group is full". But even if someone modified the app, the rules reject the write.

Second, members only, that's T2. Chat and sessions can only be read if your user ID is in the group's member list. Non-members see "Join to view". The owner can remove members, members can leave, and I added a confirmation before either one happens.

Third, offline-safe chat, T8. Messages wait in the offline cache, show Pending, and then deliver in server-timestamp order.

And groups are course-centric: your groups come first, then groups for your courses, then everything else. Let me show the reconnect.

## Slide 8 · Sai · about 1:30

[Switch to the emulator. Groups tab.]

Here's my group. It shows the Owner label and one of six members, which is the authorized membership state.

[Open Finals Study Crew. Tap Chat.]

I'll turn on airplane mode to simulate losing signal.

[Turn airplane mode on from the quick settings.]

The app shows an offline banner right away. Now I'll send a message.

[Type "Meet at Library 2-East" and send.]

It shows Pending, because it's only in the local cache so far. It hasn't reached Firestore yet.

[Turn airplane mode off. Wait a few seconds.]

And once we reconnect, the banner goes away and the message gets its server timestamp. That's the reconnect case from FOC-U1. Back to Saketh for scheduling.

[Switch back to the slides.]

## Slide 9 · Saketh · about 1:10

Thanks, Sai. This is the scheduling part of FOC-U1.

A session goes through propose, accept and revise. When you propose a time, the app checks each member's free and busy blocks. When you accept, it blocks you if that overlaps a session you already accepted, and it names the clash. That's test T5.

If the proposer revises the time, everyone's acceptance resets, so everyone confirms the new time. Only the proposer or the group owner can revise, and members can only change their own acceptance. The rules enforce that too.

On the right is what a conflict looks like: Sai isn't free at this time, and you already accepted another session.

One privacy point: members see who is busy, but never why. Your availability and your tasks are only readable by you.

## Slide 10 · Saketh · about 1:10

This is the shared timer, the last part of FOC-U1.

The goal is that every phone shows the same second. The trick is that no phone's clock is trusted. Remaining time equals the duration minus elapsed time, minus the time since the server says it started.

Each phone measures how far its own clock is from Firebase's clock, and corrects for it. The start and update times are server timestamps, and the rules require them to equal the server's request time, so you can't fake a start time. A pause has to report elapsed time within three seconds of what the server computes.

If you go offline, the timer shows Reconnecting. When you come back, the app measures the clock offset again and jumps to the correct time. That's T6. And a heartbeat every twenty seconds shows who's in the session.

## Slide 11 · Saketh · about 1:30

[Switch to the emulator. Groups → Finals Study Crew.]

First the conflict. I'll tap Propose.

[Tap Propose.]

The default time overlaps a session I already accepted, so before I send anything the app shows the red box and names the clash: you already accepted Finals Study Crew at six PM. Nobody had to message anyone to find that out.

[Tap Back. Tap Focus timer on the session.]

Now the timer. It's paused from an earlier run. I'll resume it.

[Tap Resume. Let it run for a few seconds. Tap Pause.]

Every member's phone reads this same timer document, so a second phone in the group pauses at the same second. Under the controls you can see "Clock synced to server" with the measured offset in milliseconds. That's the number we correct for.

[Switch back to the slides.]

## Slide 12 · Saketh · about 1:25

Now FOC-U2, the featured AI logic. It's a planner you can explain, not a chatbot.

It runs in five steps. One, score: urgency is the hours a task needs divided by the free hours before its deadline, times a priority weight. Two, chunk: split each task into thirty to ninety minute blocks. Three, place: each block goes to the lightest day that still meets the deadline and the daily cap. Four, repair: move blocks off the busiest day when that lowers the peak. Five, explain: every block carries a one-line reason, and any work that doesn't fit is listed with how many hours it's short.

The contract on the right says what goes in and what comes out. Inputs are your tasks, your weekly availability, your accepted sessions and a daily cap. The baseline is deadline-first, earliest free slot. The fallback: a task with no estimate gets two hours and is marked as estimated, and if the planner fails or is switched off in Remote Config, you get the baseline. Everything runs on the device, with no external AI API.

## Slide 13 · Saketh · about 1:15

To evaluate it, we wrote eight fixed scenarios as JSON files and ran both planners on each one. The chart shows the standard deviation of daily study hours. Lower means a more even week.

Across all sixteen plans there were zero conflicts. The AI plan had zero deadline misses, against seven for the baseline. And on scenarios one to seven, the AI plan's daily load was about 2.8 times more even.

Scenario eight is the one exception, where the baseline looks better on balance. That's the failure case on the next slide. All of this reruns with one command, flutter test on the planner eval test, which rewrites docs/planner_results.md.

## Slide 14 · Saketh · about 1:10

Scenario eight is the infeasible case: the total hours are more than the free time.

The AI plan doesn't pretend. It leaves nine and a half hours unscheduled, four hours of midterm review and five and a half of an essay, and each card says why and what to do: lower the estimate, extend the deadline, or raise the daily cap.

The deadline-first plan looks complete. It schedules everything, but six blocks land after their deadlines. Its balance number is better here only because it packs late work into empty days. A student wouldn't notice until it's too late.

So our takeaway is that balance is the goal only for work that can still meet its deadline.

## Slide 15 · Saketh · about 1:45

[Switch to the emulator. Planner tab.]

Here are four real tasks for CSC 4360 due Thursday, one with no estimate, so it uses the two-hour default.

[Tap Regenerate. Scroll to the metrics.]

Zero conflicts and zero deadline misses for both plans, but the AI plan is more even, about 1.9 hours of standard deviation against 2.7. Each block says why it was placed there.

[Tap Deadline-first.]

Deadline-first just fills the earliest free slots, so Monday gets six hours.

[Tap AI plan. Open the Firebase console, Remote Config.]

This is my live change. I'll set planner_enabled to false and publish.

[Set planner_enabled to false. Publish. Switch back to the app.]

The app now explains that the AI planner is off and shows the deadline-first list. That's the fallback working without a new release.

[Set planner_enabled back to true and publish. Switch back to the slides.]

The third screenshot here shows the failure case in the real app: with only three free blocks, the AI plan reported eight uncovered hours instead of the three deadline misses the baseline made.

## Slide 16 · Saketh · about 1:25

This is my lifecycle question, UG-05, testing and debugging.

Every case in this table has a way to check it again. Validation, stale occupancy, conflicts and timer clock skew are unit tests. Membership and capacity are rules tests that run in the Firestore emulator as the owner, a member and a non-member. That's 61 automated tests in total: 29 in Dart and 32 rules tests.

The normal case and edge case for stale occupancy: a fresh update with free seats is Available, and occupancy updated twenty minutes ago is Stale, not Available. Both are in logic_test.dart.

And here's a test that caught a real bug. During our final run-through tonight, the focus timer screen never stopped loading. The screen redraws four times a second for the countdown, and every redraw opened a new Firestore listener, so data never arrived. We fixed it by creating the listener once. That's the commit "Fix focus timer stuck loading". We then confirmed in the app that the timer starts, pauses and syncs. The live demo you just saw ran on that fix.

## Slide 17 · Sai · about 1:15

This is my second lifecycle question, UG-07, collaboration.

Everything on the left shipped, including Google sign-in, Remote Config, Crashlytics and the 32 rules tests. On the right is what we cut and why. Cloud Functions and Cloud Storage need the paid Blaze plan, so the rules do the enforcing instead. Push notifications need a server to send them. Maps needs a separate API key, and App Check was a stretch goal.

For collaboration, my work went in through pull requests on GitHub, and Saketh reviewed them. PR one fixed two places where the app could show an error on a screen that was already closed, and added owner-only group rename with three rules tests. PR three added the Owner label on the groups list, a confirmation before leaving or removing a member, and the check-in countdown. Every commit has my name on it, and commits written with AI help say so in a Co-Authored-By line.

## Slide 18 · Both · about 0:45

[Saketh:] To wrap up: Sai owned auth and profile, rooms and occupancy, and groups and chat. I owned scheduling, the shared timer, and the AI planner and its evaluation. We used Claude as a coding assistant, and we verified its work with the tests and the live run you just saw.

[Sai:] Next, with the Blaze plan we'd move these checks into Cloud Functions, add push notifications with deep links, add photo uploads with Storage, and add a map of rooms.

[Saketh:] The code, the tested APK and this deck are on GitHub at SakethSagar05 slash Project-2. Thanks for watching.
