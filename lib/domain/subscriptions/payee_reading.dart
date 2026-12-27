import '../../core/brands.dart';

/// What a company's charges tell us before any date is looked at.
enum PayeeKind {
  /// Sells subscriptions and next to nothing else.
  subscriptions,

  /// Sells subscriptions among other things: a store, a host.
  mixed,

  /// Sells credit, which runs out rather than renews.
  credit,

  /// Nobody known.
  unknown,
}

/// A payee's name taken apart: who took the money, and for what.
class PayeeReading {
  const PayeeReading({
    required this.kind,
    required this.family,
    required this.product,
    required this.key,
    required this.name,
    this.isStore = false,
  });

  final PayeeKind kind;

  /// Charges in different families are never the same subscription. Empty when
  /// the payee has no usable name.
  final String family;

  /// What was bought, squeezed to letters and digits. Empty when unsaid.
  final String product;

  /// Identity of the named thing, or empty when the name does not settle it.
  final String key;
  final String name;

  /// Sells other people's products under its own name.
  final bool isStore;

  bool get isNameless => family.isEmpty;

  /// Whether both names could belong to one subscription. Banks cut names
  /// short, so one being the start of the other is enough.
  bool fits(PayeeReading other) =>
      isNameless ||
      other.isNameless ||
      family == other.family &&
          (product.startsWith(other.product) ||
              other.product.startsWith(product));
}

const _subscriptionOnly = <String, List<String>>{
  '1Password': [],
  'Adobe': [],
  'Audible': [],
  'Bitwarden': [],
  'Calm': ['calm com'],
  'Canva': [],
  'ChatGPT': ['openai chatgpt'],
  'Claude': ['claude ai', 'anthropic claude'],
  'Coursera': [],
  'Crunchyroll': [],
  'Cursor': ['cursor ai', 'cursor com'],
  'Deezer': [],
  'Discord': [],
  'Disney+': ['disney plus', 'disneyplus'],
  'Dropbox': [],
  'Duolingo': [],
  'ElevenLabs': [],
  'Evernote': [],
  'Figma': [],
  'GitHub': [],
  'Google One': ['google google one', 'google g1', 'google g1ai'],
  'Grammarly': [],
  'HBO Max': ['hbo', 'hbomax'],
  'Headspace': [],
  'Hevy': ['google hevy'],
  'Hulu': [],
  'iCloud+': ['icloud', 'apple icloud'],
  'LinkedIn': [],
  'Medium': ['medium com', 'medium monthly'],
  'Microsoft 365': ['msft 365', 'office 365'],
  'Midjourney': [],
  'Netflix': [],
  'NordVPN': [],
  'Notion': ['notion labs'],
  'OpenAI': [],
  'Paramount+': ['paramount plus', 'paramountplus'],
  'Patreon': [],
  'Peacock': ['peacock tv'],
  'Perplexity': ['perplexity ai'],
  'Prime Video': ['amazon prime', 'amazon prime video'],
  'Replit': [],
  'Snapchat': [],
  'Spotify': [],
  'Starzplay': [],
  'Strava': [],
  'Substack': [],
  'Tapmad': [],
  'Telegram': [],
  'YouTube': ['google youtube', 'youtube premium'],
  'Zoom': ['zoom us', 'zoom video', 'zoom com'],
};

const _mixed = <String, List<String>>{
  'Anthropic': [],
  'Apple': ['applecombill', 'itunes'],
  'Cloudflare': [],
  'DigitalOcean': [],
  'GoDaddy': [],
  'Google': ['google play'],
  'Grok': ['xai', 'x ai', 'spacexai', 'spacex ai', 'spacex xai'],
  'Hostinger': [],
  'IONOS': [],
  'Microsoft': ['msft'],
  'Namecheap': [],
  'Vercel': [],
};

const _credit = <String, List<String>>{
  'Jazz': [],
  'Onic': [],
  'OpenRouter': [],
  'SCOM': [],
  'Telenor': [],
  'Ufone': [],
  'Zong': [],
};

const _stores = {'Google', 'Apple'};

/// Known by their own name, but also charged under their maker's or a store's.
const _madeBy = {
  'ChatGPT': 'openai',
  'Claude': 'anthropic',
  'Google One': 'google',
  'Hevy': 'google',
  'YouTube': 'google',
  'iCloud+': 'apple',
};

final _bySpelling = {
  for (final (kind, table) in const [
    (PayeeKind.subscriptions, _subscriptionOnly),
    (PayeeKind.mixed, _mixed),
    (PayeeKind.credit, _credit),
  ])
    for (final MapEntry(key: name, value: spellings) in table.entries)
      for (final spelling in [name.toLowerCase(), ...spellings])
        spelling.replaceAll(_notWord, ''): (name, kind),
};

