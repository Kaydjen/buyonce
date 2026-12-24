import assert from 'node:assert/strict';
import { test } from 'node:test';

import { decodeDoc, decodeValue, encodeValue, opToWrite } from '../src/firestore.js';
import { amountLabel, boughtText, commonSay, finalizeOps, recipientIds, saidText } from '../src/logic.js';
import { processAsk, processTrip } from '../src/process.js';
import { handleAsk, handleSend } from '../src/index.js';

const BASE = 'projects/p/databases/(default)/documents';

test('values survive an encode and decode round trip', () => {
  const v = { a: 'x', n: 3, d: 1.5, t: new Date('2026-11-03T10:00:00Z'), l: ['q', true], m: { k: false } };
  assert.deepEqual(decodeValue(encodeValue(v)), v);
});

test('opToWrite: mask, deletes, transforms and preconditions', () => {
  const w = opToWrite(
    {
      path: 'groups/g/products/p1',
      set: { planned: false },
      remove: ['plannedBy', 'plannedAt', 'need'],
      increment: { usage: 1 },
      serverTime: ['finalizedAt'],
      must: { updateTime: 'T' },
    },
    BASE,
  );
  assert.equal(w.update.name, `${BASE}/groups/g/products/p1`);
  assert.deepEqual(w.update.fields, { planned: { booleanValue: false } });
  assert.deepEqual(w.updateMask.fieldPaths, ['planned', 'plannedBy', 'plannedAt', 'need']);
  assert.deepEqual(w.updateTransforms, [
    { fieldPath: 'usage', increment: { integerValue: '1' } },
    { fieldPath: 'finalizedAt', setToServerValue: 'REQUEST_TIME' },
  ]);
  assert.deepEqual(w.currentDocument, { updateTime: 'T' });
  assert.deepEqual(opToWrite({ path: 'a/b', must: { exists: false } }, BASE).currentDocument, { exists: false });
});

test('recipients skip the sender and muted members', () => {
  const members = [
    { id: 'a', fields: { muted: false } },
    { id: 'b', fields: { muted: true } },
    { id: 'c', fields: {} },
  ];
  assert.deepEqual(recipientIds(members, 'a'), ['c']);
});

test('text lists three names and counts the rest', () => {
  assert.deepEqual(boughtText('Anna', ['Milk', 'Bread']), { title: 'Anna bought', body: 'Milk, Bread' });
  assert.equal(boughtText('Anna', ['a', 'b', 'c', 'd', 'e']).body, 'a, b, c and 2 more');
  assert.ok(boughtText('A', ['x'.repeat(80)]).body.length < 50);
});

// ---- processTrip with a fake world ----

const G = 'groups/g';

function world({ marks = ['p1', 'p2'], extra = {} } = {}) {
  const docs = new Map();
  const put = (path, fields) => docs.set(path, { path, id: path.split('/').pop(), updateTime: `t0`, fields });
  put(`${G}/trips/t1`, {
    userId: 'alice',
    open: false,
    sentAt: new Date(),
    marks: Object.fromEntries(marks.map((m) => [m, new Date()])),
    autoSendAt: new Date(),
    ...extra,
  });
  put(`${G}/members/alice`, { muted: false });
  put(`${G}/members/bob`, { muted: false });
  put(`${G}/members/carl`, { muted: true });
  put(`${G}/products/p1`, { name: 'Milk', planned: true, plannedBy: 'bob', usage: 2 });
  put(`${G}/products/p2`, { name: 'Bread', planned: false, usage: 0 });
  put('profiles/alice', { displayName: 'Alice' });
  for (const u of ['bob', 'carl']) put(`users/${u}`, { fcmToken: `token-${u}` });
  let version = 0;
  const log = { commits: [], pushes: [] };
  const api = {
    now: () => new Date('2026-11-03T12:00:00Z'),
    newId: () => `n${(version += 1)}`,
    async claim(trip, until) {
      const d = docs.get(trip.path);
      if (d.updateTime !== trip.updateTime) return null;
      d.updateTime = `t${(version += 1)}`;
      d.fields.autoSendAt = until;
      return { ...d, fields: { ...d.fields } };
    },
    async listDocs(col) {
      return [...docs.values()].filter((d) => d.path.startsWith(`${col}/`));
    },
    async getDocs(paths) {
      return new Map(paths.filter((p) => docs.has(p)).map((p) => [p, docs.get(p)]));
    },
    async openAsks(group) {
      return [...docs.values()].filter(
        (d) => d.path.startsWith(`${group}/notices/`) && d.fields.kind === 'needed' && !d.fields.seen,
      );
    },
    async commit(ops) {
      log.commits.push(ops);
    },
    async push(m) {
      log.pushes.push(m);
      return m.token === 'token-bob' && world.bobGone ? 'unregistered' : 'ok';
    },
  };
  return { docs, api, log, trip: () => docs.get(`${G}/trips/t1`) };
}

