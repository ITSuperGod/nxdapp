/// 「吃什么」食堂小程序的数据模型与纯解析逻辑。
///
/// 这里不依赖 Flutter，便于单元测试覆盖接口解析、地点搜索、评分与翻牌规则。
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// 从接口字段读取整数，兼容数字字符串；无法识别时返回 [fallback]。
int canteenJsonInt(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.isFinite ? value.toInt() : fallback;
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

/// 从接口字段读取浮点数，兼容数字字符串；无法识别时返回 [fallback]。
double canteenJsonDouble(Object? value, {double fallback = 0}) {
  if (value is num) return value.isFinite ? value.toDouble() : fallback;
  if (value is String) return double.tryParse(value.trim()) ?? fallback;
  return fallback;
}

/// 把接口字段转成去掉首尾空白的文本，`null` 转为空字符串。
String canteenJsonText(Object? value) => value == null ? '' : '$value'.trim();

/// 把接口字段转成列表，缺省或类型不符时返回空列表。
List<dynamic> canteenJsonList(Object? value) =>
    value is List ? value : const [];

/// 把接口字段转成字符串键 Map，缺省或类型不符时返回 `null`。
Map<String, dynamic>? canteenJsonMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries) '${entry.key}': entry.value,
    };
  }
  return null;
}

/// 一家食堂的评分汇总与 1–5 星分布。
class CanteenRating {
  /// 创建评分汇总；[distribution] 的键为 1–5 星。
  const CanteenRating({
    required this.average,
    required this.count,
    this.distribution = const {},
  });

  /// 没有任何评分时的空汇总。
  static const empty = CanteenRating(
    average: 0,
    count: 0,
    distribution: {1: 0, 2: 0, 3: 0, 4: 0, 5: 0},
  );

  /// 从接口 JSON 解析。
  factory CanteenRating.fromJson(Map<String, dynamic> json) {
    final raw = canteenJsonMap(json['distribution']) ?? const {};
    final distribution = <int, int>{
      for (var score = 1; score <= 5; score++)
        score: math.max(0, canteenJsonInt(raw['$score'], fallback: 0)),
    };
    return CanteenRating(
      average: math.max(0, canteenJsonDouble(json['average'])),
      count: math.max(0, canteenJsonInt(json['count'])),
      distribution: distribution,
    );
  }

  /// 平均分，保留一位小数。
  final double average;

  /// 评分总人数。
  final int count;

  /// 每个星级对应的人数，键为 1–5。
  final Map<int, int> distribution;

  /// 某个星级的评分人数。
  int scoreCount(int score) => math.max(0, distribution[score] ?? 0);

  /// 某个星级占总评分人数的比例（0–1）。
  double ratioOf(int score) {
    if (count <= 0) return 0;
    return (scoreCount(score) / count).clamp(0.0, 1.0);
  }

  /// 序列化为缓存 JSON。
  Map<String, dynamic> toJson() => {
    'average': average,
    'count': count,
    'distribution': {
      for (var score = 1; score <= 5; score++) '$score': scoreCount(score),
    },
  };
}

/// 一条匿名评论；只保存内容与时间，不包含任何身份信息。
class CanteenComment {
  /// 创建评论。
  const CanteenComment({
    required this.id,
    required this.text,
    required this.createdAt,
    this.updatedAt,
    this.edited = false,
  });

  /// 从接口 JSON 解析。
  factory CanteenComment.fromJson(Map<String, dynamic> json) {
    final updated = json['updatedAt'];
    return CanteenComment(
      id: canteenJsonText(json['id']),
      text: canteenJsonText(json['text']),
      createdAt: canteenJsonInt(json['createdAt']),
      updatedAt: updated == null ? null : canteenJsonInt(updated),
      edited: json['edited'] == true,
    );
  }

  /// 评论 ID（服务端生成的随机串）。
  final String id;

  /// 评论正文。
  final String text;

  /// 创建时间（Unix 秒）。
  final int createdAt;

  /// 后台编辑时间（Unix 秒）；没编辑过为 `null`。
  final int? updatedAt;

  /// 是否被后台编辑过。
  final bool edited;

