import '../../core/brands.dart';
import '../../core/money.dart';
import '../../core/money_text.dart';
import '../models/event_candidate.dart';
import '../models/raw_observation.dart';
import '../parsers/pakistan/default_parsers.dart';
import 'parser_definition.dart';

final class NotificationParser {
  const NotificationParser({this.registry, this.currencies = const {'PKR'}});
  final ParserRegistry? registry;

  /// The currencies the owner actually holds.
  ///
  /// Used only to settle a shared marker: "Rs" names four currencies in
  /// general and exactly one for somebody with a single Pakistani account.
  /// A marker that names a currency outright is read whether or not it is
  /// in this set, because a dollar charge on a rupee card is still a real
  /// charge.
  final Set<String> currencies;

  MoneyTextReader get _money => MoneyTextReader(currencies: currencies);

  // Bank SMS nearly always quote the running balance beside the transaction
  // amount ("...debited PKR 80. Avl Bal: PKR 12,345"). Matched against the
  // text *preceding* an amount: a balance label, then anything but a digit,
  // so "Bal: ", "Avbl Bal ", and "new balance is Rs. " all qualify while an
  // earlier, unrelated number cannot be skipped over.
  /// Labels a bank puts in front of a figure that is not the payment.
  ///
  /// Every term here was counted in a corpus of 9,874 real transactional
  /// messages from 25 banks, not guessed. The list used to be `bal` or
  /// `balance` alone, and the single commonest label in that corpus --
  /// "Avlbl Amt", 1,212 occurrences -- contains neither: one bank's
  /// standard message quotes the payment, then "Total Bal", then "Avlbl
  /// Amt", so one of the two balances was always left in and the alert was
  /// thrown out as having two amounts. That single gap accounted for 73%
  /// of everything the parser could not read.
  ///
  /// "Amount" needs the availability word in front of it, because a bare
  /// "amount of Rs.X has been debited" is the payment itself.
  static final RegExp _balanceLabelBefore = RegExp(
    r'(?:\bbal(?:ance)?\b'
    r'|\b(?:avl|avbl|avlbl|aval|avail|available|remaining|closing|opening)\.?\s*(?:amt|amount|lmt|limit)\b'
    r'|\b(?:credit\s+)?(?:lmt|limit)\b'
    // The same word in the languages above, plus a bare "available":
    // one bank writes "Available R4,120.33" with no noun after it, and
    // the list demanded one.
    r'|\b(?:saldo|solde|kontostand|bakiye|available|disponible|'
    r'dispon[i\u00edvel]{5}|guthaben)\b)'
    r'[^0-9]{0,15}$',
    caseSensitive: false,
  );

  /// The balance an alert states, when it states exactly one and says so
  /// plainly.
  ///
  /// Much narrower than [_balanceLabelBefore], which only has to keep a figure
  /// from being taken for the payment. This one is held against the owner's own
  /// figure, so a credit limit, a bare "available" that already counts holds,
  /// and a balance from before the payment are all left unread.
  Money? statedBalance(String text) {
    final said = <Money>{};
    for (final match in _money.findAll(text)) {
      final label = _statedLabel.firstMatch(text.substring(0, match.start));
      if (label == null || _owedAfter.hasMatch(text.substring(match.end))) {
        continue;
      }
      final before = text.substring(0, label.start).split(_clause).last;
      if (!_otherBalance.hasMatch(before)) said.add(match.money);
    }
    return said.length == 1 ? said.first : null;
  }

  static final RegExp _statedLabel = RegExp(
    r'\bbal(?:ance)?\b\.?(?:\s+(?:is|now)){0,2}[\s:=]*$',
    caseSensitive: false,
  );
  static final RegExp _otherBalance = RegExp(
    r'\b(?:opening|previous|prev|old|before|minimum|min|average|avg|'
    r'outstanding|due|loan|financing|reward|bonus|cashback|points?|credit|'
    r'lmt|limit|card|hold|held|blocked|savings?\s+pot)\b',
    caseSensitive: false,
  );

  /// Where one statement ends and the next begins. A full stop inside a
  /// figure, or one that only shortens a word, is not it.
  static final RegExp _clause = RegExp(r'[;,|\r\n]|\.\s+(?=[A-Z])');
  static final RegExp _owedAfter = RegExp(
    r'^\s*(?:-|\(?(?:dr|od|overdrawn|debit)\b)',
    caseSensitive: false,
  );

  /// What the alert says was charged on top of the payment.
  List<Money> statedCharges(String text) => [
    for (final match in _money.findAll(text))
      if (_chargeLabelBefore.hasMatch(text.substring(0, match.start)))
        match.money,
  ];

  /// A charge quoted beside the amount is not the amount. Pakistani transfer
  /// alerts routinely end "... Fee: Rs.15.00", which used to make the alert
  /// ambiguous and drop a real payment on the floor.
  static final RegExp _chargeLabelBefore = RegExp(
    r'\b(?:fee|fees|charges?|cost|service\s+charge|tax|vat|fed|wht|excise|'
    r'stamp\s+duty)\b[^0-9]{0,12}$',
    caseSensitive: false,
  );

  /// A line that begins "Amount" and nothing else.
  ///
  /// Gulf banks do not write sentences. Their alerts are a stack of
  /// key-and-value lines, and one of those keys is the payment outright:
  /// `Amount: 69.99 SAR`, with the exchange rate, the VAT line, the fee and
  /// the total the bank adds them up to on the lines around it. Every one of
  /// those carries a currency marker, so the alert read as having three
  /// amounts and was thrown out as ambiguous.
  ///
  /// Anchored to the start of a line, which is the whole point: `Total due
  /// amount` contains the word and is not the label. It is the sum of the
  /// payment and its fee, and the app already sets fees aside on their own.
  static final RegExp _amountLabelBefore = RegExp(
    r'(?:^|[\r\n])[^\S\r\n]*(?:transaction\s+)?amount\b[^0-9\r\n]{0,4}$',
    caseSensitive: false,
  );