test('send: finalize once, one notice and one push for the other unmuted member', async () => {
  const w = world();
  const r = await processTrip(w.api, w.trip());
  assert.deepEqual(r, { status: 'sent', pushed: 1 });
  const finalize = w.log.commits[0];
  assert.deepEqual(finalize[0].set, { open: false });
  assert.deepEqual(finalize[0].serverTime, ['finalizedAt']); // sentAt already set by the client
  const p1 = finalize.find((o) => o.path.endsWith('products/p1'));
  assert.deepEqual(p1.remove, ['plannedBy', 'plannedAt']); // nothing else was on it
  assert.deepEqual(p1.increment, { usage: 1 });
  const p2 = finalize.find((o) => o.path.endsWith('products/p2'));
  assert.equal(p2.set, undefined); // not planned and nothing to clear: only the counter moves
  assert.equal(p2.remove, undefined);
  const notices = finalize.filter((o) => o.path.includes('/notices/'));
  assert.equal(notices.length, 1);
  assert.equal(notices[0].set.toUserId, 'bob');
  assert.equal(w.log.pushes.length, 1);
  assert.equal(w.log.pushes[0].token, 'token-bob');
  assert.equal(w.log.pushes[0].title, 'Alice bought');
  assert.equal(w.log.pushes[0].body, 'Milk, Bread');
  const last = w.log.commits.at(-1)[0];
  assert.deepEqual(last.remove, ['autoSendAt']);
  assert.ok(last.set.pushedAt);
});

test('two runners at once: exactly one sends', async () => {
  const w = world();
  const a = { ...w.trip() };
  const b = { ...w.trip() };
  const results = await Promise.all([processTrip(w.api, a), processTrip(w.api, b)]);
  assert.deepEqual(results.map((r) => r.status).sort(), ['lost', 'sent']);
  assert.equal(w.log.pushes.length, 1);
});

test('an auto-sent open trip also gets sentAt', async () => {
  const w = world({ extra: { open: true, sentAt: undefined } });
  delete w.trip().fields.sentAt;
  await processTrip(w.api, w.trip());
  assert.deepEqual(w.log.commits[0][0].serverTime, ['sentAt', 'finalizedAt']);
});

test('retry after a crash: finalized already, so no second notice, push still goes', async () => {
  const w = world({ extra: { finalizedAt: new Date() } });
  await processTrip(w.api, w.trip());
  assert.equal(w.log.commits.filter((c) => c.some((o) => o.path.includes('/notices/'))).length, 0);
  assert.equal(w.log.pushes.length, 1);
});

test('a pushed trip is not sent again, only the lease is removed', async () => {
  const w = world({ extra: { pushedAt: new Date() } });
  const r = await processTrip(w.api, w.trip());
  assert.equal(r.status, 'already');
  assert.equal(w.log.pushes.length, 0);
  assert.deepEqual(w.log.commits[0][0].remove, ['autoSendAt']);
});

test('an empty trip closes without notices or push', async () => {
  const w = world({ marks: [] });
  const r = await processTrip(w.api, w.trip());
  assert.deepEqual(r, { status: 'sent', pushed: 0 });
  assert.equal(w.log.pushes.length, 0);
  assert.equal(w.log.commits[0].length, 1);
});

test('an unregistered token is removed with a precondition', async () => {
  world.bobGone = true;
  const w = world();
  await processTrip(w.api, w.trip());
  world.bobGone = false;
  const removal = w.log.commits.find((c) => c[0].path === 'users/bob');
  assert.deepEqual(removal[0].remove, ['fcmToken']);
  assert.deepEqual(removal[0].must, { updateTime: 't0' });
});

test('deleted products are skipped', async () => {
  const w = world();
  w.docs.delete(`${G}/products/p2`);
  await processTrip(w.api, w.trip());
  assert.equal(w.log.commits[0].filter((o) => o.path.includes('/products/')).length, 1);
  assert.equal(w.log.pushes[0].body, 'Milk');
});

