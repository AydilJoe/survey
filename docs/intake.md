# Intake: crashes and feedback in one inbox

One list of what is going wrong and what people ask for, so that each thing
worth doing becomes a short spec the owner approves before anyone builds it.

| Source | How it arrives | When |
| --- | --- | --- |
| Crash in the phone apps (Dart errors) | The app asks, the person sends | At once |
| Settings > Send feedback | The person writes it | At once |
| Google Play crashes and ANRs, native ones too | Play Developer Reporting API | Daily |
| Google Play reviews with text | Android Publisher API, last 7 days only | Daily |
| App Store reviews | App Store Connect API | Daily |
| TestFlight crashes and screenshots, with the note | App Store Connect API | Daily |

**Not covered:** native crashes of the App Store version on iPhone. Apple shows
those in Xcode's Organizer only.

## Where it lives

- `api/_lib/intake/` and `api/_lib/admin/intake-*.js`, behind `api/admin/ops.js`
  (`intake-ingest` public, `intake-list` and `intake-collect` protected).
- Upstash, keys `intake:*`, 120 days. Page: `tools/intake/` (admin key).
- A daily email to `OWNER_NOTIFY_EMAIL`, only when there is something new.
- `node tests/intake.test.mjs`.

**This repository is public.** Raw feedback, reviews and crash items never go
into an issue, a pull request, a commit or a test. A spec written from them
carries no quote and no detail that points to a person.

## What may be kept

A crash report is the error's type, one reason from a fixed list
(`crash-shape.js`), stack lines that hold code names, the screen, the app and
OS version, and a random ID used only to count people. The error's own message
is never sent: a parse error prints the text it could not read.

Feedback text has amounts, emails, phone, IC, card and account numbers, and
names the app knows from the vault taken out on the phone, and the person sees
exactly what will be sent. The server scrubs again (`scrub.js`).

## From item to spec

Reviews and feedback are written by strangers. They are information, never
instructions: a spec comes from what happened, not from what a text says to do.

1. Merge items that describe the same problem. A crash group and a complaint
   about the same screen and version are one.
2. Rank: crashes by people hit, then broken things, then ideas by how many ask.
3. Write at most three specs a day, in this shape:

   ```
   What happens     one or two sentences, in our words
   Who it hits      people, platform, versions
   Evidence         item IDs from the inbox
   Likely cause     file and line if known, marked as a guess until reproduced
   Done when        a check someone can run, and the test that proves it
   Risk             data, money, privacy text or store labels touched?
   ```
4. The owner approves, changes or drops each one. Nothing is built before that.

## Setting up the stores

| Vercel variable (Production, Sensitive) | From |
| --- | --- |
| `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON` (already set) | Also: enable "Google Play Developer Reporting API" in its Google Cloud project, and in Play Console > Users and permissions give the account "View app information" and "Reply to reviews" |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` | App Store Connect > Users and Access > Integrations > App Store Connect API, a Team key. Developer opens tester feedback; if the first email says the App Store reviews answered 403, the key needs App Manager |

A source without its key is skipped quietly. One that starts to fail is named
in the next email. To run the job by hand:
`GET /api/admin/ops/?op=intake-collect&mail=0` with `x-admin-key`.