final _notWord = RegExp('[^a-z0-9]+');
final _breaks = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _long = RegExp(r'^\d{3,}$|\d{5,}');
final _creditWords = RegExp(
  r'\b(prepaid|top ?up|recharge|easyload|credits)\b',
  caseSensitive: false,
);

final _gateway = RegExp('^\\s*$paymentGatewayPrefix', caseSensitive: false);

const _namelessWords = {
  'card',
  'charge',
  'debit',
  'expense',
  'fee',
  'internet',
  'merchant',
  'online',
  'payment',
  'pos',
  'purchase',
  'subscription',
  'transaction',
  'unknown',
};

/// What follows a company's name on a card alert: where it is, what sort of
/// company, and that it was a subscription.
final _trailing = RegExp(
  r'^(ae|gb|ie|islamabad|karachi|lahore|mountain|nl|pakistan|pk|sg|uk|us|usa'
  r'|view|viewus|inc|llc|ltd|subscr\w*)$',
  caseSensitive: false,
);

final _cache = <String, PayeeReading>{};

PayeeReading readPayee(String payee) {
  if (_cache.length > 5000) _cache.clear();
  return _cache[payee] ??= _read(payee);
}

PayeeReading _read(String payee) {
  final words = <String>[];
  for (final word in payee.replaceFirst(_gateway, '').split(_breaks)) {
    if (word.isEmpty) continue;
    // Terminal numbers and phone numbers; "365" in a name is kept.
    if (words.isNotEmpty && word != '365' && _long.hasMatch(word)) continue;
    if (words.isNotEmpty && words.last.toLowerCase() == word.toLowerCase()) {
      continue;
    }
    words.add(word);
  }
  while (words.length > 1 && _trailing.hasMatch(words.last)) {
    words.removeLast();
  }
  // "Subscription Fee Acme" is Acme.
  final named =
      words.every((word) => _namelessWords.contains(word.toLowerCase()))
      ? const <String>[]
      : words
            .skipWhile(
              (word) => const {
                'fee',
                'payment',
                'subscription',
              }.contains(word.toLowerCase()),
            )
            .toList();
  if (named.isEmpty) {
    return const PayeeReading(
      kind: PayeeKind.unknown,
      family: '',
      product: '',
      key: '',
      name: 'Unnamed subscription',
    );
  }

  final lower = [for (final word in named) word.toLowerCase()];
  final squeezed = lower.join();
  final sellsCredit = _creditWords.hasMatch(lower.join(' '));

  for (var n = lower.length < 4 ? lower.length : 4; n > 0; n--) {
    var spelling = lower.take(n).join();
    // The store's own codes for its plans: "g1ai101m".
    if (n == 2 && spelling.startsWith('googleg1')) spelling = 'googleg1';
    final found = _bySpelling[spelling];
    if (found == null) continue;
    final (name, kind) = found;
    if (kind != PayeeKind.mixed || !_stores.contains(name)) {
      final id = name.toLowerCase().replaceAll(_notWord, '');
      final maker = _madeBy[name];
      return PayeeReading(
        kind: sellsCredit ? PayeeKind.credit : kind,
        family: maker ?? id,
        product: maker == null ? '' : id,
        key: id,
        name: name,
      );
    }
    final rest = [
      for (final word in named.skip(n))
        if (!const {
          'bill',
          'com',
          'play',
          'store',
        }.contains(word.toLowerCase()))
          word,
    ];
    final id = name.toLowerCase();
    final product = rest.join().toLowerCase();
    return PayeeReading(
      kind: sellsCredit ? PayeeKind.credit : kind,
      family: id,
      product: product,
      key: product.isEmpty ? '' : '$id/${rest.take(2).join(' ').toLowerCase()}',
      name: rest.isEmpty ? name : _title(rest),
      isStore: true,
    );
  }

  final brand = brandAsset(named.join(' '))?.split('/').last.split('.').first;
  return PayeeReading(
    kind: sellsCredit ? PayeeKind.credit : PayeeKind.unknown,
    // Four letters are enough to keep a cut-off name beside its whole self;
    // [PayeeReading.fits] does the real comparing.
    family:
        brand ?? (squeezed.length > 4 ? squeezed.substring(0, 4) : squeezed),
    product: brand == null ? squeezed : '',
    key: brand ?? squeezed,
    name: _title(brand == null ? named : brand.split('_')),
  );
}

final _vowel = RegExp('[AEIOUY]');

String _title(List<String> words) {
  final shouted = words.every((word) => word == word.toUpperCase());
  return [
    for (final word in words)
      if (word == word.toUpperCase() &&
          (!shouted || !_vowel.hasMatch(word) && word.length < 5))
        word
      else if (shouted || word == word.toLowerCase())
        word[0].toUpperCase() + word.substring(1).toLowerCase()
      else
        word,
  ].join(' ');
}
