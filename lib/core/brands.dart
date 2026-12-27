/// Companies most people know by their mark, and how alerts spell them.
///
/// Matched from the start of a payee's name and only on whole words, so
/// "KFC-MAPLE CHOWK" is KFC and "Shellina" is nobody. A name that is also a
/// person's is never listed alone: Imtiaz is a shop only as "Imtiaz Super".
const _brands = <String, List<String>>{
  'adobe': ['adobe'],
  'airbnb': ['airbnb'],
  'al_fatah': ['al fatah'],
  'aliexpress': ['aliexpress'],
  'amazon': ['amazon', 'amzn'],
  'apple': ['apple', 'applecombill', 'itunes'],
  'aramco': ['aramco'],
  'booking': ['booking com'],
  'burger_king': ['burger king'],
  'bykea': ['bykea'],
  'cakes_bakes': ['cakes bakes', 'cakes and bakes'],
  'canva': ['canva'],
  'careem': ['careem'],
  'carrefour': ['carrefour'],
  'cheezious': ['cheezious'],
  'chughtai': ['chughtai lab', 'chughtais lab'],
  'claude': [
    'claude ai',
    'claude pro',
    'claude max',
    'claude team',
    'claude subscription',
    'anthropic',
    'google claude',
  ],
  'cloudflare': ['cloudflare'],
  'cursor': ['cursor'],
  'daewoo': ['daewoo'],
  'daily_deli': ['daily deli'],
  'daraz': ['daraz'],
  'discord': ['discord'],
  'dominos': ['dominos', 'domino s'],
  'dvago': ['dvago'],
  'elevenlabs': ['elevenlabs'],
  'fazal_din': ['fazal din'],
  'figma': ['figma'],
  'foodpanda': ['foodpanda'],
  'github': ['github'],
  'google': ['google'],
  'google_one': ['google one', 'google google one'],
  'google_play': ['google play'],
  'gourmet': ['gourmet'],
  'grok': ['grok', 'xai', 'x ai', 'spacexai', 'spacex ai', 'spacex xai'],
  'hevy': ['hevy', 'google hevy'],
  'hostinger': ['hostinger'],
  'imtiaz': ['imtiaz super', 'imtiaz mega', 'imtiaz store'],
  'indrive': ['indrive', 'indriver'],
  'jalal_sons': ['jalal sons'],
  'jazz': ['jazz'],
  'k_electric': ['k electric', 'karachi electric'],
  'kfc': ['kfc'],
  'khaadi': ['khaadi'],
  'linkedin': ['linkedin'],
  'mcdonalds': ['mcdonalds', 'mcdonald s'],
  'metro': ['metro cash', 'metro online', 'metro store'],
  'microsoft': ['microsoft', 'msft'],
  'mtag': ['m tag', 'one network'],
  'naheed': ['naheed super'],
  'netflix': ['netflix'],
  'notion': ['notion'],
  'openai': ['openai', 'chatgpt'],
  'openrouter': ['openrouter'],
  'paypal': ['paypal'],
  'pia': ['pia', 'pakistan international airlines'],
  'pizza_hut': ['pizza hut'],
  'playstation': ['playstation'],
  'pso': ['pso', 'pakistan state oil'],
  'savour_foods': ['savour foods'],
  'shaukat_khanum': ['shaukat khanum', 'shoukat khanum'],
  'shell': ['shell'],
  'snapchat': ['snapchat'],
  'spotify': ['spotify'],
  'starbucks': ['starbucks'],
  'steam': ['steam', 'steamgames'],
  'subway': ['subway'],
  'tapmad': ['tapmad'],
  'tcs': ['tcs'],
  'telegram': ['telegram'],
  'telenor': ['telenor'],
  'temu': ['temu'],
  'total': ['total parco', 'totalenergies', 'total lahore', 'total karachi'],
  'uber': ['uber'],
  'xbox': ['xbox'],
  'yango': ['yango'],
  'youtube': ['youtube', 'google youtube'],
  'zong': ['zong'],
  'zoom': ['zoom us', 'zoom video', 'zoom com'],
};

/// "GATEWAY*MERCHANT", as a card alert prints it: whoever carried the payment,
/// then whoever was paid. Anywhere else the left of a star is the company.
const paymentGatewayPrefix =
    r'(?:creem|fs|gumroad|lemsqzy|link|paddle|paypal|payfast|sfpy|sp|sq|stripe)'
    r'(?:\.com)?\s*\*\s*';

final _bySpelling = {
  for (final MapEntry(:key, :value) in _brands.entries)
    for (final spelling in value) spelling.replaceAll(' ', ''): key,
};

/// The mark to draw for [payee], or null when it is nobody listed.
String? brandAsset(String payee) {
  final words = payee
      .toLowerCase()
      .split(RegExp('[^a-z0-9]+'))
      .where((word) => word.isNotEmpty)
      .take(4)
      .toList();
  // On its own it is the company; with a surname it is somebody.
  if (words case ['claude']) return 'assets/brands/claude.webp';
  // The longest spelling wins: Google One before Google.
  for (var n = words.length; n > 0; n--) {
    if (_bySpelling[words.take(n).join()] case final brand?) {
      return 'assets/brands/$brand.webp';
    }
  }
  return null;
}