  /// Money leaving an account to become notes in a pocket, rather than to
  /// buy anything.
  ///
  /// Deliberately hard to satisfy. Calling a card payment a withdrawal turns
  /// money that was genuinely spent into money the owner believes is still in
  /// their pocket -- it inflates what the app says is available and hides the
  /// spending underneath. Failing to spot a real withdrawal only leaves the
  /// old behaviour, which is recoverable by hand. So this asks for two
  /// independent signals close together and refuses anything that also smells
  /// of a merchant.
  ///
  /// The signals are structural rather than any one bank's template: banks do
  /// not publish those, and a regex written against a guessed format is a
  /// regex that misfiles real money. Widen it when a real message proves it
  /// too narrow, never in anticipation.
  static bool _looksLikeCash(RawObservation observation) {
    final text = '${observation.title} ${observation.body}'.toLowerCase();
    final withdrawal = RegExp(r'\bwithdraw(?:n|al|als|s)?\b').firstMatch(text);
    if (withdrawal == null) return false;
    // "Cash" or "ATM" has to be near the verb, not merely somewhere in a long
    // message that ends in a marketing line about ATM services.
    final around = text.substring(
      (withdrawal.start - 24).clamp(0, text.length),
      (withdrawal.end + 24).clamp(0, text.length),
    );
    if (!RegExp(r'\b(?:cash|atm)\b').hasMatch(around)) return false;
    // A named merchant, a card terminal or an online purchase means the money
    // bought something, whatever verb the bank chose to describe it with.
    return !RegExp(
      r'\b(?:pos|point\s+of\s+sale|merchant|online|e-?commerce|'
      r'purchase\s+at|paid\s+to)\b',
    ).hasMatch(text);
  }

  static final RegExp _debitWords = RegExp(
    r'\b(?:debit(?:ed)?|paid(?!\s+(?:you|into)\b)|sent(?!\s+you\b)|spent|'
    r'purchase(?:d)?|withdrawn?|withdrawal|'
    // A bank that never says "debited" still says where the money went.
    r'left\s+your\s+(?:a\/?c|acct|account)\b|'
    r'outgoing|'
    r'deducted|charged|transfer(?:red)?\s+to|used\s+(?:at|for|on)|'
    // A telco or a merchant app reports a purchase in service words, never in
    // banking ones: "You subscribed to X for Rs 4,500" is money leaving even
    // though no bank verb appears. Past tense only -- "subscribe to our
    // newsletter" is an invitation, and "subscribe now" is already marketing.
    r'subscribed\s+to|renewed|recharged\s+(?:with|for)|topped\s+up\s+with|'
    // "credited to <someone> from your account" is money leaving. Marking
    // the source side as a debit signal makes such wording read as
    // contradictory, so it goes to review instead of being booked as income.
    // Banks abbreviate, and "frm A/c X to Y" is money leaving just as
    // plainly as "from your account". Without the short form, one
    // bank's entire internet-banking receipt read as having no
    // direction at all.
    r'(?:from|frm)\s+(?:your\s+)?(?:a\/?c|acct|account)\b|'
    // Spanish and Portuguese. No closing word boundary anywhere in this
    // pattern, which is what lets a stem match an inflected form:
    // "compras", "harcamasi". That is the rule in most of these
    // languages and the reason none of them are listed as whole words.
    r'compra|cargo|retiro|adeudo|saque|enviad[oa]|enviaste|pagaste|'
    r'd[e\u00e9]bito|'
    // French.
    r'achat|pr[e\u00e9]l[e\u00e8]vement|retrait|'
    // German.
    r'kartenzahlung|lastschrift|abbuchung|belastung|auszahlung|'
    // Indonesian and Malay.
    r'pembayaran|pembelian|penarikan|transfer\s+keluar|'
    // Turkish, where the case ending carries the direction: -dan and
    // -den mean "from". Both spellings of the dotless i, because a
    // sender may or may not have sent one.
    r'kart[i\u0131]n[i\u0131]zdan|hesab[i\u0131]n[i\u0131]zdan|harcama|'
    // Arabic: purchase, deduction, withdrawal.
    r'\u0634\u0631\u0627\u0621|\u062e\u0635\u0645|\u0633\u062d\u0628)',
    caseSensitive: false,
  );
  // "Credit Card" names the instrument, not the direction. Counting it as
  // money-in filed card purchases as income.
  static final RegExp _creditWords = RegExp(
    // "transferred from" is money arriving only when what follows is a
    // person. "Rs.X transferred from A/c ...1234 to:UPI/567" is money
    // leaving, and reading it both ways at once made one bank's
    // commonest message contradict itself -- 797 alerts in a 25-bank
    // corpus, every one of them a payment the owner had made.
    r'\b(?:credited|received|deposited|refunded|incoming|'
    // The other half of the pair above, and the noun forms that no
    // amount of adding past participles would have covered: an alert
    // reads "a deposit of", never "was deposited".
    r'(?:paid|sent)\s+you\b|paid\s+into\b|deposit\s+of\b|'
    // Spanish and Portuguese. Not a bare "recib" stem: "recibo" is a
    // bill, and it turned every Spanish direct debit into a message
    // that said money left and arrived at once.
    r'abono|recibid[oa]|recibiste|recebeu|recebid[oa]|ingreso|'
    r'dep[o\u00f3]sito|'
    // French. "Recu" alone is a receipt, so it needs its preposition.
    r'virement\s+re[c\u00e7]u|re[c\u00e7]u\s+de|'
    // German.
    r'gutschrift|eingang|eingegangen|einzahlung|'
    // Indonesian and Malay.
    r'transfer\s+masuk|dana\s+masuk|diterima|'
    // Turkish: -a and -e mean "to", the other half of the pair above.
    r'hesab[i\u0131]n[i\u0131]za|kart[i\u0131]n[i\u0131]za|'
    // Arabic: deposit, credit.
    r'\u0625\u064a\u062f\u0627\u0639|\u0625\u0636\u0627\u0641\u0629|'
    r'transfer(?:red)?\s+from(?!\s+(?:your\s+)?(?:a\/?c|acct|account)\b)|'
    // A wallet reports money arriving from a linked bank in its own
    // words: "Rs. 10,000 loaded through Northbank-9001 linked account".
    // Nothing in that sentence is a banking verb, so the alert used to
    // read as having no direction at all and went unparsed. The
    // preposition is what settles it, and why this is not simply the word
    // "loaded": "topped up WITH Rs.500" is money leaving, and stays a
    // debit above.
    r'(?:loaded|funded|top(?:ped)?(?:\s*-?\s*up)?|added)\s+'
    r'(?:through|from|via|using)\b|'
    r'credit(?!\s+card\b))\b',
    caseSensitive: false,
  );
  static final RegExp _referencePattern = RegExp(
    r'\b(?:ref(?:erence)?|txn|transaction|trace|rrn|tid)\s*(?:no\.?|id|#|:|-)?\s*([A-Z0-9-]{4,})',
    caseSensitive: false,
  );
  // Bounded by common trailing markers so a bank's own boilerplate (IBAN,
  // account suffix, reference, timestamp) is never swept into the name.
  // Stops at sentence punctuation even with no space before it, so
  // "at SAMPLE SUPERMARKET. Avbl Bal Rs.9,000" yields the shop and not the
  // balance sentence trailing it.
  // Every word in this list needs a closing boundary. Without one, "as"
  // stopped the name inside "Asad", "in" inside "Inam" and "on" inside
  // "Onaiza": a payee called Jonathan Asad was filed as "Jonathan", and
  // the cut looked exactly like the bank truncating the name.
  //
  // "from" and "with" belong in it too. "debited as FED AMOUNT from your
  // A/C" kept "from your" on the end, and "sent to A PAYEE with easypaisa
  // account" stopped only because "ac" happened to match inside the word
  // "account" -- an accident, not a rule.
  static const _counterpartyStop =
      r'(?=\s*[.,;]|\s*[\r\n]|\s*[*+(]|[ ]{3,}|\d{6,}'
      r'|\s+(?:of|on|in|to|via|as|for|using|by|dated|with|from|frm|'
      r'IBAN|A\/?c|acct|account|Ref|Reference|TID|Trx|Rs|PKR)\b'
      r'|\s+₨|$)';
  static final RegExp _debitCounterpartyPattern = RegExp(
    // The amount may sit between the verb and its preposition: a wallet
    // writes "You sent Rs. 120 to A PAYEE", and asking for the two
    // words adjacent found nobody at all.
    r'\b(?:sent|paid|transfer(?:red)?)\s+'
    r'(?:(?:Rs\.?|PKR|USD|\u20a8)?\s*[\d,]+(?:\.\d{1,2})?\s+)?to\s+'
    r'([A-Za-z][A-Za-z0-9.&\x27\/\s-]{1,60}?)'
    '$_counterpartyStop',
    caseSensitive: false,
  );
  static final RegExp _creditCounterpartyPattern = RegExp(
    r'\b(?:received|transfer(?:red)?)\s+from\s+'
    r'([A-Za-z][A-Za-z0-9.&\x27\/\s-]{1,60}?)'
    '$_counterpartyStop',
    caseSensitive: false,
  );