test('send clears the amount and the words of every product of the trip, planned or not', async () => {
  const w = world();
  const said = { by: 'bob', kind: 'ask', at: new Date() };
  Object.assign(w.docs.get(`${G}/products/p1`).fields, { need: { count: 2 }, say: said });
  Object.assign(w.docs.get(`${G}/products/p2`).fields, { need: { g: 500 }, say: said });
  await processTrip(w.api, w.trip());
  const ops = w.log.commits[0];
  assert.deepEqual(ops.find((o) => o.path.endsWith('products/p1')).remove, ['plannedBy', 'plannedAt', 'need', 'say']);
  const p2 = ops.find((o) => o.path.endsWith('products/p2'));
  assert.deepEqual(p2.remove, ['need', 'say']);
  assert.equal(p2.set, undefined);
});

test('a product planned again after the send keeps its new plan, amount and words', async () => {
  const w = world();
  const sentAt = w.trip().fields.sentAt;
  Object.assign(w.docs.get(`${G}/products/p1`).fields, {
    plannedAt: new Date(+sentAt + 1000), need: { count: 2 }, say: { by: 'bob', kind: 'ask', at: new Date() },
  });
  await processTrip(w.api, w.trip());
  const p1 = w.log.commits[0].find((o) => o.path.endsWith('products/p1'));
  assert.equal(p1.set, undefined);
  assert.equal(p1.remove, undefined);
  assert.deepEqual(p1.increment, { usage: 1 });
});

test('the push of a purchase takes the place of the asks it settles', async () => {
  const w = world();
  const ask = (id, fromUserId, toUserId, productIds) =>
    w.docs.set(`${G}/notices/${id}`, {
      path: `${G}/notices/${id}`, id, updateTime: 't0', fields: { kind: 'needed', seen: false, fromUserId, toUserId, productIds },
    });
  w.docs.set(`${G}/products/p3`, { path: `${G}/products/p3`, id: 'p3', fields: { name: 'Tea', planned: true, plannedBy: 'alice' } });
  w.docs.set(`${G}/products/p4`, { path: `${G}/products/p4`, id: 'p4', fields: { name: 'Jam', planned: false } });
  ask('a1', 'alice', 'bob', ['p1']);
  ask('a2', 'alice', 'bob', ['p2', 'p4', 'gone']); // bought, out of the plan, deleted
  ask('a3', 'alice', 'bob', ['p1', 'p3']); // the tea is still to buy
  ask('a4', 'alice', 'carl', ['p1']);
  await processTrip(w.api, w.trip());
  assert.equal(w.log.pushes[0].tag, 'a1');
  assert.equal(w.log.pushes[0].data.clears, 'a2');
  const seen = w.log.commits.flat().filter((o) => o.set?.seen === true).map((o) => o.path.split('/').pop());
  assert.deepEqual(seen, ['a1', 'a2', 'a4']);
});

test('a failed look at the asks does not stop the send', async () => {
  const w = world();
  w.api.openAsks = async () => { throw new Error('down'); };
  assert.deepEqual(await processTrip(w.api, w.trip()), { status: 'sent', pushed: 1 });
  assert.equal(w.log.pushes[0].tag, 't1');
  assert.equal(w.log.pushes[0].data.clears, undefined);
});

// ---- /send authorisation ----

const jwt = (sub) => `h.${btoa(JSON.stringify({ sub })).replace(/=+$/, '')}.s`;
const req = (token, body) =>
  new Request('https://w/send', {
    method: 'POST',
    headers: token ? { authorization: `Bearer ${token}` } : {},
    body: JSON.stringify(body),
  });

test('/send: no token, bad ids, foreign trip, open trip', async () => {
  const w = world();
  const read = async () => w.trip();
  const ok = { groupId: 'g', tripId: 't1' };
  assert.equal((await handleSend(req(null, ok), {}, w.api, read)).status, 401);
  assert.equal((await handleSend(req(jwt('alice'), { groupId: '../x', tripId: 't' }), {}, w.api, read)).status, 400);
  assert.equal((await handleSend(req(jwt('bob'), ok), {}, w.api, read)).status, 403);
  assert.equal((await handleSend(req(jwt('alice'), ok), {}, w.api, async () => null)).status, 403);
  delete w.trip().fields.sentAt;
  assert.equal((await handleSend(req(jwt('alice'), ok), {}, w.api, read)).status, 409);
  w.trip().fields.sentAt = new Date();
  const done = await handleSend(req(jwt('alice'), ok), {}, w.api, read);
  assert.equal(done.status, 200);
  assert.equal((await done.json()).status, 'sent');
});

