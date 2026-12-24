// The send of one trip, shared by the manual path (/send) and the cron. All I/O goes
// through `api`, so the exactly-once logic is tested with a fake (test/process.test.js).
//
// api.now() -> Date
// api.claim(trip, leaseUntil) -> claimed doc | null   (null: someone else won)
// api.listDocs(collectionPath) -> docs
// api.getDocs(paths) -> Map path -> doc (missing ones absent)
// api.commit(ops) -> void (throws when a precondition fails)
// api.openAsks(groupPath) -> unread notices of kind 'needed'
// api.push({token, title, body, data, tag}) -> 'ok' | 'unregistered'; a push replaces the
//   one with the same tag in the shade of the phone
// api.newId() -> string

import {
  LEASE_MS,
  amountLabel,
  askItems,
  askOps,
  boughtText,
  commonSay,
  finalizeOps,
  pushLang,
  recipientIds,
  saidText,
  settledAsks,
  someone,
  tagOf,
} from './logic.js';

const ID = /^[A-Za-z0-9_-]{1,64}$/;

/// The asks this purchase settles. They are a courtesy: a failure must not stop the send.
async function asksSettledBy(api, groupPath, boughtIds, known) {
  try {
    const asks = await api.openAsks(groupPath);
    const more = [...new Set(asks.flatMap((a) => a.fields.productIds ?? []))]
      .filter((id) => ID.test(id) && !boughtIds.includes(id));
    const found = await api.getDocs(more.map((id) => `${groupPath}/products/${id}`));
    const products = new Map([...known, ...[...found.values()].map((p) => [p.id, p])]);
    return settledAsks(asks, boughtIds, products);
  } catch {
    return [];
  }
}

export async function processTrip(api, tripDoc) {
  const groupPath = tripDoc.path.split('/trips/')[0];

  if (tripDoc.fields.pushedAt) {
    // Done earlier; only the lease is left behind.
    if (tripDoc.fields.autoSendAt) {
      await api.commit([{ path: tripDoc.path, remove: ['autoSendAt'], must: { updateTime: tripDoc.updateTime } }]);
    }
    return { status: 'already' };
  }

  const now = api.now();
  const claimed = await api.claim(tripDoc, new Date(now.getTime() + LEASE_MS));
  if (!claimed) return { status: 'lost' };

  // Keys become document paths: anything that is not a plain id is ignored.
  const marks = Object.keys(claimed.fields.marks ?? {}).filter((id) => ID.test(id));
  const members = await api.listDocs(`${groupPath}/members`);
  const recipients = recipientIds(members, claimed.fields.userId);
  const products = await api.getDocs(marks.map((id) => `${groupPath}/products/${id}`));
  const byId = new Map(marks.filter((id) => products.has(`${groupPath}/products/${id}`)).map((id) => [id, products.get(`${groupPath}/products/${id}`)]));

  let productIds = [...byId.keys()];
  const settled = recipients.length > 0 ? await asksSettledBy(api, groupPath, productIds, byId) : [];
  if (!claimed.fields.finalizedAt) {
    const plan = finalizeOps({ trip: claimed, groupPath, products: byId, recipients, now, noticeId: api.newId });
    await api.commit(plan.ops);
    productIds = plan.productIds;
  }
  if (settled.length > 0) {
    await api
      .commit(settled.map((a) => ({ path: a.path, set: { seen: true }, must: { exists: true } })))
      .catch(() => {});
  }

  let pushed = 0;
  if (productIds.length > 0 && recipients.length > 0) {
    const profile = (await api.getDocs([`profiles/${claimed.fields.userId}`])).get(`profiles/${claimed.fields.userId}`);
    // The text is built per language (at most two variants), each once.
    const texts = new Map();
    const textFor = (lang) => {
      if (!texts.has(lang)) {
        texts.set(
          lang,
          boughtText(
            profile?.fields.displayName || someone(lang),
            productIds.map((id) => ({
              name: byId.get(id).fields.name ?? '',
              amount: amountLabel(claimed.fields.marks?.[id], lang),
            })),
            lang,
          ),
        );
      }
      return texts.get(lang);
    };
    const users = await api.getDocs(recipients.map((u) => `users/${u}`));
    for (const uid of recipients) {
      const user = users.get(`users/${uid}`);
      const token = user?.fields.fcmToken;
      if (!token) continue;
      // The push takes the place of a settled ask; the app removes the other ones.
      const [replaced, ...rest] = [...new Set(settled.filter((a) => a.fields.toUserId === uid).map(tagOf))];
      // One bad token must not stop the others, nor make the trip run again.
      const result = await api
        .push({
          token,
          ...textFor(pushLang(user.fields.lang)),
          tag: replaced ?? tripDoc.id,
          data: {
            kind: 'bought',
            groupId: groupPath.split('/')[1],
            ...(rest.length > 0 ? { clears: rest.join(',') } : {}),
          },
        })
        .catch(() => 'failed');
      if (result === 'ok') pushed += 1;
      else if (result === 'unregistered') {
        // Only if the token is still the one that failed (updateTime precondition).
        await api.commit([{ path: user.path, remove: ['fcmToken'], must: { updateTime: user.updateTime } }]).catch(() => {});
      }
    }
  }

  await api.commit([{ path: tripDoc.path, set: { pushedAt: api.now() }, remove: ['autoSendAt'] }]);
  return { status: 'sent', pushed };
}