  /// 用于展示与排序的实际时间：编辑过取编辑时间。
  int get effectiveAt => updatedAt ?? createdAt;

  /// 序列化为缓存 JSON。
  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'edited': edited,
  };
}

/// 一家已通过审核、公开展示的食堂。
class CanteenItem {
  /// 创建食堂条目。
  const CanteenItem({
    required this.id,
    required this.name,
    required this.area,
    this.spot = '',
    required this.description,
    this.photos = const [],
    this.qr,
    this.rating = CanteenRating.empty,
    this.comments = const [],
    this.createdAt = 0,
  });

  /// 从接口 JSON 解析；字段缺省时降级为空值。
  factory CanteenItem.fromJson(Map<String, dynamic> json) {
    final photos = <String>[];
    for (final raw in canteenJsonList(json['photos'])) {
      final path = canteenJsonText(raw);
      if (path.isNotEmpty) photos.add(path);
    }
    final qr = canteenJsonText(json['qr']);
    final comments = <CanteenComment>[];
    for (final raw in canteenJsonList(json['comments'])) {
      final map = canteenJsonMap(raw);
      if (map != null) comments.add(CanteenComment.fromJson(map));
    }
    return CanteenItem(
      id: canteenJsonInt(json['id']),
      name: canteenJsonText(json['name']),
      area: canteenJsonText(json['area']),
      spot: canteenJsonText(json['spot']),
      description: canteenJsonText(json['description']),
      photos: photos,
      qr: qr.isEmpty ? null : qr,
      rating: CanteenRating.fromJson(
        canteenJsonMap(json['rating']) ?? const {},
      ),
      comments: comments,
      createdAt: canteenJsonInt(json['createdAt']),
    );
  }

  /// 食堂编号。
  final int id;

  /// 食堂名称。
  final String name;

  /// 一级地点分类，例如「西苑」。
  final String area;

  /// 二级地点，例如「西老2层」；区域无细分时为空字符串。
  final String spot;

  /// 介绍文字。
  final String description;

  /// 照片相对路径列表，第一张作为封面；完整地址由 API 层拼接。
  final List<String> photos;

  /// 下单二维码相对路径；没有则为 `null`。
  final String? qr;

  /// 评分汇总。
  final CanteenRating rating;

  /// 评论列表。
  final List<CanteenComment> comments;

  /// 创建时间（Unix 秒）。
  final int createdAt;

  /// 用于展示的地点文字。
  String get locationLabel => spot.isEmpty ? area : '$area · $spot';

  /// 封面照片相对路径；没有照片时为 `null`。
  String? get coverPhoto => photos.isEmpty ? null : photos.first;

  /// 按最新时间排序、时间相同保持原有顺序的评论列表。
  List<CanteenComment> get commentsNewestFirst {
    final indexed = comments.indexed.toList()
      ..sort((a, b) {
        final byTime = b.$2.effectiveAt.compareTo(a.$2.effectiveAt);
        return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
      });
    return [for (final entry in indexed) entry.$2];
  }

  /// 复制并替换评分或评论。
  CanteenItem copyWith({
    CanteenRating? rating,
    List<CanteenComment>? comments,
  }) => CanteenItem(
    id: id,
    name: name,
    area: area,
    spot: spot,
    description: description,
    photos: photos,
    qr: qr,
    rating: rating ?? this.rating,
    comments: comments ?? this.comments,
    createdAt: createdAt,
  );

  /// 序列化为缓存 JSON。
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'area': area,
    'spot': spot,
    'description': description,
    'photos': photos,
    'qr': qr,
    'rating': rating.toJson(),
    'comments': [for (final comment in comments) comment.toJson()],
    'createdAt': createdAt,
  };
}

/// 公开列表接口的返回结果。
class CanteenListResult {
  /// 创建列表结果。
  const CanteenListResult({required this.total, required this.items});

  /// 从接口 JSON 解析。
  factory CanteenListResult.fromJson(Map<String, dynamic> json) {
    final items = <CanteenItem>[];
    for (final raw in canteenJsonList(json['items'])) {
      final map = canteenJsonMap(raw);
      if (map != null) items.add(CanteenItem.fromJson(map));
    }
    return CanteenListResult(
      total: math.max(0, canteenJsonInt(json['total'], fallback: items.length)),
      items: items,
    );
  }

