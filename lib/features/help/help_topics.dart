import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/shape_kit.dart';
import '../onboarding/alert_demo.dart';
import '../shell/spendwise_view_model.dart';
import 'help_figures.dart';
import 'help_kit.dart';

/// One chapter of the manual.
@immutable
class HelpTopic {
  const HelpTopic({
    required this.title,
    required this.summary,
    required this.glyph,
    required this.brief,
    required this.body,
  });

  final String title;
  final String summary;
  final IconData glyph;

  /// The chapter as plain prose, for the copy-a-prompt button.
  ///
  /// Deliberately not generated from the widgets. The screen is for someone
  /// scanning with the app in front of them; this is for a reader with no
  /// screen at all, who needs the sentences the figures replaced.
  final String brief;

  final List<Widget> Function() body;
}

/// One fact as the entry screen lists it.
class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(child: Eyebrow(label)),
        Text(value, style: SpendWiseType.row),
      ],
    ),
  );
}

/// The manual: what comes in, what SpendWise makes of it, what you do about
/// it, and what it will never do.
///
/// Every chapter opens on a figure. People scan help rather than read it, and
/// they arrive mildly annoyed looking for one answer, so the picture carries
/// the chapter and the prose is capped at a couple of sentences beside it.
List<HelpTopic> helpTopics(SpendWiseViewModel viewModel) => [
  HelpTopic(
    title: 'Reading an alert',
    summary: 'What SpendWise takes out of a bank message',
    glyph: Icons.mark_email_read_outlined,
    brief:
        'SpendWise reads the sentence, not just the numbers in it: which way '
        'the money went, who was on the other end, and which of your accounts '
        'it touched. Three shapes cover almost everything a bank or wallet '
        'sends. Money leaving is the commonest and the easiest to misread, '
        'because the amount sits next to the available balance, which is a '
        'much larger number that means something else. Money arriving is read '
        'from the verb (credited, received) rather than a plus sign, since '
        'most alerts have neither. Money moved between your own accounts is '
        'neither earning nor spending, and SpendWise can only recognise it if '
        'it knows what your bank calls you. Promotional messages, prize '
        'draws and one-time codes carry amounts too; those are skipped before '
        'they reach the ledger. Skipped alerts are kept rather than deleted, '
        'and Settings, Reading accuracy lists them under the app that sent '
        'them.',
    body: () => [
      AlertDemo(example: AlertExample.purchase),
      const HelpProse(
        'The amount and the balance sit side by side. Only one of them is '
        'what you spent.',
      ),
      const HelpHeading('Money arriving'),
      AlertDemo(example: AlertExample.received),
      const HelpProse(
        'The direction comes from the verb. Most alerts carry no sign at all.',
      ),
      const HelpHeading('Money that only moved'),
      AlertDemo(example: AlertExample.ownTransfer),
      const HelpProse(
        'Recognising this needs one thing from you: what your bank calls you.',
      ),
      const HelpWhere('Settings · Your name(s)'),
      const HelpHeading('What gets dropped'),
      const HelpContrast(
        leftLabel: 'Ignored',
        left: 'Congratulations! You could win Rs 500,000. Reply WIN to enter.',
        rightLabel: 'Kept',
        right: 'Rs 2,450.00 debited from A/C ****4821 at VALLEY MART.',
      ),
      const HelpProse(
        'What it skipped is kept, listed app by app, so you can check the '
        'claim.',
      ),
      const HelpWhere('Settings · Reading accuracy'),
    ],
  ),

  HelpTopic(
    title: 'Home',
    summary: 'Of what arrived, how much is still yours',
    glyph: Icons.home_outlined,
    brief:
        'Home is the first of the four screens along the bottom: Home, '
        'Ledger, Insights and Accounts, an icon each, with the name of the '
        'one you are on. Tap one, or swipe sideways to go to the one beside '
        'it. The round button beside them '
        'records an entry by hand from any of them. Home answers a single '
        'question: of everything that came in over a stretch of time, how '
        'much is still yours. The large figure is the answer.\n\n'
        'Under it is the money itself, in coins. Everything that came in is '
        'twenty of them, so each coin is a twentieth. The ones still yours '
        'stand on the left and the ones that have gone on the right. Money '
        'lent out, a borrowing handed back or money taken out of the figure '
        'as savings is neither, so it stands in a third place between them, '
        'a little further back. Together the stacks always make what came '
        'in. If more has gone than came in, the left is a hole as deep as '
        'what is owed.\n\n'
        'The row of dots beneath is the days of the period, larger where '
        'money moved and faint where they are still to come. Drag along the '
        'dots, or rest a finger on the coins and then drag, to go back: the coins return to where they '
        'stood that evening and the figures become that evening\'s. Lifting '
        'the finger returns to today. A tap holds one day until it is '
        'tapped again. When a new entry arrives, its coins turn over and '
        'cross; a small expense may be worth less than a coin and move '
        'none. Home opens the way it stood when you last looked, and then '
        'shows what has changed: the coins that went cross over and the '
        'amounts count to where they are now. A new month begins with an '
        'empty table.\n\n'
        'The line at the foot says when an alert from one of your apps last '
        'arrived. Tap it to look through the alerts still on the phone for '
        'any that were missed. A long silence is not a fault. Only when '
        'nothing can be read does it say "Not hearing from your banks", '
        'with the way to put that right beside it.\n\n'
        'Home stops there unless you ask for more: under Appearance the '
        'part that has gone can also be broken down by category, in full or '
        'as the five biggest with the rest grouped into one line, so the '
        'breakdown always adds up.\n\n'
        'Home shows a change over a window, never a balance, so it will not '
        'match Accounts and is not meant to: Accounts also carries '
        'everything from before the window opened.\n\n'
        'With accounts in more than one currency, Home shows one of them at '
        'a time and always opens on your home currency. A strip under the '
        'dots, "Available to spend", has what there is in each, the same '
        'figures as Accounts. Tap one and everything on Home turns to that '
        'currency; the large figure then reads "Left in" the month, because '
        'the strip already says what is available. They are never added '
        'together and nothing is converted. Money you turned from one '
        'currency into another is not spending and did not come in: its '
        'coins stand apart, marked "Exchanged". '
        'Settings, Appearance, All currencies turns the strip off and leaves '
        'the home currency alone. Which one leads is Home currency in '
        'Settings; it changes the order, never an amount.\n\n'
        'A payment made in a currency its account does not keep is in no '
        'figure on Home until you say what it cost. It is counted in "to '
        'review" at the top, which asks for it.\n\n'
        'Which stretch of time is '
        'yours to choose. A calendar month holds nearly nothing on the 1st '
        'and is full after payday; if you are paid on the 3rd, then on the '
        '1st the money you are spending arrived four weeks ago. Options '
        'include the calendar month, rolling 7, 14 or 30 days, and a window '
        'anchored to the day you get paid. Anyone paid every two weeks '
        'should choose the rolling fortnight.\n\n'
        'Savings are two further choices. The first is whether saving '
        'counts: not at all, taken out of the figure, taken out and named '
        'on its own beside what came in and what left, or kept in the '
        'figure and shown as coins of another colour. The second is an extra '
        'line underneath, showing either the total in your savings accounts '
        'or what moved into them over the window. They combine freely. '
        'Every one of these settings shows a live preview of Home itself, '
        'drawn from your own figures.\n\n'
        'When something needs a decision, a small "to review" label appears '
        'on Home and on Ledger. It is gone when nothing does.',
    body: () => [
      const HelpExample(
        framed: false,
        caption:
            'Left, and gone. Drag along the dots to go back through the days.',
        child: MonthDemo(),
      ),
      const HelpProse(
        'Everything that came in is twenty coins. What you lend or put away '
        'stands to one side. Each dot is a day.',
      ),
      const HelpHeading('Which stretch of time'),
      const HelpContrast(
        leftLabel: 'Calendar month',
        left: 'Nearly empty on the 1st, whatever you are living on.',
        rightLabel: 'From payday',
        right: 'Always holds one full cycle of pay.',
      ),
      const HelpHeading('A change, not a balance'),
      const HelpContrast(
        leftLabel: 'Home',
        left: 'What happened inside the time you picked.',
        rightLabel: 'Accounts',
        right: 'What you have now, from before it and all.',
      ),
      const HelpProse('The two are meant to differ.'),
      const HelpHeading('More than one currency'),
      const HelpProse(
        'One at a time, your home currency first. Tap another in the strip '
        'and all of Home turns to it. Nothing is added together or converted.',
      ),
      const HelpWhere('Settings · Home currency'),
      const HelpHeading('Savings'),
      const HelpProse(
        'Leave them out of the figure, name them on their own, or keep them '
        'in and see them as coins of another colour.',
      ),
      const HelpWhere('Settings · Appearance'),
    ],
  ),

  HelpTopic(
    title: 'Review',
    summary: 'One question that settles ten things',
    glyph: Icons.help_center_outlined,
    brief:
        'Review is where SpendWise asks when it is unsure. It is not one of '
        'the four screens along the bottom. A small label such as "2 to '
        'review" appears on Home and on Ledger while something is waiting, '
        'and opens it; when nothing is, the label is gone. Settings also '
        'has a Review row that is always there. The number counts '
        'questions, not alerts.\n\n'
        'It shows one question at a time and says how many remain. If ten '
        'alerts are uncertain for the same reason, that is one question, '
        'not ten. The alert itself is on the screen as it arrived, with the '
        'icon of the app that sent it and the rest of the group under it, '
        'then a plain question such as "Which account is this?", why it is '
        'being asked, and the answers that settle the whole group. '
        'Answering brings the next one. Later sends a question to the back '
        'without answering it. Tapping the alert opens the group.\n\n'
        'Looking closer at a group shows the individual entries, where '
        'swiping right confirms, swiping left deletes, and tapping opens '
        'the entry with the alert it came from, word for word.\n\n'
        'Everything one app failed to deliver is a single question: "Are '
        'these payments?" It always has the same three answers. "Yes, money '
        'out" and "Yes, money in" write them down that way; where an alert '
        'says itself which way it went, the alert wins. It asks which '
        'account only when an alert never said, and if you have none it '
        'offers to add one. "No, ignore both" is for the ones that were '
        'never payments: a promotion, a balance notice, a delivery text. '
        'Where some went out and others came in, "Read them first" shows '
        'every alert with its own Money out and Money in.\n\n'
        'A payment in another currency is a question too: "What did this USD '
        '20 cost?", because the alert does not say what it took from your '
        'account. "Add cost" asks for the amount. "I don\'t know yet" takes '
        'it out of Review for good, and it goes on waiting in Ledger and on '
        'its account.\n\n'
        'Ignoring offers Undo for a few seconds. Nothing is erased either '
        'way: an ignored alert is set aside, not deleted. A single transfer '
        'you say went to someone else becomes an expense, with Undo too.\n\n'
        'What the answer reports is counted, not assumed, as in "2 added to '
        'Everyday". An alert that could not be read even after you said '
        'which way the money went is not lost: it says so, and the question '
        'about it stays.',
    body: () => [
      const HelpProse(
        'One question at a time. Ten alerts uncertain for the same reason are '
        'one question, not ten.',
      ),
      const HelpProse(
        '"To review" appears on Home and Ledger while something is waiting, '
        'and leaves when nothing is.',
      ),
      const HelpWhere('Settings · Review'),
      const HelpHeading('In another currency'),
      const HelpProse(
        'It asks what the payment took from your account. Not sure yet? It '
        'waits, uncounted, in Ledger and on its account.',
      ),
      const HelpHeading('Entry by entry'),
      const HelpExample(
        framed: false,
        caption: 'Right confirms, left deletes. A tap opens the entry.',
        child: SwipeDemo(),
      ),
      const HelpHeading('Alerts it could not read'),
      const HelpStep(
        index: 1,
        title: 'Yes, money out',
        detail: 'Written down as spending. It asks the account if it must.',
      ),
      const HelpStep(
        index: 2,
        title: 'Yes, money in',
        detail: 'Written down as income.',
      ),
      const HelpStep(
        index: 3,
        title: 'No, ignore it',
        detail: 'It was never a payment. Undo waits a few seconds.',
      ),
    ],
  ),

  HelpTopic(
    title: 'Fixing an entry',
    summary: 'Category, direction, account',
    glyph: Icons.edit_outlined,
    brief:
        'Ledger is the register: one list of every entry, newest first, '
        'grouped by day. The month is named at the top. The arrows beside '
        'it step to the month before or after, and tapping the month itself '
        'chooses one, or all of them. Under it are two figures, what came '
        'in and what went out across the entries listed; what you have to '
        'spend is on Home and Accounts. The last two days read Today and '
        'Yesterday. A day with several entries says what went out on it; '
        'money that came in, moves between your own accounts and payments '
        'not counted yet are no part of that. Search looks through names, '
        'accounts and categories, and through amounts once three digits are '
        'typed: "5400" and "5,400" both find 5,400. While searching, a line '
        'over each month says what the matches in it cost. The filter button opens one sheet with every '
        'filter in it, and a filter that is on shows above the list, where '
        'a tap takes it off.\n\n'
        'Tap any line to open the entry. There is no separate form for '
        'editing: each fact on the screen is the control that changes it. '
        'Tap the name, the amount, the kind, the category or the account '
        'and pick or type the right one. An entry you typed by hand has its '
        'date and time to tap as well; one that came from an alert keeps the '
        'date the bank gave it. A change is kept straight away, with '
        'Undo for a few seconds. Banks abbreviate and pad names, so "CAKES '
        'BAKES L" is worth fixing. The category picker has a search box, '
        'and New at its top adds a category of your own, which is listed '
        'first from then on. Dev, Gaming, Gym, Family and Fines are built in; '
        'if you had made one of those yourself, everything in it is still '
        'there. Digital services is for storage, apps, hosting and AI tools. '
        'The kind '
        'is where money read as spending becomes income, or a move between '
        'your own accounts.\n\n'
        'To change only the category, hold a line in Ledger or on an '
        'account\'s page. Four categories open round your finger, the ones '
        'you use most and it is not in yet: slide towards one and let go, and it is filed, with Undo. '
        'Slide back to where you began and nothing changes. Let go without '
        'sliding and a sheet opens instead, with every category. When the '
        'same name has other entries, a switch '
        'there does all of them and the new ones too. "Choose more", in '
        'Ledger, lets you mark several and file them together, and "All" '
        'marks everything the page shows; money in and '
        'money out are chosen apart. A part of a loan and a move between your '
        'accounts have no category to change, and say so.\n\n'
        'A payment in a currency its account does not keep, such as dollars '
        'on a rupee card, reads "Not counted yet". SpendWise has no exchange '
        'rates and will not guess one, so it changes no balance and no total '
        'until you say what it took. "Add cost", beside it in Ledger and on '
        'the entry, asks for that amount and shows what the balance becomes. '
        'If the figure is five times away from last time it asks whether a '
        'zero is missing, and if the account already has an entry for exactly '
        'that amount it asks whether the two are the same payment. After '
        'that the entry counts in the account\'s currency and keeps what was '
        'charged beside it. Tap either to change it. The large figure on an '
        'entry always has its currency before the amount: "−PKR 5,600". '
        'While any wait, the filter sheet has "Not counted yet".\n\n'
        'A move between accounts in two currencies is an Exchange: neither '
        'spending nor income. The entry has what left and what arrived, and '
        'you give the one the alert did not. When entries in several '
        'currencies are listed, a switch under the figures chooses which one '
        'they and the day totals are in, home currency first. It changes '
        'what is added up, never what is listed: an amount in grey is not '
        'part of the figures above.\n\n'
        'An entry SpendWise was unsure of asks "Is this right?" at the top, '
        'under the message it was read from, with the words it used standing '
        'out. Confirm it, or tap whatever is wrong. '
        'It already counts in the month while it waits.\n\n'
        'Filing a person or shop under a category files the next one from '
        'them the same way. The entry has a switch for that, "Always file '
        'this payee here"; turning it off keeps this payment where you put '
        'it and leaves future ones alone. The switch always shows whether '
        'that payee files itself, so it can be turned off later too.\n\n'
        'Further down, the entry shows the alert it came from, word for '
        'word. To go back, use the arrow or pull the page down from its top; '
        'the entry returns to its line in the list. Cash spending leaves no alert at all, '
        'so add it by hand with the round + button, which sits beside the '
        'names along the bottom of every screen. Type the amount and then '
        'the name. After two letters it shows up to two names you used '
        'before, each with the category and account it usually had, and a '
        'tap fills in all three. A name it has not seen gets the category an '
        'alert from there would get. What you chose yourself is never '
        'changed. A transfer needs no name: it is called by its two '
        'accounts.\n\n'
        'A payment message in another app can be sent here instead. Select '
        'it or share it, and choose "Add to SpendWise". The same sheet opens '
        'with the amount, name, account and day that could be read, and says '
        'what the message left out, such as the day. If an entry of the same '
        'amount is there already it says that too. Nothing is saved until '
        'you tap Add.',
    body: () => [
      const HelpProse(
        'Tap an entry, then tap whatever is wrong. There is no form to open '
        'and nothing to save. For the category alone, hold the entry in '
        'Ledger.',
      ),
      const HelpExample(
        caption: 'Each of these is a control on the entry itself.',
        child: Column(
          children: [
            _Fact('Name', 'Valley Mart'),
            _Fact('Kind', 'Expense'),
            _Fact('Category', 'Groceries'),
            _Fact('Account', 'Everyday'),
          ],
        ),
      ),
      const HelpProse(
        'One you typed by hand has its date to tap too. Pull the page down to '
        'put it back in the list.',
      ),
      const HelpProse(
        'New, in the category picker, adds one of your own. Filing '
        'a payee teaches the next one, unless you switch that off.',
      ),
      const HelpHeading('Paid in another currency'),
      const HelpContrast(
        leftLabel: 'Not counted yet',
        left: 'USD 20. In no balance and no total.',
        rightLabel: 'After Add cost',
        right: 'PKR 5,600, with USD 20 kept beside it.',
      ),
      const HelpProse(
        'Give what your bank took, fees and tax too. SpendWise has no '
        'exchange rates and will not guess one.',
      ),
      const HelpHeading('In and out'),
      const HelpProse(
        'The two figures at the top add up the entries below them, in one '
        'currency at a time. An amount in grey is not part of them.',
      ),
      const HelpHeading('Finding one'),
      const HelpProse(
        'Tap the month to choose another, or all of them. Every filter is in '
        'one sheet.',
      ),
      const HelpHeading('Cash'),
      const HelpProse(
        'Cash leaves no alert. Record it with the round + button: the amount, '
        'then the name. A name you used before brings its category and '
        'account with it.',
      ),
      const HelpHeading('A message somewhere else'),
      const HelpProse(
        'Select or share a payment message in any app and choose "Add to '
        'SpendWise". The sheet opens filled in, and nothing is saved until '
        'you tap Add.',
      ),
    ],
  ),

  HelpTopic(
    title: 'Accounts',
    summary: 'Why the last digits matter',
    glyph: Icons.account_balance_wallet_outlined,
    brief:
        'An account is where money sits, and every automatic entry has to '
        'land in one. The last few digits of the account number are how '
        'SpendWise decides which, because banks print them in almost every '
        'message. If you have two accounts at the same bank and have not '
        'entered the digits, their alerts cannot be told apart; this is the '
        'single most useful field on the account form. Marking an account as '
        'Savings takes it out of the available-to-spend figure without hiding '
        'it. Accounts draws every account as a card in a wallet, in its '
        'bank\'s colour, with its name and balance on the edge that shows. '
        'Cash is banknotes at the back; the cards follow, largest balance '
        'first. Savings are in a wallet of their own, under their own '
        'total. Settings, Appearance changes the colour of either wallet. '
        'Tapping the leather closes a wallet, which is what the small arrow '
        'pressed into its snap points out: its cards drop in and '
        'the strap snaps down over them, with no icon, name or balance to be '
        'read. Tapping it again opens it. Each wallet stays as you left it, '
        'and the totals stay on screen either way. "Take cards out", the '
        'button beside the plus, lays every card out whole, opening the '
        'wallets if they are closed, and "Put cards back" returns them. '
        'Resting a finger on the cards and sliding goes '
        'through them, and changes nothing. Tapping a card opens '
        'a page of its own, with what it holds, how this month moved it, its '
        'latest entries, and its settings. Pulling that page down from its '
        'top, or going back, puts the card back in the wallet. The icon on a card is the bank\'s '
        'own app\'s, read from this phone; no bank artwork comes with '
        'SpendWise. Icon, on the account\'s page, picks another installed '
        'app\'s or none, and an account without one goes by its first letter, '
        'or banknotes for Cash. The card takes its colour from the icon. Money '
        'you are holding for somebody else comes off that figure too, with a '
        'line saying so, because a balance is not a permission to spend. An '
        'app that carries several banks, such as your messages app, is never '
        'tied to one account: its alerts are filed by what each one says. '
        'One account you did not add is Cash. When your bank says you '
        'withdrew money, that money did not leave you, it changed pocket, so '
        'it moves into Cash instead of counting as something you spent. It '
        'becomes spending when you say what it bought, because a banknote '
        'changing hands sends no alert to read. Nothing ever takes money out '
        'of Cash on its own. '
        'Every account is kept in one currency: Pakistani rupees, US dollars '
        'or Saudi riyals. That goes for savings and cash as well, and dollars '
        'drawn from a dollar account go into a cash account of their own. '
        'With more than one currency, each has its own total over the wallet, '
        'and tapping one shows only its cards; tap it again, or "Show all", '
        'for the rest. The currency is chosen when an account is added. It '
        'can be put right later from the account\'s settings, and only if '
        'every entry already has an amount in the new one: this renames what '
        'the numbers are, it converts nothing. Otherwise add a second '
        'account. A payment the account cannot count yet, such as dollars on '
        'a rupee card, is listed on its page with "Add cost". '
        'When a '
        'balance drifts from what the bank says, correcting it writes a '
        'Balance adjustment entry for the difference rather than quietly '
        'moving the number, so the ledger still explains itself. '
        'Many alerts state the balance the bank has. While yours agrees, the '
        'account\'s page says "Same as the bank" and when. If two alerts in a '
        'row say it does not, the page names the two entries it went wrong '
        'between and how much is missing, and offers to add it: the sheet '
        'opens filled in and saves nothing until you do. It stays silent '
        'about cards, about alerts with no balance, and when anything else '
        'could be the reason.',
    body: () => [
      HelpExample(
        caption:
            'Two accounts at one bank are told apart only by the digits the '
            'alert quotes.',
        child: const Column(
          children: [
            _Fact('Rs 2,450 at VALLEY MART, ****4821', 'Everyday'),
            _Fact('Rs 20,000 credited, ****9036', 'Savings'),
          ],
        ),
      ),
      const HelpProse(
        'Your messages app carries every bank, plus your dentist. It is never '
        'tied to one account.',
      ),
      const HelpHeading('The wallet'),
      const HelpProse(
        'Every account is a card, largest balance first, with cash at the '
        'back and savings in a wallet of their own. Tap a card for its '
        'page, and pull it down to put it back. Tap the leather to close the '
        'wallet, and again to open it. The '
        'button at the top takes every card out.',
      ),
      const HelpHeading('Currencies'),
      const HelpProse(
        'An account keeps rupees, dollars or riyals, and each has its own '
        'total. Tap a total to see only its cards.',
      ),
      const HelpHeading('Checked against the bank'),
      const HelpProse(
        'When alerts state a balance, the account\'s page says if yours is '
        'the same. If a payment is missing, it says how much and between '
        'which two entries.',
      ),
      const HelpHeading('Icons'),
      const HelpProse(
        'A card wears the icon of its bank\'s app, if this phone has it. To '
        'pick another, open the account and tap Icon.',
      ),
      const HelpWhere('Settings · Notification sources'),
    ],
  ),

  HelpTopic(
    title: 'Lent, borrowed and held',
    summary: 'Money that moved but was never spent',
    glyph: Icons.swap_horiz_rounded,
    brief:
        'A bank alert cannot tell a loan from a purchase. Both read "Rs '
        '20,000 sent". Only you know what it was, so it is marked by hand: '
        'open the entry in Ledger and answer "Whose money was this?" there. There are three answers, and any one entry is offered the two '
        'its direction allows: money that left your account can only have '
        'been lent or held, money that arrived can only have been borrowed or '
        'held, and money moving between your own accounts is none of them. '
        '"I lent it out" is money that left and '
        'is coming back, still yours meanwhile. "I borrowed it" is money that '
        'came in and goes back later, yours to spend until it does. "I am '
        'holding it for someone" is money that landed in your account and was '
        'never yours: somebody parking money with you, or a collection you '
        'are the keeper of. '
        'That third one is not a kind of borrowing, and the difference is the '
        'one that matters: borrowed money is available to spend and held '
        'money never is, so held money comes off the top of Available to '
        'spend and both its legs stay out of Home entirely. Record repayments '
        'or hand-overs in part or in full whenever they happen. One that '
        'arrived as a bank alert is attached to that entry rather than typed '
        'in: open the entry and record it against the loan, or open the loan '
        'and pick the entry, which SpendWise offers when one looks like it. '
        'Attaching it is what stops the same money counting twice, once as '
        'the loan closing and again as a month you earned it in. An entry '
        'that has been attached shows the loan it belongs to: the principal, '
        'how much has come back, how much is still out, and the payments '
        'that brought it, so a loan half home reads differently from one '
        'nobody has paid into. Opened from Accounts, a loan or held money '
        'lists everything that happened on it, the oldest first: the day, '
        'the amount, and the account it went through or that it was cash. '
        'The share button at the top writes the same thing as a message to '
        'the other person, with the dates, the amounts and what is left. It '
        'leaves out your accounts and your note, and it is shown to you '
        'first, to copy or to send with another app. Cash that '
        'never touched a bank has no entry to attach, so it is recorded as '
        'an amount on the loan alone. A loan is settled in the currency it '
        'was made in; one repaid in another asks how much of it that '
        'covered. None of the three '
        'counts as spending, because counting them would say you spent money '
        'that was never yours to spend. Anything filed under the wrong one '
        'can be re-filed later from the same sheet, keeping its amount, date '
        'and counterparty. '
        'Somebody you deal with often can have one running total instead of '
        'many loans. When you mark money as lent or borrowed, the names '
        'already open in that currency are offered; pick one and the amount '
        'joins that person\'s total. Money out adds to what they owe you, '
        'money in takes it down, and past nothing it becomes what you owe '
        'them. A committee is just one more name: pay in every month, '
        'receive it all once, pay the rest, and it ends even, without ever '
        'counting as spending or income. On Home, money that came in on a '
        'loan is still part of "came in", because it did arrive. An entry can '
        'be taken out of a total from its own page, and deleting or '
        'correcting the entry moves the total with it. Loans you already '
        'have stay separate until you open one and choose "Join with '
        'another", which cannot be undone. Held money never joins a total.',
    body: () => [
      HelpExample(
        caption: 'Marked as a loan, it stops counting against your month.',
        child: Column(
          children: [
            RegisterRow(
              name: 'Lent to a friend',
              meta: 'Coming back · not spending',
              amount: '20,000.00',
              amountColor: SpendWiseColors.mine,
              ownTransfer: true,
              mark: CategoryMark('Lent out', tone: SpendWiseColors.mine),
            ),
          ],
        ),
      ),
      const HelpStep(
        index: 1,
        title: 'Open the entry',
        detail: 'Automatic or typed in, either works.',
      ),
      const HelpStep(
        index: 2,
        title: 'Say whose money it was',
        detail: 'Lent out, borrowed, or held for somebody else.',
      ),
      const HelpStep(
        index: 3,
        title: 'Record it moving on',
        detail: 'In part or in full, whenever it happens.',
      ),
      const HelpHeading('What happened, and telling them'),
      const HelpProse(
        'Open a name in Accounts to see each amount and its day. The share '
        'button writes it as a message you can copy or send.',
      ),
      const HelpHeading('One total for each person'),
      const HelpProse(
        'Pick a name that is already open and the amount joins their total. '
        'It can cross nothing and become what you owe, so a committee is just '
        'one more name.',
      ),
      const HelpHeading('Borrowed is not the same as held'),
      const HelpContrast(
        leftLabel: 'Borrowed',
        left: 'It came in and it is yours to spend until you give it back.',
        rightLabel: 'Held',
        right:
            'It came in and it was never yours. It stays out of what you can '
            'spend.',
      ),
    ],
  ),

  HelpTopic(
    title: 'Insights',
    summary: 'Three questions, and which of them you want',
    glyph: Icons.insights_rounded,
    brief:
        'Insights answers three separate questions, and each one can be '
        'turned off. One figure at the top is what was spent over the '
        'period, and it changes to answer whatever you are pointing at.\n\n'
        'Over time draws the days themselves, a column for what left on '
        'each one. Rest a finger on them and drag, or tap one, and the '
        'figure becomes that day\'s; lift, '
        'and it is the whole period again. Longer periods draw weeks, '
        'months or years instead of days.\n\n'
        'Where your money went splits the period by category: as a ranked '
        'list with each share, as a dial, or as a fader per category, each '
        'under the category\'s icon with the ranked list below it. These '
        'are the same figures drawn three ways. Tap a category to focus on '
        'it: the figure and the columns become that category\'s while the '
        'rest stay on screen, dimmed, and from there you can open the '
        'entries behind it or go back to all spending.\n\n'
        'Those entries are gathered by who was paid, the most first. '
        'Somebody paid several times is one line with the count and the sum, '
        'and a tap opens it to each payment. This is the place to put a '
        'category right: hold a line and slide to file all of it somewhere '
        'else, or tap Choose, mark as many names or single payments as you '
        'like, or All of them, and tap File under. It starts with the period Insights is on; "Show '
        'all" brings in every entry the category ever had, and only what is '
        'on the page can be marked. The figure at the top is always the sum '
        'of the lines under it. The message that follows has Undo.\n\n'
        'What changed measures this period against the one before it: in '
        'words beside each category, as a single continuous trace where a '
        'quiet period is nearly a straight line, or as a corridor that only '
        'draws what moved enough to be worth your attention. It is off '
        'until you ask for it.\n\n'
        'The period is yours to choose, by tapping its name at the top: '
        'this week runs Monday to today, this month the 1st to today, and '
        'both are compared against the same number of days in the week or '
        'month before, so early in a month you are not shown a collapse in '
        'spending that is really just a shorter stretch of days. The same '
        'sheet has the months, a year at a time, each measured against the '
        'month before it, and a calendar for any two dates, measured against '
        'as many days just before them. One tap chooses and closes it. The arrows beside the name step to '
        'the month, week or stretch before and after. Dates you picked are '
        'not remembered: Insights opens on your usual period next time. Moves '
        'between your own accounts are left out, and so is money exchanged '
        'from one currency into another. With accounts in several '
        'currencies, a switch under the period chooses which one all of '
        'this is about; it opens on your home currency. If a payment is '
        'waiting for its cost, the foot says what is left out. Every choice shows a live '
        'preview drawn from your own figures, in Settings under Appearance '
        'or at the foot of Insights itself. Under the three is a row that '
        'opens Subscriptions, which can be turned off in the same place.',
    body: () => [
      const HelpProse(
        'Three questions, asked separately. Turn off the ones you do not ask.',
      ),
      const HelpHeading('Over time'),
      const HelpProse(
        'What left, a column a day. Drag along them to read one.',
      ),
      const HelpHeading('Where your money went'),
      const HelpProse(
        'The period by category: ranked, on a dial, or a fader each. Tap one '
        'to focus on it. The rest stay, dimmed, so you can see where it sits.',
      ),
      const HelpHeading('Another month, or any dates'),
      const HelpProse(
        'Tap the name at the top to pick one. The arrows beside it step back '
        'and on.',
      ),
      const HelpHeading('Putting a category right'),
      const HelpProse(
        'With a category in focus, open its entries. They are gathered by who '
        'was paid. Hold a name and slide to file everything paid to it '
        'somewhere else, or tap Choose and mark several, or all.',
      ),
      const HelpHeading('What changed'),
      const HelpProse(
        'This period against the one before, over the same number of days. '
        'Three days are never compared with a whole month. Off until you ask.',
      ),
      const HelpProse(
        'With accounts in several currencies, the switch at the top chooses '
        'which one you are reading.',
      ),
      const HelpWhere('Settings · Appearance · What Insights shows'),
    ],
  ),

  HelpTopic(
    title: 'Subscriptions',
    summary: 'What renews, on which day, and what it comes to',
    glyph: Icons.event_repeat_rounded,
    brief:
        'Subscriptions lists what you pay for again and again, whether it '
        'takes the money or you send it. The way in is its row on Insights. Home also has a line when '
        'something renews within the next seven days, and so does any entry '
        'that is a payment of one.\n\n'
        'Nothing is typed in. SpendWise finds them in the ledger, from '
        'payments to the same name that come a week, a month or a year '
        'apart. When it is not sure, for example after a single payment to a '
        'service that only sells subscriptions, it asks, and you answer Yes '
        'or No. Until you answer, a guess is in no total, and lies on its '
        'likely day in the calendar as a faded icon. Moving to a dearer or '
        'cheaper plan does not start a new one: it stays one subscription, '
        'at the price and the day of its latest payment.\n\n'
        'The large figure is what they cost a month together, at the price '
        'each last took. A yearly one counts as a twelfth of its price and a '
        'weekly one as 52 weeks spread over twelve months. Different '
        'currencies are shown side by side and never added together. One '
        'charged in another currency is known by what it charges: USD 20 a '
        'month stays USD 20, with what it last took from your account under '
        'it. That moves with the bank\'s rate, so it is never called a price '
        'rise; only a change in what is charged is.\n\n'
        'Under it is a calendar of five weeks, starting with this one, with '
        'each subscription as a coin on the day it is expected. Drag across '
        'it, or tap a day, and the figure becomes what renews that day. '
        'These are the days earlier payments point to, not dates from the '
        'company, so one can be a day or two out. One that comes on a different day '
        'each month says "around", with its usual days on its page. '
        'SpendWise cannot see or '
        'cancel the subscription itself.\n\n'
        'A few days after the usual day with no payment, it reads "Expected" '
        'with the date and "not seen". It still counts in the monthly '
        'figure, and "Cancelled it?" beside it is there to say it is over. '
        'Once a whole renewal has been missed it reads "Looks cancelled", '
        'moves to the foot of the list and stops counting by itself.\n\n'
        'Some are taken automatically and some you pay yourself, like a gym '
        'paid by transfer. "Payment" on its page says which: Automatic or '
        'Manual. One whose last payment was a transfer you sent starts as '
        'Manual, and you can change it. A manual one reads "You pay" with the '
        'day, a week, a month or a year after you last paid. The day after '
        'that it reads "Was due" and "not paid yet", there and on Home, until '
        'a payment arrives. SpendWise does not pay anything for you.\n\n'
        '"Tell me on the day", under Manual, is a reminder for that one '
        'payment: a single notification at about 9 in the morning on the day '
        'it is due, and none if SpendWise knows it is paid. It is off until '
        'you switch it on, and it is the only notification SpendWise ever '
        'sends. On a lock screen that hides private content it says only "A '
        'payment is due today". A tap opens the subscription. Android asks '
        'your permission the first time. Changing to Automatic, cancelling '
        'or erasing the ledger ends it. SpendWise learns of a payment when '
        'it is opened, so one paid that morning may still be named.\n\n'
        '"I cancelled this", on the page of any subscription, does the same '
        'at once: it leaves the monthly figure, the calendar and Home, and '
        'stays under Cancelled with everything it was ever paid. SpendWise '
        'only takes your word for it; cancelling is done with the company. '
        'If a payment arrives after that day, SpendWise says so on Home and '
        'at the top of Subscriptions, "charged again", and it counts again. '
        'A payment on the same day is taken as the last one.\n\n'
        'Tap one for its next day, what it has cost so far and costs in a '
        'year, the last change in its price, and every payment, each opening '
        'its entry. "Not a subscription" at the foot takes it off the list, '
        'and the payments stay in the ledger as they were. A payment it '
        'missed can be added from the entry: open it, then the menu at the '
        'top, "This is a subscription". The row on '
        'Insights can be turned off under "Change what Insights shows".',
    body: () => [
      const HelpProse(
        'Found from payments that repeat. When it is not sure, it asks, and '
        'counts nothing until you say yes.',
      ),
      const HelpHeading('The calendar'),
      const HelpProse(
        'A coin on each day something renews. Drag across it, or tap a day, '
        'to read what goes then.',
      ),
      const HelpProse(
        'The days come from earlier payments, so one can be a day or two out.',
      ),
      const HelpProse(
        'One charged in dollars is listed in dollars, with what it last took '
        'from your account under it.',
      ),
      const HelpHeading('Automatic or manual'),
      const HelpProse(
        'One you pay yourself, like a gym, can be set to Manual on its page. '
        'Home then says when it is due, and if it is still not paid.',
      ),
      const HelpProse(
        '"Tell me on the day" adds one notification that morning. It is off '
        'until you switch it on, and SpendWise sends no other.',
      ),
      const HelpHeading('When one does not come'),
      const HelpContrast(
        leftLabel: 'Not seen',
        left: 'A few days past its usual day. It still counts.',
        rightLabel: 'Looks cancelled',
        right: 'A whole renewal missed. It stops counting.',
      ),
      const HelpProse(
        'Cancelled one yourself? Say so on its page. If it charges again, '
        'Home tells you.',
      ),
      const HelpWhere('Insights · Subscriptions'),
    ],
  ),

  HelpTopic(
    title: 'Reports and exports',
    summary: 'Taking your figures out',
    glyph: Icons.picture_as_pdf_outlined,
    brief:
        'A spending report is a PDF of a month, a '
        'quarter or any range you pick, opening with the drawing you read '
        'best (the ribbon, the dial, the desk or the trace), made on '
        'the phone and saved to a file you choose. With accounts in several '
        'currencies, each has its own pages, home currency first, and an '
        'exchange is listed on both sides. An export is the whole '
        'ledger as CSV or JSON, filtered by date, account, kind or category, '
        'optionally including the raw alert behind every entry. Nothing is '
        'uploaded to produce either one, and nothing here is locked in.',
    body: () => [
      const HelpHeading('A PDF you can hand over'),
      const HelpProse(
        'A month, a quarter or any range. It opens with the drawing you '
        'choose, and every entry follows underneath. Each currency has its '
        'own pages. Made on the phone.',
      ),
      const HelpWhere('Settings · Spending report'),
      const HelpHeading('The whole thing, as data'),
      const HelpProse(
        'CSV or JSON, filtered how you like, with the raw alerts if you want '
        'them. Nothing here is locked in.',
      ),
      const HelpWhere('Settings · Export data'),
    ],
  ),

  HelpTopic(
    title: 'Privacy',
    summary: 'Checked, not claimed',
    glyph: Icons.lock_outline_rounded,
    brief:
        'An app that reads your bank messages is asking for real trust, so '
        'the promise is structural rather than a policy. SpendWise has no '
        'internet permission: not disabled, not opted out of, never '
        'requested, so Android will not grant it network access and there is '
        'no server to send anything to. The ledger is encrypted on the phone '
        'with a random key held in Keystore-backed secure storage, and alerts '
        'captured while the app is stopped wait in a queue encrypted under a '
        'separate key the phone will not export. Android backup is switched '
        'off, so nothing syncs; data leaves only when you save a backup or '
        'export it yourself. A backup, under Settings, is everything in one '
        'file locked with a password you choose: entries, accounts, loans, '
        'the alerts behind them and what you taught the app, but not your '
        'PIN. SpendWise never keeps that password, so a forgotten one means '
        'the file cannot be opened by anybody. It comes back only into an '
        'empty SpendWise, from the first screen or Settings, after showing '
        'what is inside; then notification access and your bank apps have to '
        'be switched on again. '
        'A message you send to SpendWise from another app is read as plain '
        'text, behind the app lock, and is not kept. '
        'SpendWise sends no notifications, but for a reminder you switch on '
        'yourself for a payment you make by hand; the permissions to notify '
        'and to start with the phone are for that alone. '
        'The app lock is separate from all of that: because the ledger is '
        'already encrypted, a PIN is about somebody holding your unlocked '
        'phone rather than someone taking the device apart. A forgotten PIN '
        'cannot be recovered, because nothing outside the phone knows it.',
    body: () => [
      HelpExample(
        framed: false,
        caption: 'Read from the installed package, not typed into this page.',
        child: PermissionsFigure(viewModel: viewModel),
      ),
      const HelpProse(
        'Not disabled, not opted out of. Never requested. There is no server '
        'to send anything to.',
      ),
      const HelpStep(
        index: 1,
        title: 'Encrypted on the phone',
        detail:
            'The key is held in Keystore-backed secure storage. Alerts caught '
            'while the app is stopped wait in a queue encrypted under a '
            'separate key that cannot leave the phone.',
      ),
      const HelpStep(
        index: 2,
        title: 'Nothing syncs',
        detail: 'Data leaves only in a file you save yourself.',
      ),
      const HelpStep(
        index: 3,
        title: 'A backup only you can open',
        detail:
            'Everything in one file, locked with your password. Bring it back '
            'on a new phone before anything else is in it. If you forget the '
            'password, nobody can open it.',
      ),
      const HelpStep(
        index: 4,
        title: 'No notifications of its own',
        detail:
            'But for a reminder you switch on yourself, for a payment you '
            'make by hand. The permissions to notify and to start with the '
            'phone are for that alone.',
      ),
      const HelpStep(
        index: 5,
        title: 'A PIN, if you want one',
        detail:
            'For somebody holding your unlocked phone. It cannot be '
            'recovered if forgotten.',
      ),
      const HelpWhere('Settings · Backup'),
      const HelpWhere('Settings · App lock'),
    ],
  ),
];
