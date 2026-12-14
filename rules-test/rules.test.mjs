// Security rules tests (T2, T3, timer authority, privacy) against the
// Firestore emulator. Run from repo root:
//   cd rules-test && npm install && npm run emulator-test
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  Timestamp,
  arrayRemove,
  arrayUnion,
  deleteDoc,
  doc,
  getDoc,
  increment,
  serverTimestamp,
  setDoc,
  updateDoc,
  writeBatch,
} from 'firebase/firestore';

const OWNER = 'owner';
const MEMBER = 'member';
const OUTSIDER = 'nonmember';
let env;

const db = (uid) => env.authenticatedContext(uid).firestore();
const seed = (fn) => env.withSecurityRulesDisabled((ctx) => fn(ctx.firestore()));

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-focusnflow',
    firestore: {
      rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
      host: '127.0.0.1',
      port: 8080,
    },
  });
});

after(async () => env.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
  await seed(async (f) => {
    await setDoc(doc(f, 'groups/g1'), {
      courseCode: 'CSC 4360', name: 'Study Squad', ownerId: OWNER, ownerName: 'Maya',
      capacity: 2, memberCount: 2, memberIds: [OWNER, MEMBER],
      memberNames: { [OWNER]: 'Maya', [MEMBER]: 'Sai' },
    });
    await setDoc(doc(f, 'groups/g2'), {
      courseCode: 'CSC 4360', name: 'Open Group', ownerId: OWNER, ownerName: 'Maya',
      capacity: 6, memberCount: 1, memberIds: [OWNER], memberNames: { [OWNER]: 'Maya' },
    });
    await setDoc(doc(f, 'groups/g1/messages/m1'), {
      senderId: OWNER, text: 'hi', createdAt: Timestamp.now(), deleted: false,
    });
    await setDoc(doc(f, 'groups/g1/sessions/s1'), {
      start: Timestamp.fromMillis(Date.now() + 86400000),
      end: Timestamp.fromMillis(Date.now() + 93600000),
      proposedBy: OWNER, status: 'proposed', acceptedBy: [OWNER], room: 'Library 2-East',
    });
    await setDoc(doc(f, 'rooms/r1'), {
      name: 'Library 2-East', capacity: 6, occupancy: 0, occupancyUpdatedAt: null, status: 'open',
    });
    await setDoc(doc(f, 'users/member'), { name: 'Sai', role: 'student' });
  });
});

describe('T2 members-only chat', () => {
  test('member can read messages', async () => {
    await assertSucceeds(getDoc(doc(db(MEMBER), 'groups/g1/messages/m1')));
  });
  test('non-member cannot read messages', async () => {
    await assertFails(getDoc(doc(db(OUTSIDER), 'groups/g1/messages/m1')));
  });
  test('non-member cannot post', async () => {
    await assertFails(setDoc(doc(db(OUTSIDER), 'groups/g1/messages/x'), {
      senderId: OUTSIDER, text: 'let me in', createdAt: serverTimestamp(), deleted: false,
    }));
  });
  test('member cannot fake the send time', async () => {
    await assertFails(setDoc(doc(db(MEMBER), 'groups/g1/messages/x'), {
      senderId: MEMBER, text: 'backdated', createdAt: Timestamp.fromMillis(0), deleted: false,
    }));
  });
  test('member cannot delete someone else\'s message', async () => {
    await assertFails(updateDoc(doc(db(MEMBER), 'groups/g1/messages/m1'), { deleted: true, text: '' }));
  });
  test('non-member cannot read sessions', async () => {
    await assertFails(getDoc(doc(db(OUTSIDER), 'groups/g1/sessions/s1')));
  });
});

describe('T3 group capacity and membership', () => {
  test('join with room left succeeds', async () => {
    await assertSucceeds(updateDoc(doc(db(OUTSIDER), 'groups/g2'), {
      memberIds: arrayUnion(OUTSIDER), memberCount: increment(1), [`memberNames.${OUTSIDER}`]: 'Ana',
    }));
  });
  test('join a full group is rejected', async () => {
    await assertFails(updateDoc(doc(db(OUTSIDER), 'groups/g1'), {
      memberIds: arrayUnion(OUTSIDER), memberCount: increment(1),
    }));
  });
  test('join without incrementing memberCount is rejected', async () => {
    await assertFails(updateDoc(doc(db(OUTSIDER), 'groups/g2'), { memberIds: arrayUnion(OUTSIDER) }));
  });
  test('cannot add someone else', async () => {
    await assertFails(updateDoc(doc(db(OUTSIDER), 'groups/g2'), {
      memberIds: arrayUnion('stranger'), memberCount: increment(1),
    }));
  });
  test('cannot raise capacity as a non-owner', async () => {
    await assertFails(updateDoc(doc(db(MEMBER), 'groups/g1'), { capacity: 50 }));
  });
  test('owner can rename the group', async () => {
    await assertSucceeds(updateDoc(doc(db(OWNER), 'groups/g1'), { name: 'CSC 4360 Finals Crew' }));
  });
  test('member cannot rename the group', async () => {
    await assertFails(updateDoc(doc(db(MEMBER), 'groups/g1'), { name: 'Hijacked' }));
  });
  test('owner rename cannot sneak in a capacity change', async () => {
    await assertFails(updateDoc(doc(db(OWNER), 'groups/g1'), { name: 'Bigger', capacity: 50 }));
  });
  test('member can leave', async () => {
    await assertSucceeds(updateDoc(doc(db(MEMBER), 'groups/g1'), {
      memberIds: arrayRemove(MEMBER), memberCount: increment(-1),
    }));
  });
  test('owner can remove a member', async () => {
    await assertSucceeds(updateDoc(doc(db(OWNER), 'groups/g1'), {
      memberIds: arrayRemove(MEMBER), memberCount: increment(-1),
    }));
  });
  test('member cannot remove the owner', async () => {
    await assertFails(updateDoc(doc(db(MEMBER), 'groups/g1'), {
      memberIds: arrayRemove(OWNER), memberCount: increment(-1),
    }));
  });
});