export const ASK_FRESH_MS = 2 * 60 * 1000;
const ASK_ATTEMPTS = 4;

/// The unread asks of the caller that a new one may replace, and the products they name.
/// A courtesy: a failure must not stop the message.
async function earlierAsks(api, groupPath, userId, known) {
  try {
    const earlier = (await api.openAsks(groupPath)).filter((a) => a.fields.fromUserId === userId);
    const more = [...new Set(earlier.flatMap((a) => a.fields.productIds ?? []))]
      .filter((id) => ID.test(id) && !known.has(id));
    const found = await api.getDocs(more.map((id) => `${groupPath}/products/${id}`));
    return { earlier, products: new Map([...known, ...[...found.values()].map((p) => [p.id, p])]) };
  } catch {
    return { earlier: [], products: known };
  }
}

/// Reads what a call has to tell now and plans the writes; `{status}` when nothing.
async function planAsk(api, member, productIds, now) {
  const groupPath = member.path.split('/members/')[0];
  const userId = member.id;
  const askedAt = member.fields.askedAt;
  // No time of words is later than `askedAt`: nothing to read for an old one.
  if (!(askedAt instanceof Date) || now - askedAt > ASK_FRESH_MS) return { status: 'stale' };

  const found = await api.getDocs(productIds.map((id) => `${groupPath}/products/${id}`));
  const byId = new Map([...found.values()].map((p) => [p.id, p]));
  const asked = productIds.filter((id) => byId.has(id)).map((id) => byId.get(id));
  const fresh = askItems(asked, userId, askedAt).filter((i) => now - i.time <= ASK_FRESH_MS);
  if (fresh.length === 0) return { status: 'stale' };

  // One entry `id:millis` per told product; old ones can never be fresh again.
  const kept = (member.fields.told ?? []).filter((e) => now - Number(e.split(':')[1]) <= 2 * ASK_FRESH_MS);
  const entry = (i) => `${i.product.id}:${i.time}`;
  const news = fresh.filter((i) => !kept.includes(entry(i)));
  if (news.length === 0) return { status: 'already' };

  const times = [...new Set(news.map((i) => i.time))].sort((a, b) => a - b);
  const messages = times.map((time) => {
    const products = news.filter((i) => i.time === time).map((i) => i.product);
    return { productIds: products.map((p) => p.id), say: commonSay(products, userId) };
  });
  const recipients = recipientIds(await api.listDocs(`${groupPath}/members`), userId);
  const asks = recipients.length > 0
    ? await earlierAsks(api, groupPath, userId, byId)
    : { earlier: [], products: byId };
  const plan = askOps({
    member, groupPath, userId, told: [...kept, ...news.map(entry)], messages, ...asks, recipients, now,
    noticeId: api.newId,
  });
  return { ...plan, byId, recipients };
}

/// "Ask" of one member. `member` is the caller's member document (read with the caller's
/// token, which proves membership). The client sends ids; each must be a product the
/// caller planned or has words about. Each product is told once per time of those words
/// (several times in one call are several messages). What is said is read from the products
/// too, never from the request.
export async function processAsk(api, member, productIds) {
  const groupPath = member.path.split('/members/')[0];
  const userId = member.id;
  const now = api.now();

  let current = member;
  let plan;
  for (let attempt = 1; ; attempt += 1) {
    plan = await planAsk(api, current, productIds, now);
    if (plan.status) return { status: plan.status };
    try {
      await api.commit(plan.ops);
      break;
    } catch (e) {
      // Another call changed the member document first: look again, nothing may be lost.
      if (attempt === ASK_ATTEMPTS) throw e;
    }
    current = (await api.getDocs([member.path])).get(member.path);
    if (!current) return { status: 'stale' };
  }
  const { sends, replaced, byId, recipients } = plan;
  if (replaced.length > 0) {
    await api
      .commit(replaced.map((a) => ({ path: a.path, set: { seen: true }, must: { exists: true } })))
      .catch(() => {});
  }
  if (sends.length === 0) return { status: 'sent', pushed: 0 };

  const profile = (await api.getDocs([`profiles/${userId}`])).get(`profiles/${userId}`);
  const textFor = ({ productIds: ids, say }, lang) => {
    const items = ids.map((id) => {
      const p = byId.get(id);
      return { name: p.fields.name ?? '', amount: amountLabel(p.fields.need, lang) };
    });
    return saidText(profile?.fields.displayName || someone(lang), items, lang, say);
  };
  const users = await api.getDocs(recipients.map((u) => `users/${u}`));
  const gone = new Set();
  let pushed = 0;
  for (const send of sends) {
    const user = users.get(`users/${send.to}`);
    if (!user?.fields.fcmToken || gone.has(send.to)) continue;
    const result = await api
      .push({
        token: user.fields.fcmToken,
        ...textFor(send, pushLang(user.fields.lang)),
        tag: send.tag,
        data: {
          kind: 'needed',
          groupId: groupPath.split('/')[1],
          ...(send.clears.length > 0 ? { clears: send.clears.join(',') } : {}),
        },
      })
      .catch(() => 'failed');
    if (result === 'ok') pushed += 1;
    else if (result === 'unregistered') {
      gone.add(send.to);
      await api.commit([{ path: user.path, remove: ['fcmToken'], must: { updateTime: user.updateTime } }]).catch(() => {});
    }
  }
  return { status: 'sent', pushed };
}
