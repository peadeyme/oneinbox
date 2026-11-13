/// Which language a customer writes in: Persian script → fa; real English → en;
/// Finglish (Persian written in Latin letters, e.g. "salam khubi") → fa.
class CustomerLang {
  static final _fa = RegExp(r'[\u0600-\u06FF]');
  static final _latin = RegExp(r"[A-Za-z']+");

  // The most common English words. Finglish rarely uses them, English always does.
  static const _en = {
    'the', 'a', 'an', 'and', 'or', 'is', 'are', 'was', 'were', 'be', 'been', 'i', 'you', 'he', 'she', 'it', 'we', 'they', 'me', 'my', 'your', 'our',
    'this', 'that', 'these', 'those', 'what', 'which', 'who', 'how', 'when', 'where', 'why', 'do', 'does', 'did', 'have', 'has', 'had', 'can', 'could',
    'will', 'would', 'should', 'may', 'might', 'must', 'to', 'of', 'in', 'on', 'at', 'for', 'with', 'from', 'by', 'about', 'please', 'thanks', 'thank',
    'hello', 'hi', 'hey', 'yes', 'no', 'not', 'price', 'much', 'many', 'size', 'color', 'colour', 'available', 'stock', 'order', 'buy', 'want', 'need',
    'send', 'ship', 'shipping', 'delivery', 'pay', 'paid', 'payment', 'card', 'address', 'when', 'today', 'tomorrow', 'still', 'there', 'any', 'some',
    'just', 'like', 'love', 'good', 'great', 'nice', 'ok', 'okay', 'sure', 'get', 'got', 'one', 'two', 'more', 'than', 'also', 'if', 'so', 'but',
    'all', 'there', 'here', 'did', 'dont', "don't", "i'm", 'im', 'its', "it's", 'cost', 'costs', 'medium', 'large', 'small', 'black', 'white',
  };

  /// fa | en | null (too short to tell)
  static String? detect(String text) {
    final t = text.trim();
    if (t.isEmpty) return null;
    if (_fa.hasMatch(t)) return 'fa';
    final words = _latin.allMatches(t.toLowerCase()).map((m) => m.group(0)!).toList();
    if (words.isEmpty) return null;
    final known = words.where(_en.contains).length;
    if (words.length <= 2) return known == words.length ? 'en' : (known == 0 ? 'fa' : null);
    return known / words.length >= 0.34 ? 'en' : 'fa';
  }
}