  /// What a bank calls a payment that went to nobody in particular.
  ///
  /// "PKR 1,100.00 debited as ZONG PREPAID 03001234567 from your A/C" names
  /// no payee and no shop, because there is neither: it is a top-up. The word
  /// after "as" is still the only description of what the money bought, and
  /// without it twenty of this ledger's entries were called after the bank
  /// that sent the alert.
  ///
  /// Note the direction of the trade against [_instrumentTail], which strips
  /// everything after "as" from a name. That is right when "as" trails a
  /// payee already found -- "M.ABID PK68xxx as RAAST payment" -- and this is
  /// the other case, where "as" is the only introduction there is. The two
  /// never collide because this is consulted only when the readers that find
  /// a payee have all come back empty.
  static final RegExp _narratedPattern = RegExp(
    r'\b(?:debited|credited|charged|deducted|received)\s+as\s+'
    r'([A-Za-z][A-Za-z0-9.&\x27\/\s-]{1,60}?)'
    '$_counterpartyStop',
    caseSensitive: false,
  );

  /// "A SENDER sent you PKR 5,000" -- the name leads, with no preposition
  /// anywhere to hang a reader on. Anchored to the start of the sentence so
  /// it cannot pick a name out of the middle of one.
  static final RegExp _senderLeadsPattern = RegExp(
    r'(?:^|[\r\n])[^\S\r\n]*(?:[A-Za-z ]{0,18}?\s)??'
    r'([A-Z][A-Za-z.\x27-]*(?:\s+[A-Z][A-Za-z.\x27-]*){0,3})'
    r'\s+(?:sent|paid)\s+you\b',
  );

  static final RegExp _merchantPattern = RegExp(
    // Through a gateway, the merchant is the right of the star.
    r'\bat(?:\s*:\s*|\s+)(?:'
    '$paymentGatewayPrefix'
    r')?([A-Za-z][A-Za-z0-9.&\x27\/\s-]{1,60}?)'
    // The country, when the terminal's own number runs on after it.
    r'(?:(?=\s+Pakistan\s*\d{5,})|'
    '$_counterpartyStop)',
    caseSensitive: false,
  );
  // Marketing copy reads exactly like a transaction alert -- one amount, one
  // direction word ("PKR 5,000 cashback will be credited"). Deliberately
  // narrow: only phrases that never appear in a real settlement alert, so a
  // genuine transaction is never held back. "available balance" must keep
  // parsing, hence no bare "avail"/"offer".
  /// Phrases that only ever appear in marketing, never in a settlement alert.
  /// A message matching one of these with no settlement verb anywhere in it is
  /// dropped outright rather than queued for review -- a lottery advert is not
  /// a decision anyone should have to make.
  static final RegExp _marketingPattern = RegExp(
    r'\b(?:congratulations|congrats|you\s+(?:have\s+)?won|you\s+could\s+win|'
    r'stand\s+a\s+chance|lucky\s+draw|prize|jackpot|lottery|giveaway|'
    r'limited\s+time|offer\s+valid|hurry|last\s+chance|don\S{0,2}t\s+miss|'
    r'apply\s+now|subscribe\s+now|activate\s+now|buy\s+now|order\s+now|'
    r'refer\s+a\s+friend|referral\s+bonus|download\s+the\s+app|'
    // A prize draw dressed as a spending incentive: "could score a
    // win", "to unlock your card". No settlement verb anywhere in it.
    r'could\s+(?:win|score)|score\s+a\s+win|to\s+unlock|'
    r'chance\s+to\s+win|enter\s+(?:this|the)\s+\w+\s+draw|'
    r'terms\s+and\s+conditions|t&c\s*(?:apply|s)|unsubscribe|'
    r'to\s+opt\s*-?\s*out|dial\s+\*\d|sms\s+\w+\s+to\s+\d{3,})\b',
    caseSensitive: false,
  );

  /// Something actually happened to money. Marketing copy can borrow a verb
  /// ("PKR 5,000 will be credited"), so the future tense is excluded: a real
  /// alert reports a settlement that already occurred.
  static final RegExp _settlementWords = RegExp(
    r'\b(?:debited|credited|withdrawn|deposited|purchased?|'
    // "sent" belongs here and its absence was expensive. A message
    // carrying a link is treated as marketing unless it also reports a
    // settlement, and a wallet's standard receipt -- "Rs.25 sent to X
    // from your a/c. View your past payments at https://..." -- says
    // "sent" and nothing else. Measured on a corpus of 25 banks, that
    // one missing word discarded 201 real payments as advertising.
    r'sent|'
    r'paid|spent|charged|received|transferred|refunded|'
    r'avbl\s*bal|available\s+balance|closing\s+balance)\b',
    caseSensitive: false,
  );

