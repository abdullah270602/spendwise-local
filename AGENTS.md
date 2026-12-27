# Project rules

Read `PROJECT_STATUS.md` before starting substantial work. It is the durable
handoff for the current shipped version, architecture, verification workflow,
release conventions, and known risks. Update it whenever those facts change.

## Finishing a change

A behaviour change is not finished when the code works. Everything below
describes the app to somebody, and a description that has quietly gone stale
is worse than none — it is the app telling the user something untrue.

Before calling a change done, walk this list and update whatever the change
actually invalidated. Say which ones you checked and which needed nothing;
"I updated the docs" is not a report.

- **The in-app manual** — `lib/features/help/help_topics.dart`. Settings →
  How SpendWise works. Each chapter's `brief` is also the text copied by the
  "copy prompt" button, so a person can ask an AI about the app. That makes a
  stale `brief` doubly wrong: it misleads the reader *and* it is handed to a
  model as fact. If you changed what a screen offers, what an action is
  called, or what a decision means, the chapter that covers it is stale.
- **Onboarding** — `lib/features/onboarding/`. It promises a specific first
  run. Changing account setup, permissions, or the golden path changes what
  it should promise. It is held to a word budget by a test; keep it.
- **The guided tour** — `lib/features/tour/spotlight.dart`. Its stops point at
  real widgets. Moving or renaming a control breaks the stop that names it.
- **`README.md`** — the public description, its screenshots, and
  `assets/screenshots/how-it-reads.svg`. A UI change that alters what a
  screenshot shows means the screenshots are stale, not just the prose.
- **`ARCHITECTURE.md`** — invariants and data flow. Update it when a layer
  boundary, a table, or the path a notification takes changes.
- **`PROJECT_STATUS.md`** — shipped version, verification workflow, release
  conventions, known risks.
- **`SECURITY.md`** — only when the trust boundary or threat model moves.
- **Tests** — a test asserting the old copy or the old contract is not "a
  test to fix"; it is the old contract, and it needs rewriting to state the
  new one deliberately. Never edit an assertion merely to make it pass.
  Widget tests run at whatever size and font scale you give them and no
  other: pin `tester.view.physicalSize` to a real phone (360dp wide) and set
  `platformDispatcher.textScaleFactorTestValue` for anything that lays out
  text. Both blind spots have shipped visible breakage — a header that
  overflowed by 108px, and 43 overflows at twice the default font size.

**Two looks, on purpose.** Settings, Appearance, Export and Notification
sources are drawn with Material `Card` and `ListTile` rows and their leading
and trailing icons. Every other screen follows `DESIGN.md`: open ground, the
glazed disc, no cards, and no icons inside rows but the face of an entry or account. A review will read that as "two design languages
stacked" and want to unify it — one did, and the whole settings family was
redrawn flat. The owner looked at it on the device and asked for the boxy
version back: he prefers it there, and a list of destinations to tap reads
differently from a screen of figures. Do not redraw these four again. The
`↗` and `›` text glyphs that replaced the Material icons went with it; those
rows use real icons.

**Commits.** Do not add a `Co-Authored-By` trailer for Claude or any other
assistant. This is a repository the user publishes as their own work, and the
trailer is noise in a history they read back. Subject and body only.

**Installing on the device.** Build with
`flutter build apk --release --split-per-abi`. A plain `--release` writes only
the universal APK and leaves the previous build's per-ABI files in place, so
`adb install -r .../app-arm64-v8a-release.apk` will happily install a stale
binary and report `Success`. Delete the per-ABI APKs first, then check the
file's mtime is later than the commit before installing, and check the
package's `lastUpdateTime` after. `Success` alone proves nothing about *what*
was installed.