  /// 匹配的食堂总数。
  final int total;

  /// 当前排序下的食堂列表。
  final List<CanteenItem> items;
}

/// 二级地点及其下的食堂数量。
class CanteenLocationSpot {
  /// 创建二级地点。
  const CanteenLocationSpot({required this.name, this.count = 0});

  /// 从接口 JSON 解析，名称原样保留。
  factory CanteenLocationSpot.fromJson(Map<String, dynamic> json) =>
      CanteenLocationSpot(
        name: canteenJsonText(json['name']),
        count: math.max(0, canteenJsonInt(json['count'])),
      );

  /// 地点名称。
  final String name;

  /// 该地点下已通过审核的食堂数量。
  final int count;

  /// 序列化为缓存 JSON。
  Map<String, dynamic> toJson() => {'name': name, 'count': count};
}

/// 一级区域及其下的细分地点。
class CanteenLocationArea {
  /// 创建区域。
  const CanteenLocationArea({
    required this.area,
    this.count = 0,
    this.spots = const [],
  });

  /// 从接口 JSON 解析。
  factory CanteenLocationArea.fromJson(Map<String, dynamic> json) {
    final spots = <CanteenLocationSpot>[];
    for (final raw in canteenJsonList(json['spots'])) {
      final map = canteenJsonMap(raw);
      if (map != null) spots.add(CanteenLocationSpot.fromJson(map));
    }
    return CanteenLocationArea(
      area: canteenJsonText(json['area']),
      count: math.max(0, canteenJsonInt(json['count'])),
      spots: spots,
    );
  }

  /// 区域名称。
  final String area;

  /// 该区域下已通过审核的食堂数量。
  final int count;

  /// 细分地点列表；为空表示该区域没有进一步细分。
  final List<CanteenLocationSpot> spots;

  /// 是否有细分地点。
  bool get hasSpots => spots.isNotEmpty;

  /// 序列化为缓存 JSON。
  Map<String, dynamic> toJson() => {
    'area': area,
    'count': count,
    'spots': [for (final spot in spots) spot.toJson()],
  };
}

/// 地点搜索命中的一条结果。
class CanteenLocationHit {
  /// 创建地点命中项。
  const CanteenLocationHit({
    required this.area,
    required this.spot,
    required this.label,
    required this.count,
  });

  /// 所属区域。
  final String area;

  /// 命中的细分地点；整个区域时为空字符串。
  final String spot;

  /// 展示名称。
  final String label;

  /// 该地点下的食堂数量。
  final int count;

  /// 是否命中整个区域。
  bool get isArea => spot.isEmpty;
}

/// 接口返回的地点目录与各项限制。
class CanteenMeta {
  /// 创建元数据。
  const CanteenMeta({
    required this.total,
    required this.locations,
    this.maxPhotos = 6,
    this.maxPhotoBytes = 5 * 1024 * 1024,
    this.maxQrBytes = 5 * 1024 * 1024,
    this.maxName = 40,
    this.maxDescription = 1000,
    this.maxComment = 500,
  });

  /// 从接口 JSON 解析；非法限制回退到默认值。
  factory CanteenMeta.fromJson(Map<String, dynamic> json) {
    final locations = <CanteenLocationArea>[];
    for (final raw in canteenJsonList(json['locations'])) {
      final map = canteenJsonMap(raw);
      if (map != null) locations.add(CanteenLocationArea.fromJson(map));
    }
    int limit(String key, int fallback) {
      final value = canteenJsonInt(json[key], fallback: fallback);
      return value > 0 ? value : fallback;
    }

    return CanteenMeta(
      total: math.max(0, canteenJsonInt(json['total'])),
      locations: locations,
      maxPhotos: limit('maxPhotos', 6),
      maxPhotoBytes: limit('maxPhotoBytes', 5 * 1024 * 1024),
      maxQrBytes: limit('maxQrBytes', 5 * 1024 * 1024),
      maxName: limit('maxName', 40),
      maxDescription: limit('maxDescription', 1000),
      maxComment: limit('maxComment', 500),
    );
  }