  /// Marketing that borrows a settlement verb in the future tense is still
  /// marketing: "PKR 500 cashback will be credited" has not happened yet.
  static final RegExp _futureSettlement = RegExp(
    r'\b(?:will\s+be|shall\s+be|to\s+be|would\s+be|gets?|get)\s+'
    r'(?:\w+\s+){0,2}(?:credited|debited|refunded|deposited|added)\b',
    caseSensitive: false,
  );

  static final RegExp _promotionalPattern = RegExp(
    r'\b(cashback|discount|voucher|promo(?:tion|tional)?|congratulations|'
    r'prize|lucky draw|limited time|special offer|offer valid|t&c|'
    r'terms and conditions|apply now|activate now|subscribe now|'
    r'refer a friend|referral bonus)\b',
    caseSensitive: false,
  );

  /// A verification code quotes the amount of a purchase that has not gone
  /// through yet; the bank sends the real alert separately. Booking the OTP
  /// would double-count the purchase.
  static final RegExp _oneTimeCodePattern = RegExp(
    r'\b(?:otp|one[\s-]?time\s+(?:password|pin|code)|'
    r'verification\s+code|security\s+code|do\s+not\s+share\s+(?:this|the))'
    r'\b',
    caseSensitive: false,
  );

  /// A payment that did not happen, or has been undone, or is being asked
  /// for.
  ///
  /// None of these are settlements, and all of them carry an amount, a verb
  /// and a payee -- which is everything the parser needs to post one
  /// silently. A declined card reads exactly like a purchase. A reversal
  /// reads as a second debit, so the refund lands as more spending. A
  /// request for money reads as money received that never arrived.
  ///
  /// There are none of these in the ledger this was measured against, which
  /// is the point: the first one will be a wrong entry, and it will be
  /// believed. They go to Review.
  ///
  /// Deliberately not a bare "failed": "You have paid Failed Int.
  /// Transactions Fees of Rs. 333.46" is a real charge, named after the
  /// failures it is charging for.
  static final RegExp _notSettled = RegExp(
    r'\b(?:declined|unsuccessful|rejected|reversed|reversal|'
    r'could\s+not\s+be|was\s+not\s+(?:processed|completed|successful)|'
    r'(?:transaction|payment|transfer)\s+(?:has\s+|was\s+|is\s+)?failed|'
    r'failed\s+(?:due|because)|insufficient\s+(?:balance|funds)|'
    r'(?:payment|money)\s+request|requested\s+(?:Rs|PKR))\b',
    caseSensitive: false,
  );

  /// Roman Urdu is the native register of Pakistani telco and lender adverts,
  /// and never of a bank settlement alert. A link with a call to action is the
  /// same tell in any language.
  static final RegExp _localMarketingPattern = RegExp(
    r'\b(?:karein|kijiye|kariye|karo|kro|hasil|muft|sirf\s+rs|'
    r'recharge\s+me|mila\s+kr|dial\s+kar|ab\s+sirf|bohat\s+kuch)\b'
    r'|https?://',
    caseSensitive: false,
  );

  static bool _isMarketing(String text) {
    final settled = _settlementWords.hasMatch(text);
    if (_localMarketingPattern.hasMatch(text) && !settled) return true;
    if (!_marketingPattern.hasMatch(text)) return false;
    if (_futureSettlement.hasMatch(text)) return true;
    return !settled;
  }

  /// Returns null unless there is exactly one explicit PKR amount and a clear
  /// debit/credit signal. This intentionally prefers review over guessing.
  EventCandidate? parse(RawObservation observation) {
    return parseDetailed(observation).candidate;
  }

  /// Reads [observation] into a candidate transaction.
  ///
  /// [assumeDirection] is the answer to the one question this parser cannot
  /// settle on its own: which way the money went. It is used *only* where the
  /// text gives no usable signal, never to override wording that is clear —
  /// so a person answering "money out" in Review supplies the missing half
  /// and the parser still contributes the amount, the counterparty and the
  /// reference it did manage to read.
  /// Parses, then asks one further question of whatever came back: was this
  /// money leaving to become notes in a pocket?
  ///
  /// Asked here rather than inside each parser because there are several --
  /// a bank-specific definition, the generic fallback -- and a rule that only
  /// some of them apply is a rule that holds for some banks and not others.
  ParserResult parseDetailed(
    RawObservation observation, {
    EntryDirection? assumeDirection,
  }) {
    final result = _parse(observation, assumeDirection: assumeDirection);
    final candidate = result.candidate;
    if (candidate == null ||
        candidate.direction != EntryDirection.debit ||
        candidate.type == CandidateType.cashWithdrawal ||
        !_looksLikeCash(observation)) {
      return result;
    }
    return ParserResult(
      status: result.status,
      parserId: result.parserId,
      parserVersion: result.parserVersion,
      confidence: result.confidence,
      reasons: [
        ...result.reasons,
        'Reads as money withdrawn as cash, not money spent.',
      ],
      candidate: EventCandidate(
        id: candidate.id,
        observation: candidate.observation,
        accountId: candidate.accountId,
        amount: candidate.amount,
        direction: candidate.direction,
        occurredAt: candidate.occurredAt,
        counterparty: candidate.counterparty,
        reference: candidate.reference,
        description: candidate.description,
        confidence: candidate.confidence,
        type: CandidateType.cashWithdrawal,
        parserId: candidate.parserId,
        parserVersion: candidate.parserVersion,
        reasons: candidate.reasons,
      ),
    );
  }

