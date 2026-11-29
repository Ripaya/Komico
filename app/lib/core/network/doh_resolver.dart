/// DNS-over-HTTPS (DoH) provider options for Privacy & Security settings.
enum DohProvider {
  disabled('System Default', ''),
  cloudflare('Cloudflare (1.1.1.1)', 'https://cloudflare-dns.com/dns-query'),
  google('Google (8.8.8.8)', 'https://dns.google/dns-query'),
  adguard('AdGuard DNS', 'https://dns.adguard-dns.com/dns-query');

  final String label;
  final String endpoint;
  const DohProvider(this.label, this.endpoint);

  static DohProvider fromName(String? name) =>
      DohProvider.values.firstWhere((e) => e.name == name, orElse: () => DohProvider.disabled);
}

class DohResolver {
  DohProvider activeProvider;
  DohResolver({this.activeProvider = DohProvider.disabled});

  bool get isEnabled => activeProvider != DohProvider.disabled;
  String get endpointUrl => activeProvider.endpoint;
}