  /// 已通过审核的食堂总数。
  final int total;

  /// 区域与细分地点目录。
  final List<CanteenLocationArea> locations;

  /// 最多可上传的照片数量。
  final int maxPhotos;

  /// 单张照片最大字节数。
  final int maxPhotoBytes;

  /// 二维码图片最大字节数。
  final int maxQrBytes;

  /// 食堂名称最大字数。
  final int maxName;

  /// 描述最大字数。
  final int maxDescription;

  /// 评论最大字数。
  final int maxComment;

  /// 照片大小上限对应的整数 MB。
  int get maxPhotoMb => math.max(1, (maxPhotoBytes / 1024 / 1024).round());

  /// 二维码大小上限对应的整数 MB。
  int get maxQrMb => math.max(1, (maxQrBytes / 1024 / 1024).round());

  /// 按名称查找区域。
  CanteenLocationArea? areaNamed(String area) {
    for (final location in locations) {
      if (location.area == area) return location;
    }
    return null;
  }

  /// 在区域名与细分地点名中搜索，名称原样返回。
  List<CanteenLocationHit> search(String query) =>
      canteenSearchLocationHits(this, query);

  /// 序列化为缓存 JSON。
  Map<String, dynamic> toJson() => {
    'total': total,
    'locations': [for (final location in locations) location.toJson()],
    'maxPhotos': maxPhotos,
    'maxPhotoBytes': maxPhotoBytes,
    'maxQrBytes': maxQrBytes,
    'maxName': maxName,
    'maxDescription': maxDescription,
    'maxComment': maxComment,
  };
}

/// 按区域或细分地点名搜索地点目录；空白查询返回空列表。
List<CanteenLocationHit> canteenSearchLocationHits(
  CanteenMeta meta,
  String query,
) {
  final keyword = query.trim().toLowerCase();
  if (keyword.isEmpty) return const [];
  final hits = <CanteenLocationHit>[];
  for (final location in meta.locations) {
    if (location.area.toLowerCase().contains(keyword)) {
      hits.add(
        CanteenLocationHit(
          area: location.area,
          spot: '',
          label: location.area,
          count: location.count,
        ),
      );
    }
    for (final spot in location.spots) {
      if (spot.name.toLowerCase().contains(keyword)) {
        hits.add(
          CanteenLocationHit(
            area: location.area,
            spot: spot.name,
            label: spot.name,
            count: spot.count,
          ),
        );
      }
    }
  }
  return hits;
}

/// 列表排序方式。
enum CanteenSort {
  /// 后台设置的推荐顺序。
  defaultOrder('default', '推荐'),

  /// 评分从高到低。
  rating('rating', '评分最高'),

  /// 最新提交在前。
  newest('newest', '最新');

  const CanteenSort(this.value, this.label);

  /// 接口参数值。
  final String value;

  /// 界面展示名称。
  final String label;

  /// 从接口参数值还原排序方式，未知值回退到推荐。
  static CanteenSort fromValue(String? value) {
    for (final sort in values) {
      if (sort.value == value) return sort;
    }
    return defaultOrder;
  }
}

/// 图片上传校验：扩展名白名单与大小上限，返回中文错误或 `null`。
const List<String> canteenImageExtensions = [
  'jpg',
  'jpeg',
  'png',
  'webp',
  'gif',
];

/// 支持的图片扩展名到 MIME 类型映射。
const Map<String, String> canteenImageMimeTypes = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
  'gif': 'image/gif',
};

/// 取文件名中受支持的图片扩展名；不支持时返回 `null`。
String? canteenImageExtension(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return null;
  final ext = name.substring(dot + 1).toLowerCase();
  return canteenImageMimeTypes.containsKey(ext) ? ext : null;
}

/// 根据文件名推断图片 MIME 类型；不支持时返回 `null`。
String? canteenImageMimeTypeForName(String name) {
  final ext = canteenImageExtension(name);
  return ext == null ? null : canteenImageMimeTypes[ext];
}