// ---- ask ----

function askWorld({ askedAgo = 1000, extra = {} } = {}) {
  const w = world();
  const member = w.docs.get(`${G}/members/alice`);
  member.fields = { muted: false, askedAt: new Date(new Date('2026-11-03T12:00:00Z') - askedAgo), ...extra };
  w.docs.get(`${G}/products/p1`).fields.plannedBy = 'alice';
  w.docs.get(`${G}/products/p2`).fields = { name: 'Bread', planned: true, plannedBy: 'bob' };
  return { ...w, member };
}

test('ask: notices and a push for products the caller planned, not of others without words', async () => {
  const w = askWorld();
  const r = await processAsk(w.api, w.member, ['p1', 'p2', 'gone']);
  assert.deepEqual(r, { status: 'sent', pushed: 1 });
  const ops = w.log.commits[0];
  assert.deepEqual(ops[0].set, { told: [`p1:${+w.member.fields.askedAt}`] });
  assert.equal(ops[1].set.kind, 'needed');
  assert.deepEqual(ops[1].set.productIds, ['p1']);
  assert.equal(ops[1].set.toUserId, 'bob');
  assert.equal(ops[1].set.say, 'ask'); // an older app writes no `say`
  assert.equal(ops[1].set.text, undefined);
  assert.equal(w.log.pushes[0].title, 'Alice asks to buy');
  assert.equal(w.log.pushes[0].tag, ops[1].path.split('/').pop());
  assert.equal(w.log.pushes[0].body, 'Milk');
});

test('ask: the words and the amounts are read from the products', async () => {
  const w = askWorld();
  const p1 = w.docs.get(`${G}/products/p1`).fields;
  p1.need = { count: 2, ml: 1500 };
  p1.say = { by: 'alice', kind: 'text', text: 'on the way home', at: new Date() };
  await processAsk(w.api, w.member, ['p1']);
  const notice = w.log.commits[0][1].set;
  assert.equal(notice.kind, 'needed'); // older apps know this kind only
  assert.equal(notice.say, 'text');
  assert.equal(notice.text, 'on the way home');
  assert.equal(w.log.pushes[0].title, 'Alice: on the way home');
  assert.equal(w.log.pushes[0].body, 'Milk x2 1.5 l');
});

test('what one call says: own words only, the most frequent wins, a tie is a request', () => {
  const p = (kind, text, by = 'alice') => ({ fields: { say: { by, kind, text } } });
  assert.deepEqual(commonSay([p('buy'), p('buy'), p('ask')], 'alice'), { kind: 'buy' });
  assert.deepEqual(commonSay([p('sale'), p('sale')], 'alice'), { kind: 'sale' });
  assert.deepEqual(commonSay([p('buy'), p('ask')], 'alice'), { kind: 'ask' });
  assert.deepEqual(commonSay([p('text', 'a'), p('text', 'b')], 'alice'), { kind: 'ask' });
  assert.deepEqual(commonSay([p('buy', undefined, 'bob')], 'alice'), { kind: 'ask' });
  assert.deepEqual(commonSay([p('told')], 'alice'), { kind: 'ask' });
  assert.deepEqual(commonSay([p('text', '  ')], 'alice'), { kind: 'ask' });
  assert.deepEqual(commonSay([{ fields: {} }], 'alice'), { kind: 'ask' });
  assert.equal(commonSay([p('text', 'x'.repeat(200))], 'alice').text.length, 120);
});

test('ask: an old ask and an answered ask send nothing', async () => {
  const old = askWorld({ askedAgo: 5 * 60 * 1000 });
  assert.equal((await processAsk(old.api, old.member, ['p1'])).status, 'stale');
  const done = askWorld();
  done.member.fields.told = [`p1:${+done.member.fields.askedAt}`];
  assert.equal((await processAsk(done.api, done.member, ['p1'])).status, 'already');
  assert.equal(done.log.pushes.length, 0);
});