**Release asset names are fixed, and must never carry the version.**
Publish the split-per-ABI APKs as exactly `SpendWise-arm64-v8a.apk` and
`SpendWise-armeabi-v7a.apk`, identical at every release. The reason is that
`README.md` links straight at
`releases/latest/download/SpendWise-arm64-v8a.apk`, and GitHub only serves
that redirect for an asset whose filename is the same in every release. The
name is therefore part of a published contract, not a label: put the version
in it and the redirect 404s, silently breaking every download link ever
shared — including ones in other people's bookmarks and posts, which cannot
be edited afterwards. Releases up to `0.9.25` were named
`SpendWise-0.9.25-arm64-v8a.apk`, which is why no such link worked before
`0.9.35`. The version still lives in the tag, the release title, the notes
and the APK manifest; those are all places a reader looks *after* following
the link, so none of them has to stay still.

**Company logos.** A payment shows its company's icon when three things line
up: a picture in `assets/brands`, the spellings banks use in
`lib/core/brands.dart`, and a test. Nothing is fetched on the phone, which has
no internet permission; a logo exists only once it is built in.

1. *Fetch it.* `python tool/logo.py hbo_max com.wbd.stream`. The second
   argument is the app's id on Google Play, the last part of its Play address.
   Prefer Play: those icons are square, sharp and the one people know from
   their phone. With no app there, pass the company's own website or the
   address of an image on it. Never use a logo gallery or a redrawn copy. The
   tool writes a 144px square WebP, 1 to 4 KB.
2. *Look at it.* Check the printed title is the right company, then open the
   picture. It is cut to a circle and drawn as small as 16dp, so it must be
   readable that small, with nothing important in its corners. Refuse a blurred
   one; a category icon is better than a bad logo.
3. *Name it* in `_brands`, in alphabetical order. Spellings are lower case,
   whole words, matched from the start of the payee; spaces do not matter and
   the longest match wins. Write how a bank prints it (`amzn`), and
   `google ...` too when it can be billed through Google Play.
4. *Beware of names that are also people or words.* Never list one alone:
   write `imtiaz super`, not `imtiaz`. If the company really is billed under a
   bare word, put it in `_alone`, which accepts it only by itself or followed
   by a place.
5. *A subscription* also needs its name in
   `lib/domain/subscriptions/payee_reading.dart`, so its charges are grouped.
6. *Test it* in `test/brands_test.dart`: the spellings that must match and, for
   a risky name, a person who must not. Use invented people only.

Banks and wallets are different: they take the icon of the app installed on the
phone, so they need no picture. The marks belong to their owners;
`PROJECT_STATUS.md` says how to take them all out.

**Screenshots.** Take them from the sandbox install with demo data on
(`local/sandbox-flavour.patch`, a separate application id), never from the
real app — see the device rules below. Frame them with
`scripts/frame.py`-style device framing so they match the existing set. Never
publish a screenshot you have not looked at.

**Demo data** (`seedDemoData` in `lib/data/local_ledger.dart`) is what those
screenshots show, so it is presentation, not test scaffolding. Keep its
balances deliberately unequal: Accounts draws every account to scale, and a
seed with similar balances demonstrates none of that.

## Connected-device data safety

Treat every connected physical Android device as containing irreplaceable real user data.

- Never uninstall SpendWise, run `adb shell pm clear`, clear storage/cache, reset onboarding, erase the ledger, remove secure-storage keys, delete app files, enable demo data, or otherwise wipe/replace device state.
- Never create, edit, delete, import, reconcile, archive, restore, or recategorize real records on a connected device merely to test a feature. Do not toggle the user's notification sources or account assignments for testing.
- Use in-memory databases, synthetic fixtures, widget tests, or a separately identified emulator/test application for any test that mutates data.
- Read-only navigation, screenshots, UI hierarchy inspection, logs, package metadata, and permission inspection are allowed. Stop before any destructive or record-changing confirmation.
- Device upgrades must preserve data: verify analyzer/tests/build first, confirm the target package is `com.spendwise.app`, never downgrade, and install only with `adb install -r`. Do not use uninstall/reinstall as a troubleshooting step.
- Before installing a build that changes persistence, encryption, migrations, or account semantics, add and pass migration/regression coverage proving existing data remains readable and unchanged. If preservation is uncertain, do not install it on the physical device.
- Never copy real financial data, notification contents, database files, keys, screenshots containing sensitive records, or exports outside the device unless the user explicitly requests that exact operation.

When a device-only verification would require changing user data, skip that action and report the limitation instead.
