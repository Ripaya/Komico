import 'package:xml/xml.dart';

/// Parsed ComicInfo.xml metadata embedded in CBZ/ZIP local archives (Section 5.4).
class ComicInfoMetadata {
  final String? title;
  final String? series;
  final double? number;
  final double? volume;
  final String? writer;
  final String? penciller;
  final String? summary;
  final List<String> genres;

  const ComicInfoMetadata({
    this.title,
    this.series,
    this.number,
    this.volume,
    this.writer,
    this.penciller,
    this.summary,
    this.genres = const [],
  });

  static ComicInfoMetadata parse(String xmlContent) {
    try {
      final doc = XmlDocument.parse(xmlContent);
      final root = doc.rootElement;

      String? textOf(String tag) {
        final found = root.findElements(tag);
        if (found.isEmpty) return null;
        final txt = found.first.innerText.trim();
        return txt.isEmpty ? null : txt;
      }

      final genreRaw = textOf('Genre') ?? '';
      final genres = genreRaw
          .split(RegExp(r'[,;/]'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      return ComicInfoMetadata(
        title: textOf('Title'),
        series: textOf('Series'),
        number: double.tryParse(textOf('Number') ?? ''),
        volume: double.tryParse(textOf('Volume') ?? ''),
        writer: textOf('Writer'),
        penciller: textOf('Penciller') ?? textOf('Inker'),
        summary: textOf('Summary'),
        genres: genres,
      );
    } catch (_) {
      return const ComicInfoMetadata();
    }
  }
}
