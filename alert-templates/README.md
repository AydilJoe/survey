# Alert templates

How Duitful knows what a bank or e-wallet notification says. One small file per app, in plain words, so anyone can add or fix one.

When an alert arrives, Duitful looks for a template of that app that fits the **whole** alert. If one fits, that is the answer. If none does, its general rules try. Nothing is ever added without a tap, and no alert leaves the phone.

## A template

```json
{
  "id": "card",
  "status": "seen",
  "direction": "out",
  "kind": "card",
  "lang": "en",
  "text": "You've just spent {amount} at {party} with your {words} ending {account}. View your receipt now[[.]]",
  "source": { "where": "push alert on the writer's own phone", "seen": "2026-12" },
  "examples": [
    { "text": "You've just spent RM 12.50 at KEDAI CONTOH with your DEBIT CARD ending 1234. View your receipt now.",
      "amount": 12.5, "currency": "MYR", "party": "KEDAI CONTOH" }
  ]
}
```

| Write | For |
| --- | --- |
| `{amount}` | the money that moved, with its currency (`RM 12.50`, `Rp50.000`, `1,250.00 บาท`) |
| `{number}` | the money that moved, when no currency is printed |
| `{party}` | the shop or person |
| `{money}` `{figure}` | any other sum (a balance, a fee), any other number |
| `{account}` `{ref}` `{date}` `{time}` | what they say |
| `{note}` | words the sender typed; never checked for "failed" or "cancelled" |
| `{words}` `{any}` | words that change; `{any}` may run over lines. Use them last |
| `{to\|at}` | one of these |
| `[[ ... ]]` | may be missing |

`title` is only needed when it holds the amount or the shop, or is the only thing that tells money in from money out.

**direction** `out` left the account, `in` came in, `move` between your own accounts (`to_own` a top up arrived here, `from_own` it left for another of yours), `none` not money moving (an ad, a code, a declined or waiting payment, a reminder). A `none` template stops everything else from reading the alert too. `kind` choices are in `lib.mjs`.

**twin** `true`: the bank sends this beside another alert for the same payment. **echo** `true` on a file: a phone wallet that repeats what the bank says. Duitful keeps one.

## Status: say only what you know

- `seen`: this app's own notification, word for word.
- `near`: the same bank's SMS, email or in-app inbox, or a sample nobody confirms as a real alert.
- `guard`: not seen. A lookalike that must never count as money. Always `none`.
- `unproven`: a guess. Kept here, never used by the app.

What nobody has seen yet goes in the file's `missing` list. Never write wording you have not seen and call it `seen`.

## Add or fix one

1. Copy the alert exactly. Then replace every name, account number, reference and amount with made-up ones (ALI BIN ABU, KEDAI CONTOH, 1234). This repository is public.
2. Add the template and at least one example to `<country>/<app>.json`.
3. `node alert-templates/check.mjs my/tng` until it prints no problem.
4. Think of an ad, a scam and a declined payment that start the same way, and add them to `tests/` with `"money": false`.
5. `node alert-templates/build.mjs`, which writes the app's copy.

A new app also needs its Android id in `ALLOWED` in both copies of `DuitfulNotificationListenerService.java`; `node scripts/verify-providers.mjs` tells you.

Everything in `tests/` is made up. LINE carries private chats, so Thai alerts that arrive in LINE have no templates on purpose.
