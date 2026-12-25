# Glaze: how SpendWise looks and moves

One material runs through the app: a **glazed ceramic disc**. A day, an entry,
a category and an account are each a disc, always drawn by `paintDisc` in
`lib/widgets/glaze_kit.dart`. Home sees them edge-on, Accounts from above, a
row slightly turned. If a new screen needs a picture, it is made of discs or
it does not have one.

## Rules

- **One answer per screen.** The largest type is the answer; everything else is
  quieter and there because somebody asked for it. If a line restates another,
  delete it.
- **Colour means money.** `keep` stayed, `spend` left, `mine` moved between
  your own accounts, the category ramp names categories. Nothing else is
  coloured. In a list, money going out is plain ink with a minus sign; only
  what arrived is coloured.
- **Two widths of one family.** Glaze Sans Wide (`hero`, `figure`, `amount`) is
  for money only. Glaze Sans carries words. Sentence case everywhere: no
  capitals, no letter-spaced labels, no monospace.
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
  row: the category's glyph in its tone, or the shop's own app icon when the
  phone has it, with the bank's icon small on its corner. A move between two
  accounts is drawn as the two of them. Accounts go by `AccountMark`. No bank's
  or shop's artwork is bundled; it is read from the phone.
- **Days ahead are a tray.** `RenewalTray` is a glazed calendar with a well for
  each day and a company's icon struck on a coin in the well of the day it takes
  its money. Dates still to come are drawn this way and no other.

## Motion

Everything uses `lib/app/motion.dart`: `quick` 160ms, `base` 300ms, `slow`
460ms, one curve. `hero` is Home's form and nothing else.

- A row that opens into a screen uses `growRoute(context, ...)`, from the row's
  own context. A screen reached from a button or a setting uses
  `MaterialPageRoute`; the theme animates it.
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