/// 校验用户选择的图片；[qr] 为 true 时使用二维码相关提示。
String? canteenValidateImageFile({
  required String name,
  required int size,
  required int maxBytes,
  bool qr = false,
}) {
  if (canteenImageExtension(name) == null) {
    return qr ? '二维码仅支持 JPG、PNG、WebP 或 GIF 图片' : '“$name”不是支持的图片格式';
  }
  if (size <= 0) return '“$name”内容为空，请重新选择';
  if (size > maxBytes) {
    final mb = math.max(1, (maxBytes / 1024 / 1024).round());
    return qr ? '二维码图片不能超过 ${mb}MB' : '“$name”超过 ${mb}MB，请压缩后再试';
  }
  return null;
}

/// 待上传的图片文件，只保存在内存中，提交后即丢弃。
class CanteenUploadFile {
  /// 创建待上传文件。
  const CanteenUploadFile({
    required this.name,
    required this.bytes,
    required this.mimeType,
  });

  /// 原始文件名。
  final String name;

  /// 文件内容字节。
  final Uint8List bytes;

  /// 图片 MIME 类型。
  final String mimeType;

  /// 文件大小（字节）。
  int get size => bytes.length;
}

/// 提交成功后的回执信息。
class CanteenReceipt {
  /// 创建回执。
  const CanteenReceipt({
    required this.id,
    required this.receipt,
    required this.message,
  });

  /// 从接口 JSON 解析。
  factory CanteenReceipt.fromJson(Map<String, dynamic> json) {
    final id = math.max(0, canteenJsonInt(json['id']));
    final receipt = canteenJsonText(json['receipt']);
    return CanteenReceipt(
      id: id,
      receipt: receipt.isEmpty ? '已收到 · 编号 #$id' : receipt,
      message: canteenJsonText(json['message']),
    );
  }

  /// 新食堂编号。
  final int id;

  /// 回执标题，例如「已收到 · 编号 #12」。
  final String receipt;

  /// 服务端附加说明。
  final String message;
}

/// 评分接口的返回结果。
class CanteenRatingResult {
  /// 创建评分结果。
  const CanteenRatingResult({required this.id, required this.rating});

  /// 从接口 JSON 解析。
  factory CanteenRatingResult.fromJson(Map<String, dynamic> json) {
    final rating = canteenJsonMap(json['rating']);
    if (rating == null) throw const FormatException('缺少评分汇总');
    return CanteenRatingResult(
      id: canteenJsonInt(json['id']),
      rating: CanteenRating.fromJson(rating),
    );
  }

  /// 食堂编号。
  final int id;

  /// 更新后的评分汇总。
  final CanteenRating rating;
}

/// 评论接口的返回结果。
class CanteenCommentResult {
  /// 创建评论结果。
  const CanteenCommentResult({
    required this.id,
    required this.comment,
    required this.count,
  });

  /// 从接口 JSON 解析。
  factory CanteenCommentResult.fromJson(Map<String, dynamic> json) {
    final comment = canteenJsonMap(json['comment']);
    if (comment == null) throw const FormatException('缺少评论内容');
    return CanteenCommentResult(
      id: canteenJsonInt(json['id']),
      comment: CanteenComment.fromJson(comment),
      count: math.max(0, canteenJsonInt(json['count'])),
    );
  }

  /// 食堂编号。
  final int id;

  /// 新发布的评论。
  final CanteenComment comment;

  /// 发布后的评论总数。
  final int count;
}

/// 解析本机已评分映射；非法条目直接忽略。
Map<int, int> canteenParseSavedRatings(Object? decoded) {
  final map = canteenJsonMap(decoded);
  if (map == null) return {};
  final result = <int, int>{};
  for (final entry in map.entries) {
    final id = int.tryParse(entry.key.trim());
    final score = canteenJsonInt(entry.value, fallback: 0);
    if (id != null && id > 0 && score >= 1 && score <= 5) {
      result[id] = score;
    }
  }
  return result;
}

/// 每天最多翻牌次数。
const int kCanteenDailyFlipLimit = 4;

/// 把时间格式化为翻牌额度使用的本地日期键，例如 `2026-12-16`。
String canteenFlipDayKey(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)}';
}