  ParserResult _parse(
    RawObservation observation, {
    EntryDirection? assumeDirection,
  }) {
    if (observation.accountId == null) {
      return const ParserResult(
        status: ParseStatus.invalid,
        parserId: 'none',
        parserVersion: 0,
        confidence: 0,
        reasons: ['No account is mapped to this source.'],
      );
    }
    final text =
        observation.snapshot?.combinedText ??
        '${observation.title ?? ''} ${observation.body}'.trim();

    // Marketing is discarded here rather than queued: it is noise, not a
    // question. A message only survives this gate if it reports a settlement
    // that has already happened.
    if (_isMarketing(text)) {
      return const ParserResult(
        status: ParseStatus.unsupported,
        parserId: 'pk.marketing',
        parserVersion: 1,
        confidence: 0,
        reasons: ['Promotional message, not a transaction.'],
      );
    }

    // Nothing settled here, so there is nothing to post. Review rather
    // than dropped: a declined card and a reversal are both things the owner
    // may want to see, and only they can say whether the money moved.
    if (_notSettled.hasMatch(text)) {
      return const ParserResult(
        status: ParseStatus.ambiguous,
        parserId: 'pk.unsettled',
        parserVersion: 1,
        confidence: 0,
        reasons: [
          'This says the payment did not go through, was reversed, or is '
              'being asked for. Nothing has moved unless you say so.',
        ],
      );
    }

    // An OTP names an amount for a purchase that has not settled. The bank
    // sends the settlement separately, so reading this one too would book the
    // same purchase twice.
    if (_oneTimeCodePattern.hasMatch(text)) {
      return const ParserResult(
        status: ParseStatus.unsupported,
        parserId: 'pk.otp',
        parserVersion: 1,
        confidence: 0,
        reasons: ['A verification code, not a transaction.'],
      );
    }

    final amountMatches = _transactionAmounts(text);
    if (_paymentIsUnread(text, amountMatches)) {
      return const ParserResult(
        status: ParseStatus.ambiguous,
        parserId: 'pk.prescreen',
        parserVersion: 1,
        confidence: 0,
        reasons: [
          'The payment is in a currency SpendWise could not read here. The '
              'other figure is a balance or a fee, not what you paid.',
        ],
      );
    }
    if (amountMatches.isEmpty && _hidesPayment(text)) {
      return const ParserResult(
        status: ParseStatus.ambiguous,
        parserId: 'pk.prescreen',
        parserVersion: 1,
        confidence: 0,
        reasons: [
          'This is a payment in a currency none of your accounts keep, so '
              'SpendWise could not read the amount.',
        ],
      );
    }
    if (amountMatches.length != 1) {
      return ParserResult(
        status: amountMatches.isEmpty
            ? ParseStatus.unsupported
            : ParseStatus.ambiguous,
        parserId: 'pk.prescreen',
        parserVersion: 1,
        confidence: 0,
        reasons: [
          if (amountMatches.isEmpty)
            'No amount was found in this alert.'
          else
            'Found ${amountMatches.length} amounts and could not tell which is the transaction.',
        ],
      );
    }
    final configured = registry ?? ParserRegistry(pakistanParserDefinitions);
    for (final definition in configured.matching(observation)) {
      final result = _applyDefinition(
        definition,
        observation,
        amountMatches.single.money,
      );
      if (result != null) return result;
    }

    final money = amountMatches.single.money;
    if (money.isZero) {
      return const ParserResult(
        status: ParseStatus.invalid,
        parserId: 'pk.generic.fallback',
        parserVersion: 1,
        confidence: 0,
        reasons: ['Invalid or zero amount.'],
      );
    }

    final textDebit = _debitWords.hasMatch(text) || money.isNegative;
    final textCredit =
        _creditWords.hasMatch(text) ||
        // A leading plus is a direction signal in its own right, and in much
        // of the world it is the *only* one: a terse log line says "+1,500
        // RUB" and nothing else. Read from the matched span rather than from
        // a parsed sign, because the sign may sit either side of the marker.
        text
            .substring(amountMatches.single.start, amountMatches.single.end)
            .trimLeft()
            .startsWith('+');
    // A key-and-value alert states what happened on its first line and the
    // particulars underneath, and the two read as contradicting each other:
    // "Incoming International Transfer" over "From Account: **1234" says
    // money arrived and money left at once, so every incoming transfer went
    // to Review. One of those is a headline and the other is a field.
    //
    // Consulted only when the whole text cannot decide, so it can never
    // overturn a read that was already clear -- and a one-line SMS is its own
    // first line, so nothing that parsed before parses differently now.
    final headline = text.split(RegExp(r'[\r\n]')).first;
    final headDebit = _debitWords.hasMatch(headline);
    final headCredit = _creditWords.hasMatch(headline);
    final byHeadline = textDebit == textCredit && headDebit != headCredit;
    final hasDebit = byHeadline ? headDebit : textDebit;
    final hasCredit = byHeadline ? headCredit : textCredit;
    if (hasDebit == hasCredit && assumeDirection == null) {
      return ParserResult(
        status: ParseStatus.ambiguous,
        parserId: 'pk.generic.fallback',
        parserVersion: 1,
        confidence: 0.3,
        // Which of the two it is matters to the person answering: a word we
        // do not know is a gap the app should close, while two words that
        // disagree is a message only they can settle.
        reasons: [
          hasDebit
              ? 'This says money left and arrived at once.'
              : 'Nothing here says which way the money went.',
        ],
      );
    }
    final direction = assumeDirection != null && hasDebit == hasCredit
        ? assumeDirection
        : (hasDebit ? EntryDirection.debit : EntryDirection.credit);
    final reference = _referencePattern
        .firstMatch(text)
        ?.group(1)
        ?.toUpperCase();
    final counterparty = _counterparty(text, direction);

    // Exactly one explicit amount plus exactly one direction signal, against a
    // known account, is a deterministic read -- strong enough to post without
    // asking. Corroborating detail lifts it further; marketing copy keeps the
    // old review-first confidence so it can never post unseen.
    final promotional = _promotionalPattern.hasMatch(text);
    final confidence = promotional
        ? 0.75
        : 0.8 +
              (reference != null ? 0.05 : 0.0) +
              (counterparty != null ? 0.05 : 0.0);

    final candidate = EventCandidate(
      id: 'candidate:${observation.id}',
      observation: observation,
      accountId: observation.accountId!,
      amount: money.absolute,
      direction: direction,
      occurredAt: observation.observedAt,
      reference: reference,
      counterparty: counterparty,
      description: _describe(observation.title, counterparty),
      type: direction == EntryDirection.debit
          ? CandidateType.purchase
          : CandidateType.income,
      parserId: 'pk.generic.fallback',
      parserVersion: 1,
      confidence: confidence,
      reasons: [
        'One amount and one direction signal matched.',
        if (promotional) 'Text reads as promotional; confirm before posting.',
      ],
    );
    return ParserResult(
      status: ParseStatus.parsed,
      parserId: candidate.parserId,
      parserVersion: candidate.parserVersion,
      confidence: candidate.confidence,
      reasons: candidate.reasons,
      candidate: candidate,
    );
  }

  /// Best-effort only: a bounded "sent/paid/transferred to X", "received/
  /// transferred from X", or "at X" match. Returns null rather than risk a
  /// wrong name — an unset counterparty is a lesser harm than a mislabeled
  /// one.
  /// What to call this transaction in the ledger.
  ///
  /// The notification title is often just the SMS short code the bank sends
  /// from ("8558"), which tells the reader nothing. The merchant or
  /// counterparty is the useful name, so it wins; a title is used only when
  /// it actually contains words.
  /// A beneficiary arrives as "M SAMPLE PAYEE UBL-xxx9002": the person, then
  /// their bank and masked account. The masked part has to stay on the
  /// candidate -- it is how a move between two accounts the user owns is
  /// recognised -- but it has no business being the transaction's name.
  static final RegExp _beneficiaryTag = RegExp(
    r'\s+[A-Za-z][A-Za-z]*(?:-[A-Za-z]+)*-x{2,}[A-Za-z0-9]*\s*$',
    caseSensitive: false,
  );

