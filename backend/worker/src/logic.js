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

/// Titles say who did what; the body is the products.
const WORDS = {
  en: {
    bought: (who) => `${who} bought`,
    ask: (who) => `${who} asks to buy`,
    sale: (who) => `${who} asks to buy if on sale`,
    buy: (who) => `${who} will buy`,
    missed: (who) => `${who} didn't buy`,
    more: (n) => `and ${n} more`,
    someone: 'Someone',
    g: 'g', kg: 'kg', ml: 'ml', l: 'l',
  },
  uk: {
    bought: (who) => `${who}: куплено`,
    ask: (who) => `${who} просить купити`,
    sale: (who) => `${who}: купіть, якщо є знижка`,
    buy: (who) => `${who} купить`,
    missed: (who) => `${who}: не куплено`,
    more: (n) => `і ще ${n}`,
    someone: 'Хтось',
    g: 'г', kg: 'кг', ml: 'мл', l: 'л',
  },
};

/// The word for "Someone" when the sender has no name.
export const someone = (lang) => WORDS[pushLang(lang)].someone;

const whole = (v) => Number.isInteger(v) && v > 0;
const size = (v, small, big) => (v < 1000 ? `${v} ${small}` : `${v / 1000} ${big}`);

/// "x2 1.5 l" from a mark value (a bare time, or a map {at, count, g, ml}) or from the
/// `need` of a product ({count, g, ml}).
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

/// The first names with their amounts, then "and N more".
function namesLine(items, w) {
  const shown = items.slice(0, SHOWN).map(withAmount).join(', ');
  const more = items.length - SHOWN;
  return more > 0 ? `${shown} ${w.more(more)}` : shown;
}

/// The text is built here from the documents; the client only sends ids. Product names are
/// the group's own, cut so one long name cannot fill the screen. Each item is a name or
/// `{name, amount}` (amount from `amountLabel`).
export function boughtText(senderName, items, lang = 'en') {
  const w = WORDS[pushLang(lang)];
  return { title: w.bought(senderName), body: namesLine(items, w) };
}

export const SAY_TEXT_MAX = 120;

const ASK = { kind: 'ask' };

/// The words of a member about one product: the newer of `say` (on an own product) and
/// `reply` (on somebody else's). Words older than the plan belong to an earlier wish (an
/// older app leaves them behind) and do not count.
function wordsOf(product, userId) {
  const { say, reply, plannedAt } = product.fields;
  let newest;
  for (const words of [say, reply]) {
    if (words === null || typeof words !== 'object' || words.by !== userId) continue;
    if (plannedAt instanceof Date && words.at < plannedAt) continue;
    if (!newest || words.at > newest.at) newest = words;
  }
  return newest;
}

/// What the caller said about one product. Only the caller's own words count; without them
/// (an older app writes none) it is a plain request.
function saidAbout(product, userId) {
  const say = wordsOf(product, userId);
  if (!say) return ASK;
  if (say.kind === 'buy' || say.kind === 'sale' || say.kind === 'missed') return { kind: say.kind };
  if (say.kind !== 'text' || typeof say.text !== 'string') return ASK;
  const text = say.text.trim().slice(0, SAY_TEXT_MAX);
  return text ? { kind: 'text', text } : ASK;
}

/// One push speaks for all the products of a message. The app says the same about all of
/// them; if they differ, the most frequent kind and phrase wins, and a tie is a request.
export function commonSay(products, userId) {
  const counts = new Map();
  for (const product of products) {
    const say = saidAbout(product, userId);
    const key = JSON.stringify([say.kind, say.text ?? '']);
    counts.set(key, { say, n: (counts.get(key)?.n ?? 0) + 1 });
  }
  const [first, second] = [...counts.values()].sort((a, b) => b.n - a.n);
  return !first || first.n === second?.n ? ASK : first.say;
}

/// The product was put into the plan again after the trip was sent: a new wish, which the
/// late part of the send must not touch.
const plannedSince = (product, sentAt) =>
  sentAt instanceof Date
  && product.fields.planned === true
  && product.fields.plannedAt instanceof Date
  && product.fields.plannedAt > sentAt;