/// 翻牌每日额度：记录某一天已翻次数，跨天由控制器按当前日期重置。
class CanteenFlipQuota {
  /// 创建额度记录。
  const CanteenFlipQuota({required this.day, required this.count});

  /// 本地日期键，格式为 `YYYY-MM-DD`。
  final String day;

  /// 当天已翻次数。
  final int count;

  /// 序列化为缓存 JSON。
  Map<String, dynamic> toJson() => {'version': 1, 'day': day, 'count': count};
}

/// 解析翻牌额度缓存；日期格式不正确或次数非法时返回 `null`。
CanteenFlipQuota? canteenParseFlipQuota(Object? decoded) {
  final map = canteenJsonMap(decoded);
  if (map == null) return null;
  final day = canteenJsonText(map['day']);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day)) return null;
  final rawCount = map['count'];
  if (rawCount is! num || !rawCount.isFinite) return null;
  final count = rawCount.toInt();
  if (count < 0) return null;
  return CanteenFlipQuota(day: day, count: count);
}

/// 随机翻牌：尽量避开上一次翻到的食堂，直到候选只剩一家。
CanteenItem? canteenPickRandomCanteen(
  List<CanteenItem> pool, {
  int? lastId,
  math.Random? random,
}) {
  if (pool.isEmpty) return null;
  var candidates = pool;
  if (pool.length > 1 && lastId != null) {
    final rest = [
      for (final item in pool)
        if (item.id != lastId) item,
    ];
    if (rest.isNotEmpty) candidates = rest;
  }
  final rng = random ?? math.Random();
  return candidates[rng.nextInt(candidates.length)];
}

/// 把 Unix 秒格式化为「2026-12-16 20:30」；无效时间返回空字符串。
String canteenFormatDateTime(int seconds) {
  if (seconds <= 0) return '';
  final time = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}';
}

/// 把 Unix 秒格式化为相对时间，例如「刚刚」「5 分钟前」「3 天前」。
String canteenFormatRelativeTime(int seconds, {DateTime? now}) {
  if (seconds <= 0) return '';
  final current = now ?? DateTime.now();
  final time = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  final diff = current.difference(time).inSeconds;
  if (diff < 30) return '刚刚';
  if (diff < 3600) return '${diff ~/ 60} 分钟前';
  if (diff < 86400) return '${diff ~/ 3600} 小时前';
  if (diff < 86400 * 7) return '${diff ~/ 86400} 天前';
  String two(int value) => value.toString().padLeft(2, '0');
  final monthDay = '${two(time.month)}.${two(time.day)}';
  return time.year == current.year ? monthDay : '${time.year}.$monthDay';
}

/// 校验食堂提交表单，返回第一条中文错误或 `null`。
String? canteenValidateSubmission({
  required CanteenMeta? meta,
  required String name,
  required String area,
  required String spot,
  required String description,
  required int photoCount,
}) {
  final trimmedName = name.trim();
  if (trimmedName.isEmpty) return '请填写食堂名称';
  if (meta != null && trimmedName.runes.length > meta.maxName) {
    return '食堂名称不能超过 ${meta.maxName} 个字';
  }
  final trimmedArea = area.trim();
  if (trimmedArea.isEmpty) return '请选择所在区域';
  final location = meta?.areaNamed(trimmedArea);
  if (meta != null && location == null) return '地点信息已更新，请重新选择';
  if (location != null) {
    if (location.hasSpots) {
      if (!location.spots.any((entry) => entry.name == spot)) {
        return '请选择具体地点';
      }
    } else if (spot.isNotEmpty) {
      return '该区域无需选择细分地点';
    }
  }
  final trimmedDescription = description.trim();
  if (trimmedDescription.isEmpty) return '请填写描述';
  if (meta != null && trimmedDescription.runes.length > meta.maxDescription) {
    return '描述不能超过 ${meta.maxDescription} 个字';
  }
  if (photoCount < 1) return '请至少上传 1 张照片';
  if (meta != null && photoCount > meta.maxPhotos) {
    return '照片最多 ${meta.maxPhotos} 张';
  }
  return null;
}
