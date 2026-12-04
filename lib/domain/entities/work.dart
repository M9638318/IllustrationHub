import 'package:equatable/equatable.dart';

/// Content category represented by a source result.
///
/// `manga` is the backwards-compatible default for all existing adapters.
/// Illustration sources set `illustration` and provide one or more
/// [ArtworkImage] records on their detail response.
enum WorkType {
  manga,
  illustration;

  static WorkType fromJson(Object? value) {
    return WorkType.values.firstWhere(
      (type) => type.name == value,
      orElse: () => WorkType.manga,
    );
  }
}

/// A source-independent image belonging to an illustration work.
///
/// `imageUrl` should point to the best available/original image. `previewUrl`
/// may point to a smaller thumbnail suitable for grids. The model deliberately
/// keeps transport headers alongside the URL because some image CDNs require a
/// Referer or source-specific request headers.
class ArtworkImage extends Equatable {
  final String id;
  final String imageUrl;
  final String? previewUrl;
  final int? width;
  final int? height;
  final int? fileSize;
  final String? mimeType;
  final Map<String, String>? headers;
  final int index;

  const ArtworkImage({
    required this.id,
    required this.imageUrl,
    this.previewUrl,
    this.width,
    this.height,
    this.fileSize,
    this.mimeType,
    this.headers,
    this.index = 0,
  });

  ArtworkImage copyWith({
    String? id,
    String? imageUrl,
    String? previewUrl,
    int? width,
    int? height,
    int? fileSize,
    String? mimeType,
    Map<String, String>? headers,
    int? index,
  }) {
    return ArtworkImage(
      id: id ?? this.id,
      imageUrl: imageUrl ?? this.imageUrl,
      previewUrl: previewUrl ?? this.previewUrl,
      width: width ?? this.width,
      height: height ?? this.height,
      fileSize: fileSize ?? this.fileSize,
      mimeType: mimeType ?? this.mimeType,
      headers: headers ?? this.headers,
      index: index ?? this.index,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'imageUrl': imageUrl,
        if (previewUrl != null) 'previewUrl': previewUrl,
        if (width != null) 'width': width,
        if (height != null) 'height': height,
        if (fileSize != null) 'fileSize': fileSize,
        if (mimeType != null) 'mimeType': mimeType,
        if (headers != null) 'headers': headers,
        'index': index,
      };

  factory ArtworkImage.fromJson(Map<String, dynamic> json) => ArtworkImage(
        id: json['id'] as String? ?? '',
        imageUrl: json['imageUrl'] as String? ?? '',
        previewUrl: json['previewUrl'] as String?,
        width: (json['width'] as num?)?.toInt(),
        height: (json['height'] as num?)?.toInt(),
        fileSize: (json['fileSize'] as num?)?.toInt(),
        mimeType: json['mimeType'] as String?,
        headers: json['headers'] is Map
            ? Map<String, String>.from(json['headers'] as Map)
            : null,
        index: (json['index'] as num?)?.toInt() ?? 0,
      );

  @override
  List<Object?> get props => [
        id,
        imageUrl,
        previewUrl,
        width,
        height,
        fileSize,
        mimeType,
        headers,
        index,
      ];
}