  /// A Pakistani IBAN as an alert actually prints it, whole or masked.
  ///
  /// RAAST alerts name the beneficiary by this and nothing else, so the
  /// readable part is the bank and the last four digits. Banks mask the
  /// account in at least four ways -- `xxxx1234`, `****4433`, a run of
  /// bullets, or by truncating the whole thing to `PK68MFB` -- and a pattern
  /// that read only the unmasked form left every other one sitting in the
  /// entry's name, where a person saw "S.Karim PK68MFB as RAAST payment"
  /// instead of who they paid.
  static final RegExp _ibanToken = RegExp(
    r'(?<![A-Za-z0-9])PK\d{2}[A-Za-z0-9*x\u2022]{2,26}',
    caseSensitive: false,
  );

  static final RegExp _ibanBankCode = RegExp(r'^[A-Za-z]{4}');
  static final RegExp _ibanTailDigits = RegExp(r'\d+$');

  /// Narration a bank adds after the name: "as RAAST payment", "via Raast ID
  /// 0300...", "through IBFT". It describes the instrument, not the payee.
  ///
  /// The generic reader has always stopped at these words -- they are in its
  /// stop list. Only the shaped rules carried them into the name, because
  /// those capture whatever runs between two anchors ("sent to" and "from
  /// your A/C") and the narration sits inside that run.
  static final RegExp _instrumentTail = RegExp(
    r'\s+(?:as|via|through|using)\s+.*$',
    caseSensitive: false,
    dotAll: true,
  );

  static String? _withoutNarration(String? value) {
    final name = value?.replaceFirst(_instrumentTail, '').trim();
    return name == null || name.isEmpty ? null : name;
  }

  /// Whether a notification's title is the app talking rather than naming
  /// anybody.
  ///
  /// A bank titles its alerts with its own name, which is a reasonable thing
  /// to call an entry when nothing better is known. A wallet titles them with
  /// copy -- "Off it goes", "Cha-Ching!", "Card in action", "Money sent" --
  /// and using that as the name filled a real ledger with entries called
  /// "Money sent", three in a row, telling the owner nothing about where the
  /// money went.
  ///
  /// Detected by what slogans carry and names do not: a pictograph or an
  /// exclamation mark. Checked by code point rather than by regex so that
  /// Arabic, Urdu and CJK names -- which are names -- are untouched, and so
  /// that no escape has to survive being written into this file.
  static bool _isSlogan(String heading) {
    if (heading.contains('!')) return true;
    for (final rune in heading.runes) {
      final pictographic =
          (rune >= 0x2190 && rune <= 0x2BFF) ||
          (rune >= 0x1F000 && rune <= 0x1FAFF) ||
          rune == 0xFE0F;
      if (pictographic) return true;
    }
    return false;
  }

  static String? _describe(String? title, String? counterparty) {
    final name = _displayName(counterparty);
    if (name != null && name.isNotEmpty) return name;
    final heading = title?.trim();
    if (heading == null || heading.isEmpty) return null;
    // Nothing is better than something wrong here: the ledger already falls
    // back to "Payment" or "Money received", which at least does not pretend
    // to name a party.
    if (_isSlogan(heading)) return null;
    return _hasWords(heading) ? heading : null;
  }

  /// Whether a title contains a word, in any script.
  ///
  /// The point of the check is to reject a title that is only a sender's
  /// short code -- "18258" tells a reader nothing. It used to ask for two
  /// Latin letters, which also rejected every bank that titles its alerts in
  /// Arabic, Urdu, Hindi or Chinese, and named those entries "Payment"
  /// instead. Written over code points rather than as a character class so
  /// it holds for scripts nobody thought to list.
  static bool _hasWords(String heading) {
    var run = 0;
    for (final rune in heading.runes) {
      final separator =
          rune <= 0x2F ||
          (rune >= 0x30 && rune <= 0x40) ||
          (rune >= 0x5B && rune <= 0x60) ||
          (rune >= 0x7B && rune <= 0x7E);
      if (separator) {
        run = 0;
        continue;
      }
      run++;
      if (run >= 2) return true;
    }
    return false;
  }

  /// The counterparty as stored keeps every identifier, because that is what
  /// recognises a move between two accounts the user owns. This is the same
  /// counterparty with the machine-readable parts folded down to something a
  /// person would write on a receipt.
  /// The readable name for a payee, from whatever the alert called them.
  ///
  /// Public because names written into the ledger before this read correctly
  /// are still in it, and a locked entry -- one the owner has confirmed or
  /// filed -- is never rebuilt by reconcile. Repairing those rows needs the
  /// same answer this gives a fresh one.
  static String? readableName(String? counterparty) =>
      _displayName(_withoutNarration(counterparty));

  /// Where a payee's name stops and the bank's filing begins.
  ///
  /// The stop list on the readers cannot do this job, because the rules that
  /// find most payees do not use it: a shaped rule captures whatever runs
  /// between two anchors, and "sent to ABDULLAH* MEEZAN BANK LIMITED from
  /// your A/C" hands over all five words. So the cut happens here instead,
  /// on the one path every reader shares.
  ///
  /// Each separator is punctuation the bank uses as a column, never
  /// something inside a name, which is why they hold across banks that share
  /// no wording:
  ///
  /// - `*` — Raast prints "PAYEE* THEIR BANK", cards print
  ///   "PROCESSOR*DESCRIPTOR". Taking the left is right for the first and
  ///   defensible for the second: "Openai *Chatgpt Subscr" is Openai.
  /// - `(` — a bank tag opening: "A PLUS PHARMACY (MBL AC".
  /// - three spaces — a fixed-width column: "CAKES AND BAKES        LHR CITY".
  /// - six digits — a phone number or a descriptor's numeric tail.
  ///
  /// Then a trailing preposition, because cutting mid-clause leaves one
  /// behind: "A SAMPLE PAYEE in *******0000" cuts to "A SAMPLE PAYEE in".
  static final RegExp _nameEnd = RegExp(r'[*(]|[ ]{3,}|\d{6,}');