test('/ask: token, ids and membership are checked', async () => {
  const w = askWorld();
  const read = async () => w.member;
  const ok = { groupId: 'g', productIds: ['p1'] };
  const post = (token, body) => new Request('https://w/ask', { method: 'POST', headers: token ? { authorization: `Bearer ${token}` } : {}, body: JSON.stringify(body) });
  assert.equal((await handleAsk(post(null, ok), {}, w.api, read)).status, 401);
  assert.equal((await handleAsk(post(jwt('alice'), { groupId: 'g', productIds: ['../x'] }), {}, w.api, read)).status, 400);
  assert.equal((await handleAsk(post(jwt('alice'), ok), {}, w.api, async () => null)).status, 403);
  assert.equal((await handleAsk(post(jwt('alice'), ok), {}, w.api, read)).status, 200);
});

test('the push names the amounts: x2, 1.5 kg, both; bare marks and bad values add nothing', () => {
  assert.equal(amountLabel({ at: new Date(), count: 2 }), 'x2');
  assert.equal(amountLabel({ at: new Date(), g: 1500 }), '1.5 kg');
  assert.equal(amountLabel({ at: new Date(), g: 500 }), '500 g');
  assert.equal(amountLabel({ at: new Date(), count: 2, ml: 1500 }), 'x2 1.5 l');
  // money inside the mark never reaches the push text
  assert.equal(amountLabel({ at: new Date(), count: 2, price: { minor: 3290, cur: 'UAH' }, discount: { minor: 1, cur: 'UAH' } }), 'x2');
  assert.equal(amountLabel({ at: new Date(), price: { minor: 3290, cur: 'UAH' } }), '');
  assert.equal(amountLabel({ at: new Date(), ml: 250 }), '250 ml');
  assert.equal(amountLabel(new Date()), '');
  assert.equal(amountLabel(undefined), '');
  assert.equal(amountLabel({ count: 1 }), '');
  assert.equal(amountLabel({ count: 'x', g: -5, ml: 1.5 }), '');
  assert.deepEqual(
    boughtText('Anna', [{ name: 'Milk', amount: 'x2' }, { name: 'Tomatoes', amount: '1.5 kg' }, 'Bread']),
    { title: 'Anna bought', body: 'Milk x2, Tomatoes 1.5 kg, Bread' },
  );
});

test('texts in Ukrainian: words, "and N more", units; unknown language is English', () => {
  assert.deepEqual(boughtText('Anna', ['Milk', 'Bread'], 'uk'), { title: 'Anna: куплено', body: 'Milk, Bread' });
  assert.equal(boughtText('Anna', ['a', 'b', 'c', 'd', 'e'], 'uk').body, 'a, b, c і ще 2');
  assert.equal(saidText('Anna', ['Milk'], 'uk').title, 'Anna просить купити');
  assert.equal(saidText('Anna', ['Milk'], 'uk', { kind: 'buy' }).title, 'Anna купить');
  assert.equal(saidText('Anna', ['Milk'], 'uk', { kind: 'sale' }).title, 'Anna: купіть, якщо є знижка');
  assert.equal(saidText('Anna', ['Milk'], 'en', { kind: 'sale' }).title, 'Anna asks to buy if on sale');
  assert.equal(saidText('Anna', ['Milk'], 'uk', { kind: 'text', text: 'hi' }).title, 'Anna: hi');
  assert.equal(saidText('Anna', ['Milk'], 'en', { kind: 'buy' }).title, 'Anna will buy');
  assert.equal(saidText('Anna', ['a', 'b', 'c', 'd']).body, 'a, b, c and 1 more');
  assert.equal(boughtText('Anna', ['Milk'], 'de').title, 'Anna bought');
  assert.equal(boughtText('Anna', ['Milk'], undefined).title, 'Anna bought');
  assert.equal(amountLabel({ count: 2, g: 1500 }, 'uk'), 'x2 1.5 кг');
  assert.equal(amountLabel({ g: 500 }, 'uk'), '500 г');
  assert.equal(amountLabel({ ml: 250 }, 'uk'), '250 мл');
  assert.equal(amountLabel({ ml: 1500 }, 'uk'), '1.5 л');
  assert.equal(amountLabel({ ml: 1500 }, 'xx'), '1.5 l');
});

test('send: each recipient gets the text in their own language', async () => {
  const w = world();
  w.docs.get('users/bob').fields.lang = 'uk';
  w.docs.get('groups/g/members/carl').fields = { muted: false };
  const r = await processTrip(w.api, w.trip());
  assert.equal(r.pushed, 2);
  const by = Object.fromEntries(w.log.pushes.map((p) => [p.token, p.title]));
  assert.equal(by['token-bob'], 'Alice: куплено');
  assert.equal(by['token-carl'], 'Alice bought');
});

