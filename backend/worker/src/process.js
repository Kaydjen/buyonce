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
  askOps,
  boughtText,
  commonSay,
  finalizeOps,
  pushLang,
  recipientIds,
  saidText,
  settledAsks,
  someone,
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
      const [replaced, ...rest] = settled.filter((a) => a.fields.toUserId === uid).map((a) => a.id);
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

/// "Ask" of one member. `member` is the caller's member document (read with the caller's
/// token, which proves membership). The client sends ids; each must be a product the
/// caller planned. Exactly one notice set per `askedAt`. What is said about them is read
/// from the products too, never from the request.
export async function processAsk(api, member, productIds) {
  const groupPath = member.path.split('/members/')[0];
  const userId = member.id;
  const askedAt = member.fields.askedAt;
  const now = api.now();
  if (!(askedAt instanceof Date) || now - askedAt > ASK_FRESH_MS) return { status: 'stale' };
  if (member.fields.askPushedFor instanceof Date && +member.fields.askPushedFor === +askedAt) {
    return { status: 'already' };
  }

  const paths = productIds.map((id) => `${groupPath}/products/${id}`);
  const found = await api.getDocs(paths);
  const mine = productIds
    .map((id) => found.get(`${groupPath}/products/${id}`))
    .filter((p) => p && p.fields.planned === true && p.fields.plannedBy === userId);
  const members = await api.listDocs(`${groupPath}/members`);
  const recipients = recipientIds(members, userId);

  const say = commonSay(mine, userId);
  const plan = askOps({
    member, groupPath, userId, productIds: mine.map((p) => p.id), say, recipients, now, noticeId: api.newId,
  });
  await api.commit(plan); // fails when another call answered this ask first
  if (mine.length === 0 || recipients.length === 0) return { status: 'sent', pushed: 0 };

  const profile = (await api.getDocs([`profiles/${userId}`])).get(`profiles/${userId}`);
  const texts = new Map();
  const textFor = (lang) => {
    if (!texts.has(lang)) {
      const items = mine.map((p) => ({ name: p.fields.name ?? '', amount: amountLabel(p.fields.need, lang) }));
      texts.set(lang, saidText(profile?.fields.displayName || someone(lang), items, lang, say));
    }
    return texts.get(lang);
  };
  const users = await api.getDocs(recipients.map((u) => `users/${u}`));
  // A push is tagged with its notice, so that a later purchase can take its place.
  const tags = new Map(plan.filter((op) => op.set.toUserId).map((op) => [op.set.toUserId, op.path.split('/').pop()]));
  let pushed = 0;
  for (const uid of recipients) {
    const user = users.get(`users/${uid}`);
    if (!user?.fields.fcmToken) continue;
    const result = await api
      .push({
        token: user.fields.fcmToken,
        ...textFor(pushLang(user.fields.lang)),
        tag: tags.get(uid),
        data: { kind: 'needed', groupId: groupPath.split('/')[1] },
      })
      .catch(() => 'failed');
    if (result === 'ok') pushed += 1;
    else if (result === 'unregistered') {
      await api.commit([{ path: user.path, remove: ['fcmToken'], must: { updateTime: user.updateTime } }]).catch(() => {});
    }
  }
  return { status: 'sent', pushed };
}