  /// Deliberately only prepositions, and deliberately not "and".
  ///
  /// "ASLAM CASH AND CARRY" reaches the ledger truncated by the bank to
  /// "ASLAM CASH AND", and stripping the conjunction turned a name that was
  /// merely cut short into one that was wrong. A preposition left dangling by
  /// the cut above is a different thing: it was introducing the clause the
  /// cut removed.
  static final RegExp _danglingWord = RegExp(
    r'[\s,-]+(?:in|at|on|of|to|from|via|by|for)$',
    caseSensitive: false,
  );

  /// Some banks print the beneficiary twice: "Jingle Pay Limited Jingle Pay
  /// Limited ALLIED-xxxBANK". Not a general de-duplicator -- it collapses
  /// only an exact repeat of the whole remaining name, which is the shape
  /// this is, and leaves "Bake Bake" alone because that is not one.
  static String _collapseRepeat(String name) {
    final half = name.length ~/ 2;
    if (half < 4) return name;
    for (var cut = half; cut < name.length - 1; cut++) {
      if (name[cut] != ' ') continue;
      final left = name.substring(0, cut);
      if (name.substring(cut + 1) == left) return left;
      break;
    }
    return name;
  }

  static String _trimToName(String value) {
    final cut = _nameEnd.firstMatch(value);
    if (cut == null) return value.trim();
    var name = value.substring(0, cut.start).trim();
    // Only after a cut, and only prepositions: nothing is dangling in a name
    // that was never cut.
    while (true) {
      final shorter = name.replaceFirst(_danglingWord, '').trim();
      if (shorter == name) break;
      name = shorter;
    }
    return _collapseRepeat(name);
  }