test('ask: each recipient gets the text in their own language', async () => {
  const w = askWorld();
  w.docs.get('users/bob').fields.lang = 'uk';
  const r = await processAsk(w.api, w.member, ['p1']);
  assert.equal(r.pushed, 1);
  assert.equal(w.log.pushes[0].title, 'Alice просить купити');
  assert.equal(w.log.pushes[0].body, 'Milk');
});

// ---- ask: words about any product, told once ----

const NOW = +new Date('2026-11-03T12:00:00Z');
const ago = (ms) => new Date(NOW - ms);

/// `askWorld` whose commits are applied, with the preconditions on `updateTime`.
function liveWorld() {
  const w = askWorld();
  let version = 0;
  w.api.commit = async (ops) => {
    for (const op of ops) {
      if (op.must?.updateTime && w.docs.get(op.path)?.updateTime !== op.must.updateTime) throw new Error('precondition');
    }
    w.log.commits.push(ops);
    for (const op of ops) {
      const old = w.docs.get(op.path);
      const fields = { ...old?.fields, ...op.set };
      for (const f of op.remove ?? []) delete fields[f];
      w.docs.set(op.path, { path: op.path, id: op.path.split('/').pop(), updateTime: `u${(version += 1)}`, fields });
    }
  };
  const fields = (id) => w.docs.get(`${G}/products/${id}`).fields;
  /// What the app commits: the words on each product and the stamp of the member.
  const tell = (ids, kind, msAgo, by = 'alice') => {
    const at = ago(msAgo);
    for (const id of ids) fields(id)[fields(id).plannedBy === by ? 'say' : 'reply'] = { by, kind, at };
    const m = w.docs.get(`${G}/members/${by}`);
    w.docs.set(m.path, { ...m, updateTime: `u${(version += 1)}`, fields: { ...m.fields, askedAt: at } });
  };
  const call = (ids, by = 'alice') => processAsk(w.api, { ...w.docs.get(`${G}/members/${by}`) }, ids);
  const notices = () => [...w.docs.values()].filter((d) => d.path.includes('/notices/'));
  return { ...w, fields, tell, call, notices };
}

test('ask: a word about a product somebody else planned, in en and uk', async () => {
  for (const [lang, title] of [['en', "Alice didn't buy"], ['uk', 'Alice: не куплено']]) {
    const w = liveWorld();
    w.docs.get('users/bob').fields.lang = lang;
    w.tell(['p2'], 'missed', 1000);
    assert.deepEqual(await w.call(['p2']), { status: 'sent', pushed: 1 });
    assert.equal(w.log.pushes[0].title, title);
    assert.equal(w.log.pushes[0].body, 'Bread');
    assert.equal(w.notices()[0].fields.say, 'missed');
  }
});

test('ask: words older than the plan do not count, equal times do', async () => {
  const w = liveWorld();
  w.tell(['p2'], 'missed', 1000);
  w.fields('p2').plannedAt = ago(500);
  assert.deepEqual(await w.call(['p2']), { status: 'stale' });
  w.fields('p2').plannedAt = ago(1000);
  assert.equal((await w.call(['p2'])).status, 'sent');
  const p = { fields: { plannedAt: ago(10), say: { by: 'alice', kind: 'sale', at: ago(20) }, reply: { by: 'alice', kind: 'buy', at: ago(5) } } };
  assert.deepEqual(commonSay([p], 'alice'), { kind: 'buy' });
});

test('"will buy" survives an unrelated purchase, is replaced by "didn\'t buy", and a purchase finds the tag', async () => {
  const w = liveWorld();
  w.fields('p2').plannedAt = ago(60000);
  w.docs.set(`${G}/products/p3`, { path: `${G}/products/p3`, id: 'p3', fields: { name: 'Tea', planned: false, usage: 0 } });
  const buy = async (id, productId) => {
    w.docs.set(`${G}/trips/${id}`, {
      path: `${G}/trips/${id}`, id, updateTime: 't0',
      fields: { userId: 'alice', open: false, sentAt: ago(0), marks: { [productId]: ago(0) } },
    });
    await processTrip(w.api, w.docs.get(`${G}/trips/${id}`));
    return w.log.pushes.at(-1);
  };

  w.tell(['p2'], 'buy', 3000);
  await w.call(['p2']);
  const first = w.notices()[0];
  assert.equal((await buy('t2', 'p3')).tag, 't2');
  assert.equal(first.fields.seen ?? w.docs.get(first.path).fields.seen, false);

  w.tell(['p2'], 'missed', 1000);
  await w.call(['p2']);
  assert.equal(w.log.pushes.at(-1).tag, first.id);
  assert.equal(w.docs.get(first.path).fields.seen, true);
  const second = w.notices().find((n) => n.fields.say === 'missed');
  assert.equal(second.fields.tag, first.id);

  assert.equal((await buy('t3', 'p2')).tag, first.id);
  assert.equal(w.docs.get(second.path).fields.seen, true);
});

