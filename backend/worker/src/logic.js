// Pure rules of the send: who gets told, what the text says, what the finalize changes.

export const LEASE_MS = 2 * 60 * 1000;

/// Other members who did not mute the group. `members`: [{id, fields: {muted}}].
export function recipientIds(members, senderId) {
  return members.filter((m) => m.id !== senderId && m.fields.muted !== true).map((m) => m.id);
}

const SHOWN = 3;

const cut = (n) => (n.length > 30 ? `${n.slice(0, 29)}…` : n);

/// The language of a push comes from the user's document; anything but 'uk' is English.
export const pushLang = (lang) => (lang === 'uk' ? 'uk' : 'en');

const WORDS = {
  en: { bought: 'Bought', needs: 'Needs', more: (n) => `and ${n} more`, someone: 'Someone', g: 'g', kg: 'kg', ml: 'ml', l: 'l' },
  uk: { bought: 'Купили', needs: 'Треба', more: (n) => `і ще ${n}`, someone: 'Хтось', g: 'г', kg: 'кг', ml: 'мл', l: 'л' },
};

/// The word for "Someone" when the sender has no name.
export const someone = (lang) => WORDS[pushLang(lang)].someone;

const whole = (v) => Number.isInteger(v) && v > 0;
const size = (v, small, big) => (v < 1000 ? `${v} ${small}` : `${v / 1000} ${big}`);

/// "x2 1.5 l" from a mark value: a bare time (no amount) or a map {at, count, g, ml}.
/// Anything that is not a plain whole number is ignored (the rules cannot check it).
export function amountLabel(mark, lang = 'en') {
  const w = WORDS[pushLang(lang)];
  if (mark === null || typeof mark !== 'object' || mark instanceof Date) return '';
  return [
    whole(mark.count) && mark.count > 1 ? `x${mark.count}` : '',
    whole(mark.g) ? size(mark.g, w.g, w.kg) : '',
    whole(mark.ml) ? size(mark.ml, w.ml, w.l) : '',
  ]
    .filter(Boolean)
    .join(' ');
}

/// A name with its amount ("Milk x2"); the name is cut, the amount is short.
const withAmount = (item) =>
  typeof item === 'string' ? cut(item) : `${cut(item.name)}${item.amount ? ` ${item.amount}` : ''}`;

/// The text is built here from the documents; the client only sends ids. Product names are
/// the group's own, cut so one long name cannot fill the screen. Each item is a name or
/// `{name, amount}` (amount from `amountLabel`).
export function boughtText(senderName, productNames, lang = 'en') {
  const w = WORDS[pushLang(lang)];
  const names = productNames.map(withAmount);
  const shown = names.slice(0, SHOWN).join(', ');
  const more = names.length - SHOWN;
  return {
    title: senderName,
    body: more > 0 ? `${w.bought}: ${shown} ${w.more(more)}` : `${w.bought}: ${shown}`,
  };
}

/// What finalizing a closed (or due) trip writes, as ops for `opToWrite`.
///   trip: decoded trip doc ({path, updateTime, fields}); updateTime is the claimed one.
///   products: Map productId -> decoded product doc, only those that exist.
///   recipients: user ids. `noticeId()` makes ids. Returns { ops, productIds }.
export function finalizeOps({ trip, groupPath, products, recipients, now, noticeId }) {
  const productIds = Object.keys(trip.fields.marks ?? {}).filter((id) => products.has(id));
  const ops = [
    {
      path: trip.path,
      set: { open: false },
      serverTime: trip.fields.sentAt ? ['finalizedAt'] : ['sentAt', 'finalizedAt'],
      must: { updateTime: trip.updateTime },
    },
  ];
  for (const id of productIds) {
    const p = products.get(id);
    ops.push({
      path: `${groupPath}/products/${id}`,
      ...(p.fields.planned === true
        ? { set: { planned: false }, remove: ['plannedBy', 'plannedAt', 'need'] }
        : {}),
      increment: { usage: 1 },
      must: { exists: true },
    });
  }
  if (productIds.length > 0) {
    for (const to of recipients) {
      ops.push({
        path: `${groupPath}/notices/${noticeId()}`,
        set: {
          toUserId: to,
          fromUserId: trip.fields.userId,
          productIds,
          sentAt: now,
          kind: 'bought',
          seen: false,
        },
        must: { exists: false },
      });
    }
  }
  return { ops, productIds };
}

/// "Ask": the products the sender planned and nobody has taken yet.
export function neededText(senderName, productNames, lang = 'en') {
  const w = WORDS[pushLang(lang)];
  const names = productNames.map(cut);
  const shown = names.slice(0, SHOWN).join(', ');
  const more = names.length - SHOWN;
  return {
    title: senderName,
    body: more > 0 ? `${w.needs}: ${shown} ${w.more(more)}` : `${w.needs}: ${shown}`,
  };
}

/// Ops of an ask: one notice per recipient, and the member document remembers which
/// `askedAt` was answered (the precondition makes a repeated call a no-op).
export function askOps({ member, groupPath, userId, productIds, recipients, now, noticeId }) {
  const ops = [
    {
      path: member.path,
      set: { askPushedFor: member.fields.askedAt },
      must: { updateTime: member.updateTime },
    },
  ];
  for (const to of recipients) {
    ops.push({
      path: `${groupPath}/notices/${noticeId()}`,
      set: { toUserId: to, fromUserId: userId, productIds, sentAt: now, kind: 'needed', seen: false },
      must: { exists: false },
    });
  }
  return ops;
}
