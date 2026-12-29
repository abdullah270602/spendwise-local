/// Companies most people know by their mark, and how alerts spell them.
///
/// Matched from the start of a payee's name and only on whole words, so
/// "KFC-MAPLE CHOWK" is KFC and "Shellina" is nobody. A name that is also a
/// person's is never listed alone: Imtiaz is a shop only as "Imtiaz Super".
const _brands = <String, List<String>>{
  'adobe': ['adobe'],
  'airblue': ['air blue'],
  'airbnb': ['airbnb'],
  'al_dawaa': ['al dawaa'],
  'al_fatah': ['al fatah'],
  'albaik': ['al baik'],
  'aliexpress': ['aliexpress'],
  'alkaram': ['alkaram studio', 'al karam studio'],
  'amazon': ['amazon', 'amzn'],
  'apple': ['apple', 'applecombill', 'itunes'],
  'aramco': ['aramco'],
  'aws': ['aws', 'amazon web services', 'google aws'],
  'bata': ['bata'],
  'booking': ['booking com'],
  'bookme': ['bookme'],
  'breakout': ['breakout clothing'],
  'burger_king': ['burger king'],
  'burn_gym': ['burn gym', 'b gym'],
  'bykea': ['bykea'],
  'cakes_bakes': ['cakes bakes', 'cakes and bakes'],
  'canva': ['canva'],
  'careem': ['careem'],
  'carrefour': ['carrefour'],
  'chase_up': ['chase up'],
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
  'coursera': ['coursera'],
  'cursor': ['cursor'],
  'daewoo': ['daewoo'],
  'daily_deli': ['daily deli'],
  'danube': ['danube'],
  'daraz': ['daraz'],
  'digitalocean': ['digital ocean'],
  'discord': ['discord'],
  'disney': ['disney'],
  'dominos': ['dominos', 'domino s'],
  'dropbox': ['dropbox'],
  'duolingo': ['duolingo', 'google duolingo'],
  'dvago': ['dvago'],
  'elevenlabs': ['elevenlabs'],
  'elo': ['export leftovers', 'elo clothing'],
  'engine': ['engine clothing', 'engine store', 'engine apparel'],
  'epic_games': ['epic games'],
  'expressvpn': ['express vpn'],
  'extra': ['extra stores', 'extra electronics', 'united electronics'],
  'fazal_din': ['fazal din'],
  'figma': ['figma'],
  'flyadeal': ['flyadeal'],
  'foodpanda': ['foodpanda'],
  'github': ['github'],
  'godaddy': ['go daddy'],
  'google': ['google'],
  'google_one': ['google one', 'google google one'],
  'google_play': ['google play'],
  'gourmet': ['gourmet'],
  'grammarly': ['grammarly'],
  'grok': ['grok', 'xai', 'x ai', 'spacexai', 'spacex ai', 'spacex xai'],
  'gul_ahmed': [
    'gul ahmed textile',
    'gul ahmed ideas',
    'ideas by gul',
    'ideas gul ahmed',
  ],
  'hardees': ['hardees'],
  'hbo_max': ['hbo', 'hbo max', 'google hbo max'],
  'hevy': ['hevy', 'google hevy'],
  'hostinger': ['hostinger'],
  'howdy': ['howdy'],
  'hungerstation': ['hunger station'],
  'iesco': ['iesco'],
  'imtiaz': ['imtiaz super', 'imtiaz mega', 'imtiaz store'],
  'indrive': ['indrive', 'indriver'],
  'ionos': ['ionos', '1 and 1 ionos', '1 1 ionos'],
  'jahez': ['jahez'],
  'jalal_sons': ['jalal sons'],
  'jarir': ['jarir bookstore', 'jarir book', 'jarir marketing'],
  'jazz': ['jazz'],
  'jetbrains': ['jetbrains'],
  'junaid_jamshed': ['junaid jamshed', 'j junaid jamshed'],
  'k_electric': ['k electric', 'karachi electric'],
  'keeta': ['keeta'],
  'kfc': ['kfc'],
  'khaadi': ['khaadi'],
  'krave_mart': ['krave mart'],
  'kudu': ['kudu'],
  'layers': ['layers bakeshop', 'layers bake'],
  'lesco': ['lesco'],
  'linkedin': ['linkedin'],
  'lulu': ['lulu hyper', 'lulu hypermarket'],
  'mcdonalds': ['mcdonalds', 'mcdonald s'],
  'metro': ['metro cash', 'metro online', 'metro store'],
  'microsoft': ['microsoft', 'msft'],
  'mobily': ['mobily'],
  'mtag': ['m tag', 'one network'],
  'nadra': ['nadra'],
  'nahdi': ['nahdi medical', 'nahdi pharmacy', 'nahdi online'],
  'naheed': ['naheed super'],
  'namecheap': ['name cheap'],
  'nayatel': ['nayatel'],
  'netflix': ['netflix'],
  'nishat': ['nishat linen'],
  'noon': ['noon com', 'noon food', 'noon minutes', 'noon e commerce'],
  'nordvpn': ['nord vpn'],
  'notion': ['notion'],
  'openai': ['openai', 'chatgpt'],
  'openrouter': ['openrouter'],
  'optp': ['optp'],
  'outfitters': ['outfitters'],
  'panda': ['panda retail', 'panda hyper', 'hyper panda'],
  'patreon': ['patreon'],
  'paypal': ['paypal'],
  'perplexity': ['perplexity'],
  'pia': ['pia', 'pakistan international airlines'],
  'pizza_hut': ['pizza hut'],
  'playstation': ['playstation'],
  'priceoye': ['price oye'],
  'pso': ['pso', 'pakistan state oil'],
  'ptcl': ['ptcl'],
  'railway': ['railway corp', 'railway app'],
  'replit': ['replit'],
  'sapphire': ['sapphire retail', 'sapphire textile'],
  'sastaticket': ['sasta ticket'],
  'saudi_electricity': ['saudi electricity'],
  'saudia': ['saudia', 'saudi arabian airlines'],
  'savour_foods': ['savour foods'],
  'servaid': ['servaid'],
  'shaukat_khanum': ['shaukat khanum', 'shoukat khanum'],
  'shell': ['shell'],
  'slack': ['slack'],
  'snapchat': ['snapchat'],
  'sngpl': ['sngpl', 'sui northern'],
  'spotify': ['spotify'],
  'ssgc': ['ssgc', 'sui southern'],
  'starbucks': ['starbucks'],
  'stc': ['stc'],
  'steam': ['steam', 'steamgames'],
  'stormfiber': ['storm fiber'],
  'stylo': ['stylo shoes'],
  'subway': ['subway'],
  'supabase': ['supabase'],
  'tabby': ['tabby fz', 'tabby ai'],
  'tamara': ['tamara pay', 'tamara finance', 'tamara co'],
  'tamimi': ['tamimi market', 'tamimi markets'],
  'tapmad': ['tapmad'],
  'tcs': ['tcs'],
  'telegram': ['telegram'],
  'telemart': ['telemart'],
  'telenor': ['telenor'],
  'temu': ['temu'],
  'tiktok': ['tik tok'],
  'tim_hortons': ['tim hortons'],
  'total': ['total parco', 'totalenergies', 'total lahore', 'total karachi'],
  'twitch': ['twitch'],
  'uber': ['uber'],
  'udemy': ['udemy'],
  'ufone': ['ufone'],
  'vercel': ['vercel'],
  'xbox': ['xbox'],
  'yango': ['yango'],
  'youtube': ['youtube', 'google youtube', 'google youtube premium'],
  'youtube_music': ['youtube music', 'google youtube music'],
  'zain': ['zain ksa', 'zain sa', 'zain saudi', 'zain telecom'],
  'zong': ['zong'],
  'zoom': ['zoom us', 'zoom video', 'zoom com'],
};