  static String? _displayName(String? counterparty) {
    var name = counterparty?.trim();
    if (name == null || name.isEmpty) return null;
    name = name.replaceFirst(_beneficiaryTag, '').trim();

    final iban = _ibanToken.firstMatch(name);
    if (iban != null) {
      // Everything after the account number is narration the sentence
      // happened to put inside the name; everything before it is the person.
      final body = iban[0]!.substring(4);
      final bank = _ibanBankCode.firstMatch(body)?[0]?.toUpperCase();
      final digits = _ibanTailDigits.firstMatch(body)?[0];
      final tail = digits == null || digits.length <= 4
          ? digits
          : digits.substring(digits.length - 4);
      final prefix = name.substring(0, iban.start).trim();
      // "RAAST IBAN:" adds nothing once the bank is named.
      final label = prefix
          .replaceAll(
            RegExp(r'\b(?:IBAN|RAAST|A\/?C)\b[:\s]*', caseSensitive: false),
            '',
          )
          .trim();
      // When the sentence named a person, that is the name. The bank and
      // the last four digits tell two same-named payees apart, which is a
      // real problem for about nobody and cost every single entry a tail of
      // machinery in the place a person's name goes. The account number is
      // still on the entry -- stored, and on its evidence -- for anyone
      // checking against a statement.
      final trimmed = _trimToName(label);
      if (trimmed.isNotEmpty) return trimmed;
      // Nothing but an IBAN: RAAST alerts often name the beneficiary this
      // way and no other. The bank and last four is the readable form of it.
      if (bank == null || tail == null) return null;
      return '$bank ••$tail';
    }
    final trimmed = _trimToName(name);
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Amounts that could be the transaction itself, with balance figures set
  /// aside. Falls back to every match when filtering leaves nothing, so an
  /// unusual phrasing degrades to "ambiguous" rather than to a wrong read.
  /// "Rs. 500+", "Rs. 500 or more" -- a condition on an offer, not a sum
  /// anybody was charged. One advert carrying one of these was booked as a
  /// PKR 500 expense, because it was the only figure in the message and the
  /// word "purchases" supplied the direction.
  static final RegExp _thresholdAfter = RegExp(
    r'^\s*(?:\+|or\s+more|(?:and|or)\s+above|or\s+over)',
    caseSensitive: false,
  );

  /// Money written with a symbol or code beside the number, readable or not.
  static final RegExp _anyMoney = RegExp(
    r'(?:\p{Sc}|\b(?:Rs\.?|(?:SR|CAD|AUD|NZD|CHF|SGD|HKD|SEK|NOK|DKK)\b))\s*\d'
    r'|\d\s*(?:\p{Sc}|(?:SR|CAD|AUD|NZD|CHF|SGD|HKD|SEK|NOK|DKK)\b)',
    unicode: true,
  );

  /// What a bank or a shop says once money has moved, and people texting one
  /// another do not. Narrower than [_settlementWords]: with no figure that
  /// could be read, the wording is all there is to go on.
  static final RegExp _reportsPayment = RegExp(
    r"\byou(?:\s+have|'ve)?(?:\s+just)?\s+(?:spent|paid|sent|received)\b|"
    r'\b(?:debited|credited|deducted|withdrawn|refunded|charged)\b|'
    r'\b(?:purchase|payment|withdrawal|refund)\s+of\b',
    caseSensitive: false,
  );

  /// Somebody writing rather than something reporting, or word of what has not
  /// happened yet.
  static final RegExp _conversation = RegExp(
    r"\?|\b(?:will|to) be\b|(?<!\S)(?:i|i'm|i've|i'll|me|we|we've)(?![\w-])",
    caseSensitive: false,
  );

  /// Whether an alert with no readable amount still says money moved.
  ///
  /// "You spent $20.00 at A SHOP", to somebody with no dollar account, was
  /// filed as holding no amount at all and never seen again.
  bool _hidesPayment(String text) =>
      _anyMoney.hasMatch(text) &&
      _reportsPayment.hasMatch(text) &&
      !_futureSettlement.hasMatch(text) &&
      !_conversation.hasMatch(text);

  /// Whether what is left after reading is only the balance or a fee, beside
  /// a figure that could not be read.
  ///
  /// "You spent $20.00 at A SHOP. Your available balance is PKR 41,300.00",
  /// to somebody with no dollar account, holds one amount the reader knows,
  /// and it is not the payment. It was posted as one, for the whole balance.
  bool _paymentIsUnread(String text, List<MoneyMatch> amounts) {
    if (amounts.isEmpty) return false;
    final labelled = amounts.every((match) {
      final before = text.substring(0, match.start);
      return _balanceLabelBefore.hasMatch(before) ||
          _chargeLabelBefore.hasMatch(before);
    });
    if (!labelled) return false;
    final read = _money.findAll(text);
    return _anyMoney
        .allMatches(text)
        .any(
          (money) => !read.any(
            (match) => money.start < match.end && match.start < money.end,
          ),
        );
  }

  List<MoneyMatch> _transactionAmounts(String text) {
    final all = _money
        .findAll(text)
        .where((match) => !_thresholdAfter.hasMatch(text.substring(match.end)))
        .toList();
    if (all.length <= 1) return all;
    final withoutBalances = all
        .where(
          (match) =>
              !_balanceLabelBefore.hasMatch(text.substring(0, match.start)),
        )
        .toList();
    final candidates = withoutBalances.isEmpty ? all : withoutBalances;
    if (candidates.length <= 1) return candidates;
    final withoutCharges = candidates
        .where(
          (match) =>
              !_chargeLabelBefore.hasMatch(text.substring(0, match.start)),
        )
        .toList();
    final remaining = withoutCharges.isEmpty ? candidates : withoutCharges;
    if (remaining.length <= 1) return remaining;
    // Last, because it is the strongest signal and the rarest: when one
    // figure is the one the bank labelled "Amount" and the others are not,
    // there is nothing left to weigh.
    final labelled = remaining
        .where(
          (match) =>
              _amountLabelBefore.hasMatch(text.substring(0, match.start)),
        )
        .toList();
    return labelled.isEmpty ? remaining : labelled;
  }

  /// The other party on its own line: "To JOHN SAMPLE", "To beneficiary: A
  /// PAYEE", "From: A SENDER".
  ///
  /// The readers above all want a verb -- "sent to X", "received from X" --
  /// and a Gulf alert has none. It is a stack of labelled lines, so every
  /// one of them arrived with no name at all, and an entry with no name is
  /// one no correction can teach the app anything about.
  static final RegExp _fieldTo = RegExp(
    r'(?:^|[\r\n])[^\S\r\n]*to\b(?:\s+beneficiary)?[^\S\r\n]*:?[^\S\r\n]*'
    r'([^\r\n]{1,60})',
    caseSensitive: false,
  );
  static final RegExp _fieldFrom = RegExp(
    r'(?:^|[\r\n])[^\S\r\n]*from\b[^\S\r\n]*:?[^\S\r\n]*([^\r\n]{1,60})',
    caseSensitive: false,
  );

  /// The lines that carry machinery rather than a party. A transfer names
  /// four "To" lines and only one of them is a person; the rest are the
  /// bank, the account and the country.
  static final RegExp _fieldMachinery = RegExp(
    r'^(?:a\/?c|acct|account|bank|iban|card|country|via|ref(?:erence)?)\b',
    caseSensitive: false,
  );

  /// The first such line whose value names somebody.
  ///
  /// A value is rejected for carrying no word at all, which is what an
  /// account number is. Asked that way round -- rather than by listing what
  /// a name looks like -- because the list would have excluded every script
  /// nobody thought to put in it, and these alerts name people in Arabic.
  static String? _fieldParty(String text, RegExp field) {
    for (final match in field.allMatches(text)) {
      final value = match.group(1)!.trim();
      if (_fieldMachinery.hasMatch(value)) continue;
      if (!_hasWords(value)) continue;
      final name = _withoutNarration(value);
      if (name != null) return name;
    }
    return null;
  }

  String? _counterparty(String text, EntryDirection direction) {
    final match = direction == EntryDirection.debit
        ? (_debitCounterpartyPattern.firstMatch(text) ??
              _merchantPattern.firstMatch(text))
        : _creditCounterpartyPattern.firstMatch(text);
    final prose = _withoutNarration(match?.group(1));
    if (prose != null) return prose;
    // A purchase names the shop on a "From" line, because the money came
    // from the card and went to them; a transfer names the payee on a "To"
    // line. Asking for "To" first settles it without having to know which
    // kind of alert this is.
    if (direction == EntryDirection.credit) {
      final leading = _withoutNarration(
        _senderLeadsPattern.firstMatch(text)?.group(1),
      );
      if (leading != null) return leading;
    }
    final narrated = _withoutNarration(
      _narratedPattern.firstMatch(text)?.group(1),
    );
    if (narrated != null) return narrated;
    return direction == EntryDirection.debit
        ? (_fieldParty(text, _fieldTo) ?? _fieldParty(text, _fieldFrom))
        : _fieldParty(text, _fieldFrom);
  }

  ParserResult? _applyDefinition(
    ParserDefinition definition,
    RawObservation observation,
    Money transactionAmount,
  ) {
    final text =
        observation.snapshot?.combinedText ??
        '${observation.title ?? ''} ${observation.body}';
    for (final rule in definition.rules) {
      final match = rule.pattern.firstMatch(text);
      if (match == null) continue;
      String? named(String name) {
        try {
          return match.namedGroup(name);
        } on ArgumentError {
          return null;
        }
      }

      // An institution rule locates the amount by scanning forward from its
      // keyword, which lands on the balance when the wording puts the figure
      // first ("PKR 5,000 has been credited to your account. Avl Bal PKR
      // 20,000"). The prescreen already set balance figures aside and left
      // exactly one plausible transaction amount, so that value wins; the
      // rule still supplies direction, counterparty, and reference.
      final ruleAmount = _money.findOnly(named(rule.amountGroup) ?? '')?.money;
      final amount = transactionAmount.isZero ? ruleAmount : transactionAmount;
      if (amount == null || amount.isZero) continue;
      // A rule can settle which way the money went without naming anybody:
      // the generic debit and credit rules are a verb, an amount, and
      // nothing else. Stopping at that threw away the payee the sentence was
      // still carrying -- "Money sent Rs. 110 sent to A Shop" matched on the
      // word in the *title* and arrived nameless -- and an entry with no
      // name is an entry no correction can teach the app anything about.
      final ruleParty = _withoutNarration(named(rule.counterpartyGroup));
      final counterparty = ruleParty == null || ruleParty.isEmpty
          ? _counterparty(text, rule.direction)
          : ruleParty;
      final candidate = EventCandidate(
        id: 'candidate:${observation.id}',
        observation: observation,
        accountId: observation.accountId!,
        amount: amount.absolute,
        direction: rule.direction,
        occurredAt: observation.observedAt,
        counterparty: counterparty,
        reference:
            (named(rule.referenceGroup) ??
                    _referencePattern.firstMatch(text)?.group(1))
                ?.trim()
                .toUpperCase(),
        description: _describe(observation.title, counterparty),
        confidence: rule.confidence,
        type: rule.type,
        parserId: definition.id,
        parserVersion: definition.version,
        reasons: ['Matched rule ${rule.id}.'],
      );
      return ParserResult(
        status: ParseStatus.parsed,
        parserId: definition.id,
        parserVersion: definition.version,
        confidence: rule.confidence,
        reasons: candidate.reasons,
        candidate: candidate,
      );
    }
    return null;
  }
}