/// A notice and a plan written a moment apart may come from two clocks.
const CLOCK_SLACK_MS = 60 * 1000;

/// The product of an ask is still to buy: it is in the plan, and was there when the ask
/// was sent (a later plan is a new wish), whoever planned it.
const stillOpen = (ask, product) =>
  product?.fields.planned === true
  && !(product.fields.plannedAt > +ask.fields.sentAt + CLOCK_SLACK_MS);

/// Which of the unread asks (`kind` needed) have nothing left to buy: each product was
/// bought in this trip or is not open any more. `products`: Map id -> decoded product doc,
/// only those that exist.
export function settledAsks(asks, boughtIds, products) {
  const bought = new Set(boughtIds);
  const open = (ask, id) => !bought.has(id) && stillOpen(ask, products.get(id));
  return asks.filter((ask) => !(ask.fields.productIds ?? []).some((id) => open(ask, id)));
}

/// The shade tag of the push of a notice: its id, unless it took the place of another.
export const tagOf = (notice) => notice.fields.tag ?? notice.id;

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
    const again = plannedSince(p, trip.fields.sentAt);
    const planned = p.fields.planned === true && !again;
    // A bought product keeps no wish: its amount and what was said about it go, planned
    // or not.
    const remove = again
      ? []
      : [
          ...(planned ? ['plannedBy', 'plannedAt'] : []),
          ...['need', 'say', 'reply'].filter((f) => p.fields[f] !== undefined),
        ];
    ops.push({
      path: `${groupPath}/products/${id}`,
      ...(planned ? { set: { planned: false } } : {}),
      ...(remove.length ? { remove } : {}),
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

/// What the caller tells about the products they need; `say` is from `commonSay`.
export function saidText(senderName, items, lang = 'en', say = ASK) {
  const w = WORDS[pushLang(lang)];
  const title = say.kind === 'text' ? `${senderName}: ${say.text}` : w[say.kind](senderName);
  return { title, body: namesLine(items, w) };
}

/// The products a call may tell about, each with the time of its message: the time of the
/// caller's words, or `askedAt` for an own product without them.
export function askItems(products, userId, askedAt) {
  return products.flatMap((product) => {
    if (product.fields.planned !== true) return [];
    const at = wordsOf(product, userId)?.at;
    if (at instanceof Date) return [{ product, time: +at }];
    return product.fields.plannedBy === userId ? [{ product, time: +askedAt }] : [];
  });
}

/// Ops of an ask: the member document remembers what was told (the precondition lets one
/// of two concurrent calls through), and one notice per message and recipient.
///   messages: [{productIds, say}], oldest first.
///   earlier: the unread asks of the caller; `products`: Map id -> product doc of theirs.
/// A message replaces an earlier ask to the same recipient only when it covers it: each of
/// its products is in the message or is not open any more. Returns { ops, sends, replaced }.
export function askOps({ member, groupPath, userId, told, messages, earlier, products, recipients, now, noticeId }) {
  const ops = [{ path: member.path, set: { told }, must: { updateTime: member.updateTime } }];
  const sends = [];
  const replaced = new Set();
  for (const { productIds, say } of messages) {
    const covered = (ask) =>
      (ask.fields.productIds ?? []).every(
        (id) => productIds.includes(id) || !stillOpen(ask, products.get(id)),
      );
    for (const to of recipients) {
      const old = earlier.filter((a) => a.fields.toUserId === to && !replaced.has(a) && covered(a));
      for (const a of old) replaced.add(a);
      const id = noticeId();
      // The push takes the place of the first replaced one in the shade.
      const [tag = id, ...clears] = [...new Set(old.map(tagOf))];
      ops.push({
        path: `${groupPath}/notices/${id}`,
        set: {
          toUserId: to,
          fromUserId: userId,
          productIds,
          sentAt: now,
          kind: 'needed',
          say: say.kind,
          ...(say.kind === 'text' ? { text: say.text } : {}),
          ...(tag !== id ? { tag } : {}),
          seen: false,
        },
        must: { exists: false },
      });
      sends.push({ to, productIds, say, tag, clears });
    }
  }
  return { ops, sends, replaced: [...replaced] };
}
