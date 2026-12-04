import 'package:comic_reader/core/models/fetch_config.dart';
import 'package:comic_reader/domain/entities/entities.dart';

/// Optional source capability for multi-post illustration albums (e.g. Danbooru pools).
abstract interface class ArtworkAlbumSource {
  bool handlesArtworkAlbum(String workId);
  FetchConfig prepareArtworkImagesFetch(
    String workId,
    MangaDetail detail, {
    int page = 1,
  });
  List<ArtworkImage> parseArtworkImages(dynamic response, MangaDetail detail);
}