test('ask: an ask about two products stays until a new one covers it', async () => {
  const w = liveWorld();
  w.fields('p2').plannedBy = 'alice';
  w.tell(['p1', 'p2'], 'ask', 5000);
  await w.call(['p1', 'p2']);
  const first = w.notices()[0];
  w.tell(['p1'], 'sale', 3000);
  await w.call(['p1']);
  assert.equal(w.docs.get(first.path).fields.seen, false);
  assert.equal(w.log.pushes.at(-1).tag, w.notices()[1].id);

  w.fields('p2').planned = false;
  w.tell(['p1'], 'buy', 1000);
  await w.call(['p1']);
  assert.equal(w.docs.get(first.path).fields.seen, true);
  assert.equal(w.log.pushes.at(-1).tag, first.id);
  assert.equal(w.log.pushes.at(-1).data.clears, w.notices()[1].id);
});

test('ask: two messages committed before the first call are two pushes, a repeat is none', async () => {
  const w = liveWorld();
  w.tell(['p1'], 'sale', 2000);
  w.tell(['p2'], 'missed', 1000);
  assert.deepEqual(await w.call(['p1', 'p2']), { status: 'sent', pushed: 2 });
  assert.deepEqual(w.log.pushes.map((p) => p.body), ['Milk', 'Bread']);
  assert.deepEqual(await w.call(['p1', 'p2']), { status: 'already' });
  assert.deepEqual(await w.call(['p1']), { status: 'already' });
  assert.equal(w.log.pushes.length, 2);
});

test('ask: overlapping calls lose nothing when the words were overwritten', async () => {
  const w = liveWorld();
  w.tell(['p1'], 'sale', 2000);
  w.tell(['p1', 'p2'], 'buy', 1000);
  await w.call(['p1']);
  await w.call(['p1', 'p2']);
  assert.deepEqual(w.log.pushes.map((p) => p.body), ['Milk', 'Bread']);
});

test('ask: an older app without words; old entries are dropped', async () => {
  const w = liveWorld();
  w.docs.get(`${G}/members/alice`).fields.told = [`p9:${NOW - 10 * 60 * 1000}`];
  assert.deepEqual(await w.call(['p1']), { status: 'sent', pushed: 1 });
  assert.equal(w.log.pushes[0].title, 'Alice asks to buy');
  assert.deepEqual(w.docs.get(`${G}/members/alice`).fields.told, [`p1:${NOW - 1000}`]);
});

test('ask: a commit that fails once is retried, and pushes once', async () => {
  const w = liveWorld();
  const commit = w.api.commit;
  let failures = 1;
  w.api.commit = async (ops) => {
    if (failures-- > 0) throw new Error('lost the race');
    return commit(ops);
  };
  w.tell(['p1'], 'ask', 1000);
  assert.deepEqual(await w.call(['p1']), { status: 'sent', pushed: 1 });
  assert.equal(w.log.pushes.length, 1);

  w.api.commit = async () => { throw new Error('down'); };
  w.tell(['p1'], 'buy', 500);
  await assert.rejects(w.call(['p1']));
  assert.equal(w.log.pushes.length, 1);
});

test('send: the reply goes with the words', async () => {
  const w = world();
  const reply = { by: 'alice', kind: 'missed', at: new Date() };
  w.docs.get(`${G}/products/p1`).fields.reply = reply;
  w.docs.get(`${G}/products/p2`).fields.reply = reply;
  await processTrip(w.api, w.trip());
  const ops = w.log.commits[0];
  assert.deepEqual(ops.find((o) => o.path.endsWith('products/p1')).remove, ['plannedBy', 'plannedAt', 'reply']);
  assert.deepEqual(ops.find((o) => o.path.endsWith('products/p2')).remove, ['reply']);
});