/// Names that are also a person's, or just a word. By itself, or with only a
/// place after it, each is the company; "Claude Martin" is somebody and
/// "Engine oil" is a repair.
const _alone = {
  'alkaram',
  'breakout',
  'claude',
  'elo',
  'engine',
  'jarir',
  'layers',
  'nahdi',
  'noon',
  'panda',
  'sapphire',
  'stylo',
  'tabby',
  'tamara',
};

/// What a card alert prints after a shop's name.
const _whereabouts = {
  'com', 'online', 'store', 'pvt', 'private', 'ltd', 'limited', 'pk', 'pak', //
  'pakistan', 'lahore', 'karachi', 'islamabad', 'rawalpindi', 'faisalabad',
  'multan', 'peshawar', 'sialkot', 'gujranwala', 'sa', 'sau', 'ksa', 'saudi',
  'arabia', 'riyadh', 'jeddah', 'dammam', 'makkah', 'madinah', 'khobar',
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
  if (words case [final only, ...final rest]
      when _alone.contains(only) && rest.every(_whereabouts.contains)) {
    return 'assets/brands/$only.webp';
  }
  // The longest spelling wins: Google One before Google.
  for (var n = words.length; n > 0; n--) {
    if (_bySpelling[words.take(n).join()] case final brand?) {
      return 'assets/brands/$brand.webp';
    }
  }
  return null;
}
