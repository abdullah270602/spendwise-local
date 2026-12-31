# Glaze: how SpendWise looks and moves

One material runs through the app: a **glazed ceramic disc**. An entry and a
category are each a disc, always drawn by `paintDisc` in
`lib/widgets/glaze_kit.dart`. Home is stacks of coins in the same glaze
(`lib/features/dashboard/coins/`). Accounts is a leather wallet of cards,
because an account already is a card (`lib/features/accounts/wallet/`). The
wallet is cream calfskin and the savings one is dark grey unless their owner
has chosen another leather, and both are closed by a strap. A new screen is made of one of these, or has no picture.

## Rules

- **An empty screen shows the real thing, empty.** Accounts has its wallet open
  with nothing in it, Subscriptions its calendar with no coins. Any other screen
  has its sentence alone.
- **One answer per screen.** The largest type is the answer; everything else is
  quieter and there because somebody asked for it. If a line restates another,
  delete it.
- **Colour means money.** `keep` stayed, `spend` left, `mine` moved between
  your own accounts, the category ramp names categories. Nothing else is
  coloured. In a list, money going out is plain ink with a minus sign; only
  what arrived is coloured. Grey is a figure that is no part of the sums over
  the list: a move, one that is waiting, or one in another currency.
- **Two widths of one family.** Glaze Sans Wide (`hero`, `figure`, `amount`) is
  for money only. Glaze Sans carries words. Sentence case everywhere: no
  capitals, no letter-spaced labels, no monospace. The one exception is what is
  pressed into the wallets' leather, because that is how leather is marked.
- **A screen's name is its biggest title.** A heading inside it is 17.
- **The currency code stands before the amount,** small and grey, everywhere.
- **Space separates, not lines.** No hairlines between rows, no outlined
  boxes. A group that must be told apart is a `Panel`: a fill, no border, no
  shadow. Never a panel inside a panel.
- **Three radii**, in `SpendWiseRadius`: control 14, panel 22, sheet 30. Buttons
  and chips are stadiums.
- **Gutter 24.** A tab leaves `SpendWiseTheme.footer(context)` at its foot so
  the last line clears the floating bar.
- **Icons are for actions** without room for a word, and for the settings
  family, which is a list of destinations. Not for decoration.
- **An entry has a face.** `EntryMarks` puts one at the head of every ledger
  row: the category's glyph in its tone, or the company's own icon when it is
  a known one, with the bank's icon small on its corner. A move between two
  accounts is drawn as the two of them. Accounts go by `AccountMark`: the
  bank's icon, a letter, or banknotes for cash. A bank's icon is read from the
  phone; well-known companies' are bundled in `assets/brands`, matched by
  `lib/core/brands.dart`.
- **The bar is icons, and the open one says its name.** `NavBar` draws its own
  four. Each does what it is a picture of when it is chosen, once.
- **A swipe turns the tab, everywhere.** A picture that is read by dragging
  uses `SteadyTouch`, which lets a swipe go by and takes a finger that has
  landed first. Nothing inside a tab may claim a sideways flick.
- **A question shows its alert.** Review draws the notification as the phone
  did (`AlertCard`) and asks one plain question under it.
- **Days ahead are a tray.** `RenewalTray` is a glazed calendar with a well for
  each day and a company's icon struck on a coin in the well of the day it takes
  its money. Dates still to come are drawn this way and no other.

## Motion

Everything uses `lib/app/motion.dart`: `quick` 160ms, `base` 300ms, `slow`
460ms, one curve. `hero` is Home's form and nothing else.

- A row that opens into a screen uses `growRoute(context, ...)`, from the row's
  own context. A screen reached from a button or a setting uses
  `MaterialPageRoute`; the theme animates it.
- An entry opens out of its row and goes back into it (`openEntry`,
  `entry_flight.dart`): its icon, name and amount are carried, and the page can
  be pulled down into the row. Where the two differ, at large text or from a
  scrolled page, it fades.
- Every sheet rises through `showEntrySheet`.
- Holding a row opens four categories round the finger (`HoldToFile`), in the
  Ledger, on an account and on a category's page alike. Sliding towards one and
  letting go files it; sliding back leaves it. None of the four is the one it is
  in: the next stands there, and the others keep their places. The one let go on is carried into
  the row, and only then is it filed. The fan stands over the hand, and
  turns away from a side or the top only as far as it has to.
- An entry that goes to another category shows it where it stands: the category's
  colour spreads over the row from its face and the words change over (`EntryRow`),
  however it was filed. What is left behind is a small pill with Undo.
- Let go without sliding, the sheet asks instead. What is not always in that sheet stands over the tiles,
  so they are at the same height under the thumb every time.
- While several are being chosen, touching a row marks it, its face turns into a
  tick, and `ChoosingBar` stands in for the tabs. Its All marks what the page
  shows and nothing else.
- A list makes room for up to four rows that come or go in sight. Anything more
  changes at once, and nothing out of sight moves the page.
- Colours change in one movement: a picture of the old screen fades over the new
  one (`OneMovement`).
- A card in the wallet is the exception: it goes to its page itself, on
  `CardFlight`, and is pulled back down into the wallet.
- Values travel (`AnimatedMinor`, `SegmentBar`, `Disc`); lists do not stagger
  in. Something moves because it changed or because it was touched.
- Pressing is answered by `Pressable`. There is no ripple.
- `MediaQuery.disableAnimations` turns all of it off, through `Motion.of`.

## Words

Say what the thing is. No exclamation, no encouragement, no restating the
label underneath it. A button says what happens: "Add account", not "Save".

## Both grounds

Every screen is designed on dark and light, at 360dp wide, and at twice the
default text size. `flutter test tool/shots.dart` draws them all to
`build/shots`; `--plain-name ledger` draws one.