describe('Sessions', () => {
  test('member can accept for themselves', async () => {
    await assertSucceeds(updateDoc(doc(db(MEMBER), 'groups/g1/sessions/s1'), {
      acceptedBy: arrayUnion(MEMBER),
    }));
  });
  test('member cannot accept on behalf of someone else', async () => {
    await assertFails(updateDoc(doc(db(MEMBER), 'groups/g1/sessions/s1'), {
      acceptedBy: arrayUnion('someone-else'),
    }));
  });
  test('member cannot change the time of someone else\'s proposal', async () => {
    await assertFails(updateDoc(doc(db(MEMBER), 'groups/g1/sessions/s1'), {
      start: Timestamp.fromMillis(Date.now() + 3600000),
    }));
  });
});

describe('Shared timer is server-authoritative', () => {
  const start = (extra = {}) => ({
    groupId: 'g1', state: 'running', durationMs: 50 * 60000, elapsedMs: 0,
    startedAt: serverTimestamp(), updatedAt: serverTimestamp(), updatedBy: MEMBER, ...extra,
  });
  test('member can start with server timestamps', async () => {
    await assertSucceeds(setDoc(doc(db(MEMBER), 'timers/s1'), start()));
  });
  test('client-chosen start time is rejected', async () => {
    await assertFails(setDoc(doc(db(MEMBER), 'timers/s1'),
      start({ startedAt: Timestamp.fromMillis(Date.now() - 40 * 60000) })));
  });
  test('non-member cannot start the group timer', async () => {
    await assertFails(setDoc(doc(db(OUTSIDER), 'timers/s1'), start({ updatedBy: OUTSIDER })));
  });
  test('pause that claims 40 extra minutes is rejected', async () => {
    await assertSucceeds(setDoc(doc(db(MEMBER), 'timers/s1'), start()));
    await assertFails(updateDoc(doc(db(MEMBER), 'timers/s1'), {
      state: 'paused', elapsedMs: 40 * 60000, updatedAt: serverTimestamp(), updatedBy: MEMBER,
    }));
  });
  test('honest pause is accepted', async () => {
    await assertSucceeds(setDoc(doc(db(MEMBER), 'timers/s1'), start()));
    await assertSucceeds(updateDoc(doc(db(MEMBER), 'timers/s1'), {
      state: 'paused', elapsedMs: 500, updatedAt: serverTimestamp(), updatedBy: MEMBER,
    }));
  });
});

describe('Rooms and occupancy (C1)', () => {
  test('occupancy +1 without a check-in is rejected', async () => {
    await assertFails(updateDoc(doc(db(MEMBER), 'rooms/r1'), {
      occupancy: 1, occupancyUpdatedAt: serverTimestamp(),
    }));
  });
  test('check-in plus occupancy +1 in one batch succeeds', async () => {
    const f = db(MEMBER);
    const b = writeBatch(f);
    b.set(doc(f, `rooms/r1/checkins/${MEMBER}`), {
      uid: MEMBER, checkedInAt: serverTimestamp(),
      expiresAt: Timestamp.fromMillis(Date.now() + 2 * 3600000),
    });
    b.update(doc(f, 'rooms/r1'), { occupancy: 1, occupancyUpdatedAt: serverTimestamp() });
    await assertSucceeds(b.commit());
  });
  test('cannot delete someone else\'s active check-in', async () => {
    await seed((f) => setDoc(doc(f, `rooms/r1/checkins/${OWNER}`), {
      uid: OWNER, checkedInAt: Timestamp.now(), expiresAt: Timestamp.fromMillis(Date.now() + 3600000),
    }));
    await assertFails(deleteDoc(doc(db(MEMBER), `rooms/r1/checkins/${OWNER}`)));
  });
  test('anyone can clear an expired check-in', async () => {
    await seed((f) => setDoc(doc(f, `rooms/r1/checkins/${OWNER}`), {
      uid: OWNER, checkedInAt: Timestamp.fromMillis(Date.now() - 4 * 3600000),
      expiresAt: Timestamp.fromMillis(Date.now() - 3600000),
    }));
    await assertSucceeds(deleteDoc(doc(db(MEMBER), `rooms/r1/checkins/${OWNER}`)));
  });
});

describe('Privacy', () => {
  test('cannot read another user\'s private profile', async () => {
    await assertFails(getDoc(doc(db(OUTSIDER), 'users/member')));
  });
  test('cannot promote yourself to admin', async () => {
    await assertFails(updateDoc(doc(db(MEMBER), 'users/member'), { role: 'admin' }));
  });
  test('cannot read another user\'s tasks', async () => {
    await assertFails(getDoc(doc(db(OUTSIDER), 'users/member/tasks/t1')));
  });
});
