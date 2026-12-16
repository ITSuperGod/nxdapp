import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xingli/core/app_directories.dart';
import 'package:xingli/core/config/api_endpoints.dart';
import 'package:xingli/core/logging/app_log.dart';
import 'package:xingli/core/theme.dart';
import 'package:xingli/mini_apps/canteen/canteen_api.dart';
import 'package:xingli/mini_apps/canteen/canteen_controller.dart';
import 'package:xingli/mini_apps/canteen/canteen_detail_page.dart';
import 'package:xingli/mini_apps/canteen/canteen_flip_card.dart';
import 'package:xingli/mini_apps/canteen/canteen_location_picker.dart';
import 'package:xingli/mini_apps/canteen/canteen_models.dart';
import 'package:xingli/mini_apps/canteen/canteen_page.dart';
import 'package:xingli/mini_apps/canteen/canteen_store.dart';
import 'package:xingli/mini_apps/canteen/canteen_submit_page.dart';

CanteenMeta _meta() => CanteenMeta.fromJson({
  'total': 3,
  'locations': [
    {
      'area': '西苑',
      'count': 2,
      'spots': [
        {'name': '西老1层', 'count': 0},
        {'name': '西老2层', 'count': 1},
        {'name': '西老3层', 'count': 0},
        {'name': '西新1层', 'count': 1},
        {'name': '西新2层', 'count': 0},
      ],
    },
    {'area': '中苑', 'count': 0, 'spots': <Object?>[]},
    {'area': '气象谷', 'count': 1, 'spots': <Object?>[]},
  ],
  'maxPhotos': 6,
  'maxPhotoBytes': 1024 * 1024,
  'maxQrBytes': 512 * 1024,
  'maxName': 30,
  'maxDescription': 500,
  'maxComment': 200,
});

CanteenItem _item(
  int id, {
  String? name,
  String area = '西苑',
  String spot = '西老2层',
  String description = '招牌菜分量很足，价格实惠。',
  List<String> photos = const [],
  String? qr,
  CanteenRating rating = const CanteenRating(
    average: 4.5,
    count: 2,
    distribution: {1: 0, 2: 0, 3: 0, 4: 1, 5: 1},
  ),
  List<CanteenComment> comments = const [],
  int createdAt = 1765000000,
}) => CanteenItem(
  id: id,
  name: name ?? '$id号食堂',
  area: area,
  spot: spot,
  description: description,
  photos: photos,
  qr: qr,
  rating: rating,
  comments: comments,
  createdAt: createdAt,
);

CanteenUploadFile _upload(String name, {int size = 4}) => CanteenUploadFile(
  name: name,
  bytes: Uint8List.fromList(List<int>.filled(size, 1)),
  mimeType: canteenImageMimeTypeForName(name) ?? 'application/octet-stream',
);

class _FakeGateway implements CanteenGateway {
  CanteenMeta meta = _meta();
  List<CanteenItem> items = [_item(1), _item(2)];
  CanteenException? metaError;
  CanteenException? listError;
  CanteenException? rateError;
  CanteenException? commentError;
  CanteenException? submitError;
  Completer<void>? metaGate;
  Completer<void>? listGate;
  CanteenRating nextRating = const CanteenRating(
    average: 4.7,
    count: 3,
    distribution: {1: 0, 2: 0, 3: 0, 4: 1, 5: 2},
  );
  CanteenCommentResult? commentResult;
  CanteenReceipt receipt = const CanteenReceipt(
    id: 9,
    receipt: '已收到 · 编号 #9',
    message: '感谢分享！审核通过后就会出现在食堂列表里，无需再次提交。',
  );
  int metaCalls = 0;
  int listCalls = 0;
  int rateCalls = 0;
  int commentCalls = 0;
  int submitCalls = 0;
  bool closed = false;
  final listRequests = <Map<String, Object?>>[];
  final rateRequests = <Map<String, Object?>>[];
  final commentRequests = <Map<String, Object?>>[];
  final submitRequests = <Map<String, Object?>>[];

  @override
  Future<CanteenMeta> fetchMeta() async {
    metaCalls++;
    final gate = metaGate;
    if (gate != null) await gate.future;
    final error = metaError;
    if (error != null) throw error;
    return meta;
  }

  @override
  Future<CanteenListResult> fetchList({
    String query = '',
    String area = '',
    String spot = '',
    CanteenSort sort = CanteenSort.defaultOrder,
  }) async {
    listCalls++;
    listRequests.add({
      'query': query,
      'area': area,
      'spot': spot,
      'sort': sort.value,
    });
    final gate = listGate;
    if (gate != null) await gate.future;
    final error = listError;
    if (error != null) throw error;
    return CanteenListResult(total: items.length, items: items);
  }

  @override
  Future<CanteenRatingResult> rate({
    required int id,
    required int score,
    int? previous,
  }) async {
    rateCalls++;
    rateRequests.add({'id': id, 'score': score, 'previous': previous});
    final error = rateError;
    if (error != null) throw error;
    return CanteenRatingResult(id: id, rating: nextRating);
  }

  @override
  Future<CanteenCommentResult> addComment({
    required int id,
    required String text,
  }) async {
    commentCalls++;
    commentRequests.add({'id': id, 'text': text});
    final error = commentError;
    if (error != null) throw error;
    return commentResult ??
        CanteenCommentResult(
          id: id,
          comment: CanteenComment(
            id: 'c-new',
            text: text,
            createdAt: 1765000100,
          ),
          count: 1,
        );
  }

  @override
  Future<CanteenReceipt> submit({
    required String name,
    required String area,
    required String spot,
    required String description,
    required List<CanteenUploadFile> photos,
    CanteenUploadFile? qr,
  }) async {
    submitCalls++;
    submitRequests.add({
      'name': name,
      'area': area,
      'spot': spot,
      'description': description,
      'photos': photos,
      'qr': qr,
    });
    final error = submitError;
    if (error != null) throw error;
    return receipt;
  }

  @override
  void close() => closed = true;
}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.respond);

  final ResponseBody Function(RequestOptions options) respond;
  RequestOptions? last;
  bool closed = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    last = options;
    return respond(options);
  }

  @override
  void close({bool force = false}) => closed = true;
}

ResponseBody _jsonBody(Object body, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );

Future<void> _deleteTempDirectory(Directory directory) async {
  for (var attempt = 0; ; attempt++) {
    try {
      if (await directory.exists()) await directory.delete(recursive: true);
      return;
    } on FileSystemException {
      if (attempt >= 5) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;

  setUp(() async {
    await AppLog.resetForTesting();
    root = await Directory.systemTemp.createTemp('canteen_test_');
    AppDirectories.overrideForTesting(applicationDocuments: () async => root);
  });

  tearDown(() async {
    AppDirectories.resetForTesting();
    await AppLog.resetForTesting();
    await _deleteTempDirectory(root);
  });

  group('模型解析与序列化', () {
    test('meta 解析地点目录、限制与默认值，并可还原为缓存 JSON', () {
      final meta = _meta();
      expect(meta.total, 3);
      expect(meta.locations.map((entry) => entry.area), ['西苑', '中苑', '气象谷']);
      expect(meta.locations.first.spots.map((entry) => entry.name), [
        '西老1层',
        '西老2层',
        '西老3层',
        '西新1层',
        '西新2层',
      ]);
      expect(meta.locations.first.hasSpots, isTrue);
      expect(meta.locations.last.hasSpots, isFalse);
      expect(meta.maxPhotos, 6);
      expect(meta.maxPhotoBytes, 1024 * 1024);
      expect(meta.maxPhotoMb, 1);
      expect(meta.maxQrMb, 1);
      expect(meta.maxName, 30);
      expect(meta.maxDescription, 500);
      expect(meta.maxComment, 200);

      final restored = CanteenMeta.fromJson(meta.toJson());
      expect(restored.total, meta.total);
      expect(
        restored.locations.map((entry) => entry.area),
        meta.locations.map((entry) => entry.area),
      );
      expect(restored.locations.first.spots.last.name, '西新2层');

      final fallback = CanteenMeta.fromJson({
        'total': '2',
        'locations': [
          {'area': ' 西苑 ', 'count': '1', 'spots': 'bad'},
          'bad',
        ],
        'maxPhotos': 0,
        'maxPhotoBytes': -5,
        'maxQrBytes': 'x',
        'maxName': null,
      });
      expect(fallback.total, 2);
      expect(fallback.locations.single.area, '西苑');
      expect(fallback.locations.single.spots, isEmpty);
      expect(fallback.maxPhotos, 6);
      expect(fallback.maxPhotoBytes, 5 * 1024 * 1024);
      expect(fallback.maxQrBytes, 5 * 1024 * 1024);
      expect(fallback.maxName, 40);
      expect(fallback.maxDescription, 1000);
      expect(fallback.maxComment, 500);
    });

    test('食堂条目解析评分分布、评论与可选二维码，缺省字段安全降级', () {
      final item = CanteenItem.fromJson({
        'id': '12',
        'name': ' 西老麻辣香锅 ',
        'area': '西苑',
        'spot': '西老2层',
        'description': '好吃',
        'photos': ['uploads/2026/12/a.jpg', '', 12, 'uploads/2026/12/b.jpg'],
        'qr': 'uploads/2026/12/qr.png',
        'rating': {
          'average': '4.25',
          'count': '4',
          'distribution': {'1': 0, '2': 0, '3': '1', '4': 1, '5': 2},
        },
        'comments': [
          {
            'id': 'c1',
            'text': '不错',
            'createdAt': 1765000000,
            'updatedAt': null,
            'edited': false,
          },
          {
            'id': 'c2',
            'text': '编辑过的评论',
            'createdAt': '1765000010',
            'updatedAt': '1765000090',
            'edited': true,
          },
          'bad',
        ],
        'createdAt': 1764990000,
      });
      expect(item.id, 12);
      expect(item.name, '西老麻辣香锅');
      expect(item.locationLabel, '西苑 · 西老2层');
      expect(item.coverPhoto, 'uploads/2026/12/a.jpg');
      expect(item.photos, hasLength(3));
      expect(item.qr, 'uploads/2026/12/qr.png');
      expect(item.rating.average, 4.25);
      expect(item.rating.count, 4);
      expect(item.rating.distribution, {1: 0, 2: 0, 3: 1, 4: 1, 5: 2});
      expect(item.rating.scoreCount(5), 2);
      expect(item.rating.ratioOf(4), closeTo(0.25, 1e-9));
      expect(item.rating.ratioOf(1), 0);
      expect(item.comments, hasLength(2));
      expect(item.comments.last.edited, isTrue);
      expect(item.comments.last.effectiveAt, 1765000090);
      expect(item.commentsNewestFirst.map((entry) => entry.id), ['c2', 'c1']);
      expect(item.createdAt, 1764990000);

      final restored = CanteenItem.fromJson(item.toJson());
      expect(restored.toJson(), item.toJson());

      final minimal = CanteenItem.fromJson({
        'id': 3,
        'name': '只有名字',
        'area': '气象谷',
        'photos': 'bad',
        'qr': '',
        'comments': null,
        'rating': null,
      });
      expect(minimal.spot, '');
      expect(minimal.locationLabel, '气象谷');
      expect(minimal.coverPhoto, isNull);
      expect(minimal.qr, isNull);
      expect(minimal.comments, isEmpty);
      expect(minimal.rating.count, 0);
      expect(minimal.rating.ratioOf(5), 0);
      expect(minimal.description, '');
      expect(minimal.createdAt, 0);
    });

    test('列表、回执、评分结果与评论结果解析，缺失关键字段抛 FormatException', () {
      final list = CanteenListResult.fromJson({
        'total': '5',
        'items': [
          {'id': 1, 'name': 'A', 'area': '西苑'},
          null,
          {'id': 2, 'name': 'B', 'area': '中苑'},
        ],
      });
      expect(list.total, 5);
      expect(list.items.map((entry) => entry.id), [1, 2]);

      final listNoTotal = CanteenListResult.fromJson({
        'items': [
          {'id': 1, 'name': 'A', 'area': '西苑'},
        ],
      });
      expect(listNoTotal.total, 1);

      final receipt = CanteenReceipt.fromJson({
        'ok': true,
        'id': 7,
        'receipt': '',
        'message': '等待审核',
      });
      expect(receipt.receipt, '已收到 · 编号 #7');
      expect(receipt.message, '等待审核');

      final rating = CanteenRatingResult.fromJson({
        'ok': true,
        'id': 7,
        'rating': {
          'average': 3.5,
          'count': 2,
          'distribution': {'1': 0, '2': 0, '3': 1, '4': 1, '5': 0},
        },
      });
      expect(rating.id, 7);
      expect(rating.rating.average, 3.5);
      expect(
        () => CanteenRatingResult.fromJson({'id': 7}),
        throwsFormatException,
      );

      final comment = CanteenCommentResult.fromJson({
        'ok': true,
        'id': 7,
        'comment': {'id': 'c9', 'text': '好', 'createdAt': 100},
        'count': '3',
      });
      expect(comment.id, 7);
      expect(comment.comment.id, 'c9');
      expect(comment.count, 3);
      expect(
        () => CanteenCommentResult.fromJson({'id': 7, 'count': 1}),
        throwsFormatException,
      );
    });

    test('已评分映射只保留合法编号与 1–5 星', () {
      expect(canteenParseSavedRatings(null), isEmpty);
      expect(canteenParseSavedRatings('bad'), isEmpty);
      expect(
        canteenParseSavedRatings({
          '1': 5,
          '2': '3',
          '3': 0,
          '4': 6,
          'x': 2,
          '0': 4,
          '-1': 3,
          '5': 'bad',
        }),
        {1: 5, 2: 3},
      );
    });

    test('翻牌每日额度序列化与解析容错', () {
      expect(canteenFlipDayKey(DateTime(2026, 12, 16, 23, 59)), '2026-12-16');
      final quota = canteenParseFlipQuota({
        'version': 1,
        'day': '2026-12-16',
        'count': 3,
      });
      expect(quota?.day, '2026-12-16');
      expect(quota?.count, 3);
      final encoded = CanteenFlipQuota(
        day: quota!.day,
        count: quota.count,
      ).toJson();
      expect(canteenParseFlipQuota(encoded)?.count, 3);
      expect(canteenParseFlipQuota({'day': '2026-12-16', 'count': -1}), isNull);
      expect(canteenParseFlipQuota({'day': 'bad', 'count': 1}), isNull);
      expect(canteenParseFlipQuota([]), isNull);
    });

    test('离线快照序列化可还原并容错', () {
      final snapshot = CanteenSnapshot(
        meta: _meta(),
        items: [
          _item(1, photos: ['uploads/a.jpg']),
        ],
        total: 1,
        savedAt: DateTime.fromMillisecondsSinceEpoch(1765000000000),
      );
      final restored = CanteenSnapshot.fromJson(snapshot.toJson());
      expect(restored.meta?.locations, hasLength(3));
      expect(restored.items.single.photos, ['uploads/a.jpg']);
      expect(restored.total, 1);
      expect(restored.savedAt.millisecondsSinceEpoch, 1765000000000);

      final bare = CanteenSnapshot.fromJson({
        'items': [
          {'id': 2, 'name': 'B', 'area': '中苑'},
        ],
      });
      expect(bare.meta, isNull);
      expect(bare.total, 1);
      expect(bare.savedAt.millisecondsSinceEpoch, 0);
    });
  });

  group('地点搜索、提交校验与图片校验', () {
    test('地点搜索同时命中区域与细分地点，名称原样返回且空查询为空', () {
      final meta = _meta();
      expect(meta.search('  '), isEmpty);
      final west = meta.search('西');
      expect(west.map((hit) => '${hit.area}|${hit.spot}'), [
        '西苑|',
        '西苑|西老1层',
        '西苑|西老2层',
        '西苑|西老3层',
        '西苑|西新1层',
        '西苑|西新2层',
      ]);
      expect(west.first.isArea, isTrue);
      expect(west[2].isArea, isFalse);
      expect(west[2].label, '西老2层');
      expect(west[2].count, 1);
      expect(meta.search('西老').map((hit) => hit.spot), [
        '西老1层',
        '西老2层',
        '西老3层',
      ], reason: '每一层都作为独立地点参与搜索');

      final area = meta.search('气象');
      expect(area, hasLength(1));
      expect(area.single.area, '气象谷');
      expect(area.single.spot, '');
      expect(area.single.label, '气象谷');
      expect(meta.areaNamed('气象谷')?.hasSpots, isFalse);
      expect(meta.areaNamed('不存在'), isNull);
    });

    test('食堂提交校验按名称、地点、描述与照片数量给出中文提示', () {
      final meta = _meta();
      String? validate({
        String name = '测试食堂',
        String area = '西苑',
        String spot = '西老2层',
        String description = '很好吃',
        int photoCount = 1,
      }) => canteenValidateSubmission(
        meta: meta,
        name: name,
        area: area,
        spot: spot,
        description: description,
        photoCount: photoCount,
      );

      expect(validate(), isNull);
      expect(validate(name: '  '), '请填写食堂名称');
      expect(validate(name: 'a' * 31), '食堂名称不能超过 30 个字');
      expect(validate(area: ''), '请选择所在区域');
      expect(validate(area: '不存在'), '地点信息已更新，请重新选择');
      expect(validate(spot: ''), '请选择具体地点');
      expect(validate(spot: '西新1层'), isNull);
      expect(validate(area: '气象谷', spot: ''), isNull);
      expect(validate(area: '气象谷', spot: '多余'), '该区域无需选择细分地点');
      expect(validate(description: ' '), '请填写描述');
      expect(validate(description: 'a' * 501), '描述不能超过 500 个字');
      expect(validate(photoCount: 0), '请至少上传 1 张照片');
      expect(validate(photoCount: 7), '照片最多 6 张');
      expect(
        canteenValidateSubmission(
          meta: null,
          name: '校门口小吃',
          area: '东北门外',
          spot: '',
          description: '不错',
          photoCount: 1,
        ),
        isNull,
      );
      expect(
        canteenValidateSubmission(
          meta: null,
          name: '',
          area: '东北门外',
          spot: '',
          description: '不错',
          photoCount: 1,
        ),
        '请填写食堂名称',
      );
    });

    test('图片扩展名、MIME 与大小校验覆盖错误提示', () {
      expect(canteenImageExtension('a.JPG'), 'jpg');
      expect(canteenImageExtension('a.jpeg'), 'jpeg');
      expect(canteenImageExtension('a.webp'), 'webp');
      expect(canteenImageExtension('a.gif'), 'gif');
      expect(canteenImageExtension('a.png'), 'png');
      expect(canteenImageExtension('a.bmp'), isNull);
      expect(canteenImageExtension('noext'), isNull);
      expect(canteenImageExtension('trailing.'), isNull);
      expect(canteenImageMimeTypeForName('a.PNG'), 'image/png');
      expect(canteenImageMimeTypeForName('a.pdf'), isNull);

      expect(
        canteenValidateImageFile(name: 'a.heic', size: 10, maxBytes: 100),
        '“a.heic”不是支持的图片格式',
      );
      expect(
        canteenValidateImageFile(name: 'a.jpg', size: 0, maxBytes: 100),
        '“a.jpg”内容为空，请重新选择',
      );
      expect(
        canteenValidateImageFile(name: 'a.jpg', size: 101, maxBytes: 100),
        '“a.jpg”超过 1MB，请压缩后再试',
      );
      expect(
        canteenValidateImageFile(name: 'a.jpg', size: 100, maxBytes: 100),
        isNull,
      );
      expect(
        canteenValidateImageFile(
          name: 'q.bmp',
          size: 10,
          maxBytes: 100,
          qr: true,
        ),
        '二维码仅支持 JPG、PNG、WebP 或 GIF 图片',
      );
      expect(
        canteenValidateImageFile(
          name: 'q.png',
          size: 101,
          maxBytes: 100,
          qr: true,
        ),
        '二维码图片不能超过 1MB',
      );
      expect(
        canteenValidateImageFile(
          name: 'q.png',
          size: 0,
          maxBytes: 100,
          qr: true,
        ),
        '“q.png”内容为空，请重新选择',
      );
      expect(
        canteenValidateImageFile(
          name: 'q.png',
          size: 99,
          maxBytes: 100,
          qr: true,
        ),
        isNull,
      );
    });
  });

  group('随机翻牌、排序与时间格式', () {
    CanteenItem pickFor(CanteenItem? Function() pick) => pick()!;

    test('随机翻牌在候选多于一家时避开上一次结果，只剩一家时可重复', () {
      final pool = [_item(1), _item(2), _item(3)];
      final random = Random(7);
      int? lastId;
      var previous = -1;
      for (var i = 0; i < 30; i++) {
        final picked = pickFor(
          () => canteenPickRandomCanteen(pool, lastId: lastId, random: random),
        );
        expect(picked.id, isNot(previous));
        previous = picked.id;
        lastId = picked.id;
      }
      final single = [_item(8)];
      final first = canteenPickRandomCanteen(single, lastId: 8, random: random);
      final second = canteenPickRandomCanteen(
        single,
        lastId: 8,
        random: random,
      );
      expect(first?.id, 8);
      expect(second?.id, 8);
      expect(canteenPickRandomCanteen(const [], random: random), isNull);
      // 仅剩上次那一家被移出候选后，仍从剩余候选中抽取。
      final two = [_item(1), _item(2)];
      expect(canteenPickRandomCanteen(two, lastId: 1, random: random)?.id, 2);
      expect(canteenPickRandomCanteen(two, lastId: 1, random: random)?.id, 2);
    });

    test('排序方式与接口参数互转，未知值回退到推荐', () {
      expect(CanteenSort.defaultOrder.value, 'default');
      expect(CanteenSort.rating.value, 'rating');
      expect(CanteenSort.newest.value, 'newest');
      expect(CanteenSort.fromValue('rating'), CanteenSort.rating);
      expect(CanteenSort.fromValue('newest'), CanteenSort.newest);
      expect(CanteenSort.fromValue('unknown'), CanteenSort.defaultOrder);
      expect(CanteenSort.fromValue(null), CanteenSort.defaultOrder);
      expect(CanteenSort.values.map((entry) => entry.label), [
        '推荐',
        '评分最高',
        '最新',
      ]);
    });

    test('时间格式能处理绝对时间、相对时间与无效值', () {
      final timestamp =
          DateTime(2026, 12, 16, 20, 30).millisecondsSinceEpoch ~/ 1000;
      expect(canteenFormatDateTime(timestamp), '2026-12-16 20:30');
      expect(canteenFormatDateTime(0), '');
      expect(canteenFormatDateTime(-1), '');
      final now = DateTime(2026, 12, 16, 20, 30);
      expect(canteenFormatRelativeTime(timestamp + 10, now: now), '刚刚');
      expect(canteenFormatRelativeTime(timestamp - 5 * 60, now: now), '5 分钟前');
      expect(
        canteenFormatRelativeTime(timestamp - 3 * 3600, now: now),
        '3 小时前',
      );
      expect(
        canteenFormatRelativeTime(timestamp - 2 * 86400, now: now),
        '2 天前',
      );
      expect(
        canteenFormatRelativeTime(timestamp - 20 * 86400, now: now),
        '11.26',
      );
      expect(
        canteenFormatRelativeTime(
          DateTime(2025, 1, 2).millisecondsSinceEpoch ~/ 1000,
          now: now,
        ),
        '2025.01.02',
      );
      expect(canteenFormatRelativeTime(0), '');
    });

    test('相对时间在 30 秒内显示刚刚，超过一周且跨年显示年份', () {
      final now = DateTime(2026, 1, 1, 0, 0, 20);
      final time = DateTime(2026, 1, 1, 0, 0, 0).millisecondsSinceEpoch ~/ 1000;
      expect(canteenFormatRelativeTime(time, now: now), '刚刚');
      final laterNow = DateTime(2026, 1, 10, 12, 0);
      final earlier =
          DateTime(2025, 12, 31, 23, 0).millisecondsSinceEpoch ~/ 1000;
      expect(canteenFormatRelativeTime(earlier, now: laterNow), '2025.12.31');
    });
  });

  group('CanteenApi 客户端', () {
    late _RecordingAdapter adapter;
    late CanteenApi api;

    CanteenApi createApi(
      ResponseBody Function(RequestOptions options) respond,
    ) {
      adapter = _RecordingAdapter(respond);
      api = CanteenApi(
        dio: Dio()..httpClientAdapter = adapter,
        endpoint: 'https://example.test/canteen/api.php',
      );
      return api;
    }

    test('图片地址拼接相对路径、绝对地址与空路径', () {
      expect(
        canteenAssetUrl(
          'uploads/2026/12/a.jpg',
          baseUrl: 'https://rili.itbaike.cn/canteen/',
        ),
        'https://rili.itbaike.cn/canteen/uploads/2026/12/a.jpg',
      );
      expect(
        canteenAssetUrl(
          '/uploads/a.jpg',
          baseUrl: 'https://rili.itbaike.cn/canteen',
        ),
        'https://rili.itbaike.cn/canteen/uploads/a.jpg',
      );
      expect(
        canteenAssetUrl(
          'https://cdn.example.com/a.jpg',
          baseUrl: 'https://rili.itbaike.cn/canteen/',
        ),
        'https://cdn.example.com/a.jpg',
      );
      expect(canteenAssetUrl('  '), '');
    });

    test('meta 与 list 请求携带 action、筛选参数与 Bearer 令牌', () async {
      createApi((_) => _jsonBody(_meta().toJson()));
      final meta = await api.fetchMeta();
      expect(adapter.last!.method, 'GET');
      expect(adapter.last!.queryParameters, {'action': 'meta'});
      expect(
        adapter.last!.headers['Authorization'],
        'Bearer $kThirdPartyToken',
      );
      expect(adapter.last!.headers['Cookie'], isNull);
      expect(meta.locations.first.area, '西苑');

      createApi(
        (_) => _jsonBody({
          'total': 1,
          'items': [
            {'id': 1, 'name': '测试食堂', 'area': '西苑', 'spot': '西老2层'},
          ],
        }),
      );
      final list = await api.fetchList(
        query: ' 麻辣 ',
        area: ' 西苑 ',
        spot: ' 西老2层 ',
        sort: CanteenSort.rating,
      );
      expect(adapter.last!.queryParameters, {
        'action': 'list',
        'q': '麻辣',
        'area': '西苑',
        'spot': '西老2层',
        'sort': 'rating',
      });
      expect(list.total, 1);
      expect(list.items.single.name, '测试食堂');

      createApi((_) => _jsonBody({'total': 0, 'items': <Object?>[]}));
      await api.fetchList(spot: '西老2层');
      expect(adapter.last!.queryParameters, {
        'action': 'list',
        'sort': 'default',
      });
    });

    test('rate 提交 previous，修改评分时省略空 previous', () async {
      final body = {
        'ok': true,
        'id': 5,
        'rating': {
          'average': 4,
          'count': 1,
          'distribution': {'1': 0, '2': 0, '3': 0, '4': 1, '5': 0},
        },
      };
      createApi((_) => _jsonBody(body));
      final result = await api.rate(id: 5, score: 4, previous: 2);
      expect(adapter.last!.method, 'POST');
      expect(adapter.last!.queryParameters, {'action': 'rate'});
      expect(adapter.last!.data, {'id': 5, 'score': 4, 'previous': 2});
      expect(
        adapter.last!.headers['Content-Type'],
        contains('application/json'),
      );
      expect(result.rating.average, 4);

      await api.rate(id: 5, score: 5);
      expect(adapter.last!.data, {'id': 5, 'score': 5});
    });

    test('comment 提交 JSON 并解析评论结果', () async {
      createApi(
        (_) => _jsonBody({
          'ok': true,
          'id': 5,
          'comment': {
            'id': 'c1',
            'text': '真不错',
            'createdAt': 1765000000,
            'updatedAt': null,
            'edited': false,
          },
          'count': 2,
        }),
      );
      final result = await api.addComment(id: 5, text: '真不错');
      expect(adapter.last!.method, 'POST');
      expect(adapter.last!.queryParameters, {'action': 'comment'});
      expect(adapter.last!.data, {'id': 5, 'text': '真不错'});
      expect(result.comment.text, '真不错');
      expect(result.count, 2);
    });

    test('submit 使用 multipart，包含蜜罐 website、photos[] 与可选 qr', () async {
      createApi(
        (_) => _jsonBody({
          'ok': true,
          'id': 12,
          'receipt': '已收到 · 编号 #12',
          'message': '等待审核',
        }, status: 201),
      );
      final receipt = await api.submit(
        name: '测试食堂',
        area: '西苑',
        spot: '西老2层',
        description: '很好吃',
        photos: [_upload('a.jpg'), _upload('b.png')],
        qr: _upload('qr.png'),
      );
      expect(receipt.id, 12);
      expect(receipt.receipt, '已收到 · 编号 #12');
      expect(adapter.last!.method, 'POST');
      expect(adapter.last!.queryParameters, {'action': 'submit'});
      expect(
        adapter.last!.headers['Authorization'],
        'Bearer $kThirdPartyToken',
      );
      final form = adapter.last!.data as FormData;
      final fields = {for (final entry in form.fields) entry.key: entry.value};
      expect(fields, {
        'name': '测试食堂',
        'area': '西苑',
        'spot': '西老2层',
        'description': '很好吃',
        'website': '',
      });
      expect(form.files.map((entry) => entry.key), [
        'photos[]',
        'photos[]',
        'qr',
      ]);
      expect(form.files[0].value.filename, 'a.jpg');
      expect(form.files[0].value.contentType?.mimeType, 'image/jpeg');
      expect(form.files[1].value.contentType?.mimeType, 'image/png');
      expect(form.files[2].value.contentType?.mimeType, 'image/png');

      await api.submit(
        name: '无二维码',
        area: '气象谷',
        spot: '',
        description: '简单',
        photos: [_upload('a.webp')],
      );
      final noQrForm = adapter.last!.data as FormData;
      expect(noQrForm.files.map((entry) => entry.key), ['photos[]']);
      expect(noQrForm.files.single.value.contentType?.mimeType, 'image/webp');
    });

    test('服务端错误信息映射为 CanteenException，413 与非法 JSON 有兜底', () async {
      createApi((_) => _jsonBody({'error': '食堂名称不能为空'}, status: 400));
      await expectLater(
        api.fetchList(),
        throwsA(
          isA<CanteenException>()
              .having((error) => error.message, 'message', '食堂名称不能为空')
              .having((error) => error.statusCode, 'statusCode', 400),
        ),
      );

      createApi((_) => _jsonBody({'error': '请求太频繁，请稍后再试'}, status: 429));
      await expectLater(
        api.addComment(id: 1, text: 'hi'),
        throwsA(
          isA<CanteenException>().having(
            (error) => error.message,
            'message',
            '请求太频繁，请稍后再试',
          ),
        ),
      );

      createApi((_) => ResponseBody.fromString('', 413));
      await expectLater(
        api.submit(
          name: 'a',
          area: 'b',
          spot: '',
          description: 'c',
          photos: [_upload('a.jpg')],
        ),
        throwsA(
          isA<CanteenException>()
              .having((error) => error.message, 'message', '上传内容过大，请减少照片或压缩后重试')
              .having((error) => error.statusCode, 'statusCode', 413),
        ),
      );

      createApi(
        (_) => ResponseBody.fromString(
          'not json',
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        ),
      );
      await expectLater(
        api.fetchMeta(),
        throwsA(
          isA<CanteenException>().having(
            (error) => error.message,
            'message',
            '服务器返回格式不正确',
          ),
        ),
      );

      createApi((_) => _jsonBody({'unexpected': true}));
      await expectLater(
        api.rate(id: 1, score: 5),
        throwsA(
          isA<CanteenException>().having(
            (error) => error.message,
            'message',
            '服务器返回格式不正确',
          ),
        ),
      );
    });

    test('网络错误映射为中文提示且保留状态码为空', () async {
      adapter = _RecordingAdapter(
        (options) => throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionTimeout,
        ),
      );
      api = CanteenApi(
        dio: Dio()..httpClientAdapter = adapter,
        endpoint: 'https://example.test/canteen/api.php',
      );
      await expectLater(
        api.fetchMeta(),
        throwsA(
          isA<CanteenException>()
              .having((error) => error.message, 'message', '请求超时，请稍后重试')
              .having((error) => error.statusCode, 'statusCode', isNull),
        ),
      );

      adapter = _RecordingAdapter(
        (options) => throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        ),
      );
      api = CanteenApi(
        dio: Dio()..httpClientAdapter = adapter,
        endpoint: 'https://example.test/canteen/api.php',
      );
      await expectLater(
        api.fetchList(),
        throwsA(
          isA<CanteenException>().having(
            (error) => error.message,
            'message',
            '网络不可用，请检查网络后重试',
          ),
        ),
      );
    });

    test('close 不关闭外部注入的 Dio', () {
      final adapter = _RecordingAdapter((_) => _jsonBody({}));
      final injected = Dio()..httpClientAdapter = adapter;
      final client = CanteenApi(
        dio: injected,
        endpoint: 'https://example.test/api.php',
      );
      client.close();
      expect(adapter.closed, isFalse);
    });
  });

  group('CanteenStore 读写与降级', () {
    test('快照与本机评分可读写往返', () async {
      final meta = _meta();
      final items = [
        _item(1, photos: ['uploads/a.jpg']),
        _item(2),
      ];
      await CanteenStore.saveSnapshot(meta, items, 2);
      final snapshot = await CanteenStore.readSnapshot();
      expect(snapshot, isNotNull);
      expect(snapshot!.meta?.locations.first.spots.first.name, '西老1层');
      expect(snapshot.items.map((entry) => entry.id), [1, 2]);
      expect(snapshot.total, 2);
      expect(snapshot.savedAt.millisecondsSinceEpoch, greaterThan(0));

      await CanteenStore.saveSavedRatings({1: 5, 2: 3});
      expect(await CanteenStore.readSavedRatings(), {1: 5, 2: 3});

      await CanteenStore.saveFlipQuota(
        const CanteenFlipQuota(day: '2026-12-16', count: 3),
      );
      final quota = await CanteenStore.readFlipQuota();
      expect(quota?.day, '2026-12-16');
      expect(quota?.count, 3);
    });

    test('文件缺失、损坏或存储不可用时安全降级', () async {
      expect(await CanteenStore.readSnapshot(), isNull);
      expect(await CanteenStore.readSavedRatings(), isEmpty);
      expect(await CanteenStore.readFlipQuota(), isNull);

      final dir = Directory('${root.path}${Platform.pathSeparator}canteen');
      await dir.create(recursive: true);
      await File('${dir.path}${Platform.pathSeparator}cache.json')
          .writeAsString('{bad');
      await File('${dir.path}${Platform.pathSeparator}ratings.json')
          .writeAsString('[]');
      await File('${dir.path}${Platform.pathSeparator}flip_quota.json')
          .writeAsString('{"day":"bad","count":2}');
      expect(await CanteenStore.readSnapshot(), isNull);
      expect(await CanteenStore.readSavedRatings(), isEmpty);
      expect(await CanteenStore.readFlipQuota(), isNull);

      await File('${dir.path}${Platform.pathSeparator}cache.json')
          .writeAsString('[]');
      expect(await CanteenStore.readSnapshot(), isNull);

      AppDirectories.overrideForTesting(
        applicationDocuments: () async =>
            throw const FileSystemException('no dir'),
      );
      await expectLater(
        CanteenStore.saveSnapshot(_meta(), const [], 0).then((_) => true),
        completion(isTrue),
      );
      await expectLater(
        CanteenStore.saveSavedRatings({1: 4}).then((_) => true),
        completion(isTrue),
      );
      await expectLater(
        CanteenStore.saveFlipQuota(
          const CanteenFlipQuota(day: '2026-12-16', count: 1),
        ).then((_) => true),
        completion(isTrue),
      );
      expect(await CanteenStore.readSnapshot(), isNull);
      expect(await CanteenStore.readSavedRatings(), isEmpty);
      expect(await CanteenStore.readFlipQuota(), isNull);
    });
  });

  group('CanteenController 状态管理', () {
    late _FakeGateway gateway;
    late CanteenController controller;
    late Map<int, int> storedRatings;
    late List<Map<int, int>> writtenRatings;
    late List<Map<String, Object?>> writtenSnapshots;
    late DateTime now;
    late CanteenFlipQuota? storedQuota;
    CanteenSnapshot? snapshot;

    setUp(() {
      gateway = _FakeGateway();
      storedRatings = {2: 3};
      writtenRatings = [];
      writtenSnapshots = [];
      now = DateTime(2026, 12, 16, 12);
      storedQuota = null;
      snapshot = null;
      controller = CanteenController(
        gateway: gateway,
        readSnapshot: () async => snapshot,
        writeSnapshot: (meta, items, total) async {
          writtenSnapshots.add({'meta': meta, 'items': items, 'total': total});
        },
        readRatings: () async => Map<int, int>.of(storedRatings),
        writeRatings: (ratings) async {
          writtenRatings.add(Map<int, int>.of(ratings));
          storedRatings = Map<int, int>.of(ratings);
        },
        readFlipQuota: () async => storedQuota,
        writeFlipQuota: (quota) async {
          storedQuota = quota;
        },
        random: Random(11),
        now: () => now,
        searchDebounce: Duration.zero,
      );
    });

    tearDown(() {
      controller.dispose();
    });

    test('ensureStarted 先展示离线快照与已评分，再联网刷新并写回缓存', () async {
      snapshot = CanteenSnapshot(
        meta: _meta(),
        items: [_item(99, name: '离线旧食堂')],
        total: 1,
        savedAt: DateTime(2026, 12, 1),
      );
      gateway.metaGate = Completer<void>();
      gateway.listGate = Completer<void>();
      final starting = controller.ensureStarted();
      await Future<void>.delayed(Duration.zero);
      expect(controller.items.map((item) => item.name), ['离线旧食堂']);
      expect(controller.ratingOf(2), 3);
      expect(controller.loading, isTrue);
      // 重复调用合流到同一次启动。
      final second = controller.ensureStarted();
      gateway.metaGate!.complete();
      gateway.listGate!.complete();
      await Future.wait([starting, second]);
      expect(controller.loading, isFalse);
      expect(controller.meta, isNotNull);
      expect(controller.items.map((item) => item.id), [1, 2]);
      expect(controller.total, 2);
      expect(gateway.metaCalls, 1);
      expect(gateway.listCalls, 1);
      expect(writtenSnapshots, isNotEmpty);
      expect((writtenSnapshots.last['items'] as List).length, 2);

      await controller.ensureStarted();
      expect(gateway.listCalls, 1);
    });

    test('刷新失败时保留已有列表并记录中文错误', () async {
      await controller.ensureStarted();
      expect(controller.items, hasLength(2));
      gateway.listError = const CanteenException('服务暂时不可用', statusCode: 500);
      gateway.metaError = const CanteenException('无法连接服务器');
      await controller.refresh();
      expect(controller.items.map((item) => item.id), [1, 2]);
      expect(controller.error, '服务暂时不可用');
      expect(controller.metaError, '无法连接服务器');
      expect(controller.loading, isFalse);

      gateway.listError = null;
      gateway.metaError = null;
      await controller.refresh();
      expect(controller.error, isNull);
      expect(controller.metaError, isNull);
    });

    test('没有缓存且首次刷新失败时给出错误与空列表', () async {
      gateway.listError = const CanteenException('网络不可用，请检查网络后重试');
      gateway.metaError = const CanteenException('网络不可用，请检查网络后重试');
      await controller.ensureStarted();
      expect(controller.items, isEmpty);
      expect(controller.error, '网络不可用，请检查网络后重试');
      expect(controller.meta, isNull);
      expect(controller.metaError, '网络不可用，请检查网络后重试');
      await expectLater(
        controller.ensureMeta(),
        throwsA(
          isA<CanteenException>().having(
            (error) => error.message,
            'message',
            '网络不可用，请检查网络后重试',
          ),
        ),
      );
    });

    test('地点筛选、排序与清空筛选更新请求参数并重置翻牌', () async {
      await controller.ensureStarted();
      expect(controller.locationLabel, '全部地点');
      expect(controller.hasActiveFilters, isFalse);
      final resetBefore = controller.flipResetVersion;
      final first = controller.pickFlipItem();
      expect(first, isNotNull);
      expect(controller.flipItemId, first!.id);

      await controller.setLocation('西苑', '西老2层');
      expect(controller.area, '西苑');
      expect(controller.spot, '西老2层');
      expect(controller.locationLabel, '西苑 · 西老2层');
      expect(controller.hasActiveFilters, isTrue);
      expect(controller.flipItemId, isNull);
      expect(controller.flipResetVersion, greaterThan(resetBefore));
      expect(gateway.listRequests.last, {
        'query': '',
        'area': '西苑',
        'spot': '西老2层',
        'sort': 'default',
      });

      await controller.setLocation('西苑', '');
      expect(controller.spot, '');
      expect(controller.locationLabel, '西苑');
      expect(gateway.listRequests.last['spot'], '');

      await controller.setSort(CanteenSort.rating);
      expect(controller.sort, CanteenSort.rating);
      expect(gateway.listRequests.last['sort'], 'rating');

      await controller.setQuery('  麻辣  ');
      await Future<void>.delayed(Duration.zero);
      expect(controller.query, '麻辣');
      expect(gateway.listRequests.last['query'], '麻辣');

      await controller.clearFilters();
      expect(controller.query, '');
      expect(controller.area, '');
      expect(controller.spot, '');
      expect(controller.sort, CanteenSort.defaultOrder);
      expect(controller.hasActiveFilters, isFalse);
      expect(gateway.listRequests.last, {
        'query': '',
        'area': '',
        'spot': '',
        'sort': 'default',
      });
    });

    test('搜索输入防抖合并连续输入，并在清空后立即请求', () async {
      final debounceGateway = _FakeGateway();
      final debounceController = CanteenController(
        gateway: debounceGateway,
        readSnapshot: () async => null,
        writeSnapshot: (meta, items, total) async {},
        readRatings: () async => {},
        writeRatings: (ratings) async {},
        readFlipQuota: () async => null,
        writeFlipQuota: (quota) async {},
        searchDebounce: const Duration(milliseconds: 30),
      );
      addTearDown(debounceController.dispose);
      await debounceController.ensureStarted();
      final baseCalls = debounceGateway.listCalls;
      await debounceController.setQuery('西');
      await debounceController.setQuery('西老');
      expect(debounceGateway.listCalls, baseCalls);
      expect(debounceController.query, '西老');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(debounceGateway.listCalls, baseCalls + 1);
      expect(debounceGateway.listRequests.last['query'], '西老');
      await debounceController.clearQuery();
      expect(debounceGateway.listCalls, baseCalls + 2);
      expect(debounceGateway.listRequests.last['query'], '');
      expect(debounceController.query, '');
    });

    test('评分带上 previous，成功后只更新对应食堂评分并保存本机已评分', () async {
      await controller.ensureStarted();
      await controller.rate(1, 5);
      expect(gateway.rateRequests.last, {
        'id': 1,
        'score': 5,
        'previous': null,
      });
      expect(controller.ratingOf(1), 5);
      expect(controller.itemById(1)!.rating.average, 4.7);
      expect(controller.itemById(1)!.rating.count, 3);
      expect(controller.itemById(2)!.rating.average, 4.5);
      expect(storedRatings, {2: 3, 1: 5});
      expect(writtenRatings.last, {2: 3, 1: 5});
      expect(controller.ratingBusy, isFalse);

      await controller.rate(1, 2);
      expect(gateway.rateRequests.last, {'id': 1, 'score': 2, 'previous': 5});
      expect(controller.ratingOf(1), 2);
      expect(storedRatings[1], 2);

      gateway.rateError = const CanteenException(
        '评分过于频繁，请稍后再试',
        statusCode: 429,
      );
      await expectLater(
        controller.rate(2, 4),
        throwsA(
          isA<CanteenException>().having(
            (error) => error.message,
            'message',
            '评分过于频繁，请稍后再试',
          ),
        ),
      );
      expect(controller.ratingOf(2), 3);
      expect(storedRatings[2], 3);
      expect(controller.ratingBusy, isFalse);

      await expectLater(
        controller.rate(2, 9),
        throwsA(
          isA<CanteenException>().having(
            (error) => error.message,
            'message',
            '评分必须为 1 到 5 星',
          ),
        ),
      );
      expect(gateway.rateCalls, 3);
    });

    test('评论发布成功插到最前面并去重，空评论不请求', () async {
      gateway.items = [
        _item(
          1,
          comments: [
            const CanteenComment(id: 'c1', text: '旧评论', createdAt: 100),
          ],
        ),
      ];
      await controller.ensureStarted();
      await expectLater(
        controller.addComment(1, '   '),
        throwsA(
          isA<CanteenException>().having(
            (error) => error.message,
            'message',
            '请先写点评论内容',
          ),
        ),
      );
      expect(gateway.commentCalls, 0);

      await controller.addComment(1, '  新评论  ');
      expect(gateway.commentRequests.last, {'id': 1, 'text': '新评论'});
      expect(controller.itemById(1)!.comments.map((entry) => entry.id), [
        'c-new',
        'c1',
      ]);
      expect(controller.itemById(1)!.comments.first.text, '新评论');
      expect(controller.commentBusy, isFalse);

      gateway.commentResult = CanteenCommentResult(
        id: 1,
        comment: const CanteenComment(id: 'c-new', text: '新评论', createdAt: 100),
        count: 1,
      );
      await controller.addComment(1, '新评论');
      expect(controller.itemById(1)!.comments.map((entry) => entry.id), [
        'c-new',
        'c1',
      ]);

      gateway.commentError = const CanteenException(
        '评论包含敏感内容',
        statusCode: 400,
      );
      await expectLater(
        controller.addComment(1, '再来一条'),
        throwsA(
          isA<CanteenException>().having(
            (error) => error.message,
            'message',
            '评论包含敏感内容',
          ),
        ),
      );
      expect(controller.itemById(1)!.comments.map((entry) => entry.id), [
        'c-new',
        'c1',
      ]);
      expect(controller.commentBusy, isFalse);
    });

    test('提交转发内容与图片并返回回执，失败包装为中文异常', () async {
      await controller.ensureStarted();
      final photos = [_upload('a.jpg'), _upload('b.png')];
      final qr = _upload('qr.png');
      final receipt = await controller.submit(
        name: ' 新食堂 ',
        area: '气象谷',
        spot: '',
        description: ' 不错 ',
        photos: photos,
        qr: qr,
      );
      expect(receipt.receipt, '已收到 · 编号 #9');
      expect(gateway.submitRequests.last['name'], ' 新食堂 ');
      expect(gateway.submitRequests.last['area'], '气象谷');
      expect(gateway.submitRequests.last['photos'], photos);
      expect(gateway.submitRequests.last['qr'], qr);

      gateway.submitError = const CanteenException('蜜罐校验失败', statusCode: 400);
      await expectLater(
        controller.submit(
          name: '新食堂',
          area: '气象谷',
          spot: '',
          description: '不错',
          photos: photos,
        ),
        throwsA(
          isA<CanteenException>().having(
            (error) => error.message,
            'message',
            '蜜罐校验失败',
          ),
        ),
      );
    });

    test('每日最多翻 4 次，候选不足 4 家允许重复，筛选不返还额度且跨天重置', () async {
      await controller.ensureStarted();
      expect(controller.flipRemaining, kCanteenDailyFlipLimit);
      expect(controller.flipLimitReached, isFalse);

      int? previous;
      for (var i = 1; i <= kCanteenDailyFlipLimit; i++) {
        final picked = controller.pickFlipItem();
        expect(picked, isNotNull);
        expect(picked!.id, isNot(previous));
        previous = picked.id;
        expect(controller.flipItemId, picked.id);
        expect(controller.lastFlipItemId, picked.id);
        expect(controller.flipRemaining, kCanteenDailyFlipLimit - i);
        await Future<void>.delayed(Duration.zero);
        expect(storedQuota?.day, '2026-12-16');
        expect(storedQuota?.count, i);
      }
      expect(controller.flipLimitReached, isTrue);
      final lastId = controller.flipItemId;
      expect(controller.pickFlipItem(), isNull);
      expect(controller.flipItemId, lastId);

      // 切换筛选会重置卡片展示，但不会返还今天的翻牌额度。
      await controller.setLocation('西苑', '西老2层');
      expect(controller.flipResetVersion, greaterThan(0));
      expect(controller.flipRemaining, 0);
      expect(controller.pickFlipItem(), isNull);

      now = DateTime(2026, 12, 17, 0, 1);
      expect(controller.flipRemaining, kCanteenDailyFlipLimit);
      final next = controller.pickFlipItem();
      expect(next, isNotNull);
      await Future<void>.delayed(Duration.zero);
      expect(storedQuota?.day, '2026-12-17');
      expect(storedQuota?.count, 1);
    });

    test('候选不足 4 家时 4 次额度内重复抽取同一家', () async {
      gateway.items = [_item(7, name: '唯一食堂')];
      await controller.ensureStarted();
      expect(controller.items.map((item) => item.id), [7]);
      for (var i = 1; i <= kCanteenDailyFlipLimit; i++) {
        expect(controller.pickFlipItem()?.id, 7);
        expect(controller.flipRemaining, kCanteenDailyFlipLimit - i);
      }
      expect(controller.pickFlipItem(), isNull);
    });

    test('当天已翻次数跨重启保留，昨天的额度自动失效', () async {
      storedQuota = const CanteenFlipQuota(day: '2026-12-16', count: 3);
      await controller.ensureStarted();
      expect(controller.flipRemaining, 1);
      expect(controller.pickFlipItem(), isNotNull);
      expect(controller.flipRemaining, 0);
      expect(controller.pickFlipItem(), isNull);

      storedQuota = const CanteenFlipQuota(day: '2026-12-15', count: 4);
      final restarted = CanteenController(
        gateway: gateway,
        readSnapshot: () async => snapshot,
        writeSnapshot: (meta, items, total) async {},
        readRatings: () async => const {},
        writeRatings: (ratings) async {},
        readFlipQuota: () async => storedQuota,
        writeFlipQuota: (quota) async => storedQuota = quota,
        random: Random(3),
        now: () => now,
        searchDebounce: Duration.zero,
      );
      addTearDown(restarted.dispose);
      await restarted.ensureStarted();
      expect(restarted.flipRemaining, kCanteenDailyFlipLimit);
      expect(restarted.pickFlipItem(), isNotNull);
    });

    test('翻牌额度读写异常时降级为内存计数', () async {
      final failing = CanteenController(
        gateway: gateway,
        readSnapshot: () async => null,
        writeSnapshot: (meta, items, total) async {},
        readRatings: () async => const {},
        writeRatings: (ratings) async {},
        readFlipQuota: () async =>
            throw const FileSystemException('read failed'),
        writeFlipQuota: (quota) async =>
            throw const FileSystemException('write failed'),
        random: Random(5),
        now: () => now,
        searchDebounce: Duration.zero,
      );
      addTearDown(failing.dispose);
      await failing.ensureStarted();
      expect(failing.items, isNotEmpty);
      expect(failing.flipRemaining, kCanteenDailyFlipLimit);
      expect(failing.pickFlipItem(), isNotNull);
      expect(failing.flipRemaining, kCanteenDailyFlipLimit - 1);
      await Future<void>.delayed(Duration.zero);
    });

    test('注入网关在 dispose 时不关闭', () {
      final fake = _FakeGateway();
      final injected = CanteenController(gateway: fake);
      injected.dispose();
      expect(fake.closed, isFalse);
    });
  });

  group('页面交互', () {
    testWidgets('翻牌点击翻出随机结果，连续点击不重复，筛选重置后翻回正面', (tester) async {
      final items = [_item(1, name: '一食堂'), _item(2, name: '二食堂')];
      var lastId = 0;
      CanteenItem pick() {
        final next = items.firstWhere((item) => item.id != lastId);
        lastId = next.id;
        return next;
      }

      var resetVersion = 0;
      late StateSetter setOuterState;
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setOuterState = setState;
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    CanteenFlipCard(
                      items: items,
                      resetVersion: resetVersion,
                      remaining: 4,
                      onPick: pick,
                      onOpen: (_) {},
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      expect(find.text('今天吃什么？'), findsOneWidget);
      expect(find.text('点击翻牌'), findsOneWidget);
      expect(find.text('今日剩余 4 次'), findsOneWidget);

      await tester.tap(find.text('今天吃什么？'));
      await tester.pumpAndSettle();
      expect(find.text('一食堂'), findsOneWidget);
      expect(find.text('点击翻牌'), findsNothing);

      await tester.tap(find.bySemanticsLabel(RegExp('已翻到 一食堂')));
      await tester.pumpAndSettle();
      expect(find.text('二食堂'), findsOneWidget);
      expect(find.text('一食堂'), findsNothing);

      setOuterState(() => resetVersion++);
      await tester.pumpAndSettle();
      expect(find.text('今天吃什么？'), findsOneWidget);
      expect(find.text('二食堂'), findsNothing);
      expect(find.text('今日剩余 4 次'), findsOneWidget);
    });

    testWidgets('翻牌次数用完后正面提示明天再来且不再抽取', (tester) async {
      final items = [_item(1, name: '一食堂')];
      var picks = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                CanteenFlipCard(
                  items: items,
                  resetVersion: 0,
                  remaining: 0,
                  onPick: () {
                    picks++;
                    return items.first;
                  },
                  onOpen: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('今天的翻牌用完了'), findsOneWidget);
      expect(find.text('明天再来'), findsOneWidget);
      expect(find.text('今天吃什么？'), findsNothing);
      await tester.tap(find.text('今天的翻牌用完了'));
      await tester.pumpAndSettle();
      expect(picks, 0);
      expect(find.text('一食堂'), findsNothing);
    });

    testWidgets('额度用完后再点结果卡片会翻回正面用尽态', (tester) async {
      final items = [_item(1, name: '一食堂')];
      var remaining = 1;
      late StateSetter setOuterState;
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setOuterState = setState;
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    CanteenFlipCard(
                      items: items,
                      resetVersion: 0,
                      remaining: remaining,
                      onPick: () {
                        if (remaining <= 0) return null;
                        setOuterState(() => remaining--);
                        return items.first;
                      },
                      onOpen: (_) {},
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('今天吃什么？'));
      await tester.pumpAndSettle();
      expect(find.text('一食堂'), findsOneWidget);
      expect(find.text('今日翻牌次数已用完，明天再来'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel(RegExp('已翻到 一食堂')));
      await tester.pumpAndSettle();
      expect(find.text('今天的翻牌用完了'), findsOneWidget);
      expect(find.text('一食堂'), findsNothing);
    });

    testWidgets('地点选择面板按区域分页并支持搜索，提交模式必须选到具体地点', (tester) async {
      CanteenLocationSelection? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    picked = await showCanteenLocationPicker(
                      context: context,
                      meta: _meta(),
                      selectedArea: '',
                      selectedSpot: '',
                      allowAll: false,
                    );
                  },
                  child: const Text('打开地点'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开地点'));
      await tester.pumpAndSettle();
      expect(find.text('选择食堂地点'), findsOneWidget);
      expect(find.text('西苑 (2)'), findsOneWidget);
      // 提交模式不提供“全部地点”和“整个区域”。
      expect(find.text('全部地点'), findsNothing);
      expect(find.text('整个西苑'), findsNothing);
      expect(find.text('西老2层'), findsOneWidget);

      await tester.tap(find.text('西老2层'));
      await tester.pumpAndSettle();
      expect(picked?.area, '西苑');
      expect(picked?.spot, '西老2层');
      expect(picked?.label, '西苑 · 西老2层');

      await tester.tap(find.text('打开地点'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '气象');
      await tester.pumpAndSettle();
      expect(find.text('气象谷'), findsOneWidget);
      await tester.tap(find.text('气象谷'));
      await tester.pumpAndSettle();
      expect(picked?.area, '气象谷');
      expect(picked?.spot, '');
      expect(picked?.label, '气象谷');
    });

    testWidgets('筛选面板提供全部地点、整个区域和细分地点', (tester) async {
      CanteenLocationSelection? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    picked = await showCanteenLocationPicker(
                      context: context,
                      meta: _meta(),
                      selectedArea: '',
                      selectedSpot: '',
                      allowAll: true,
                    );
                  },
                  child: const Text('打开筛选'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开筛选'));
      await tester.pumpAndSettle();
      expect(find.text('按地点筛选'), findsOneWidget);
      expect(find.text('全部地点'), findsOneWidget);
      expect(find.text('整个西苑'), findsOneWidget);

      await tester.tap(find.text('整个西苑'));
      await tester.pumpAndSettle();
      expect(picked?.area, '西苑');
      expect(picked?.spot, '');

      await tester.tap(find.text('打开筛选'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('全部地点'));
      await tester.pumpAndSettle();
      expect(picked?.area, '');
      expect(picked?.label, '全部地点');
    });

    testWidgets('主页加载列表，地点筛选与搜索会把参数传给控制器', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final gateway = _FakeGateway();
      final controller = CanteenController(
        gateway: gateway,
        readSnapshot: () async => null,
        writeSnapshot: (meta, items, total) async {},
        readRatings: () async => {},
        writeRatings: (ratings) async {},
        readFlipQuota: () async => null,
        writeFlipQuota: (quota) async {},
        searchDebounce: Duration.zero,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: CanteenPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('今天吃什么？'), findsOneWidget);
      expect(find.text('1号食堂'), findsOneWidget);
      expect(find.text('2号食堂'), findsOneWidget);
      expect(find.text('共 2 家已通过审核'), findsOneWidget);

      await tester.tap(find.text('全部地点'));
      await tester.pumpAndSettle();
      expect(find.text('按地点筛选'), findsOneWidget);
      await tester.tap(find.text('西老2层'));
      await tester.pumpAndSettle();
      expect(controller.area, '西苑');
      expect(controller.spot, '西老2层');
      expect(gateway.listRequests.last['area'], '西苑');
      expect(gateway.listRequests.last['spot'], '西老2层');

      await tester.enterText(find.byType(TextField).first, '麻辣');
      await tester.pumpAndSettle();
      expect(controller.query, '麻辣');
      expect(gateway.listRequests.last['query'], '麻辣');

      await tester.tap(find.text('评分最高'));
      await tester.pumpAndSettle();
      expect(controller.sort, CanteenSort.rating);
      expect(gateway.listRequests.last['sort'], 'rating');

      await tester.tap(find.text('清空筛选').first);
      await tester.pumpAndSettle();
      expect(controller.area, '');
      expect(controller.query, '');
      expect(controller.sort, CanteenSort.defaultOrder);
      expect(find.text('全部地点'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });

    testWidgets('主页在加载失败与空列表时给出重试和推荐入口', (tester) async {
      final gateway = _FakeGateway()
        ..listError = const CanteenException('网络不可用，请检查网络后重试')
        ..metaError = const CanteenException('网络不可用，请检查网络后重试');
      final controller = CanteenController(
        gateway: gateway,
        readSnapshot: () async => null,
        writeSnapshot: (meta, items, total) async {},
        readRatings: () async => {},
        writeRatings: (ratings) async {},
        readFlipQuota: () async => null,
        writeFlipQuota: (quota) async {},
        searchDebounce: Duration.zero,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: CanteenPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('网络不可用，请检查网络后重试'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);

      gateway
        ..listError = null
        ..metaError = null
        ..items = [];
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.text('还没有同学分享食堂'), findsOneWidget);
      expect(find.text('推荐食堂'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });

    testWidgets('详情页点星评分带上本机上一次评分，发布评论后清空输入并显示新评论', (tester) async {
      final gateway = _FakeGateway();
      gateway.items = [
        _item(
          1,
          name: '一食堂',
          comments: [
            const CanteenComment(
              id: 'c1',
              text: '以前的评论',
              createdAt: 1765000000,
            ),
          ],
        ),
      ];
      final controller = CanteenController(
        gateway: gateway,
        readSnapshot: () async => null,
        writeSnapshot: (meta, items, total) async {},
        readRatings: () async => {1: 3},
        writeRatings: (ratings) async {},
        readFlipQuota: () async => null,
        writeFlipQuota: (quota) async {},
        searchDebounce: Duration.zero,
      );
      await controller.ensureStarted();
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: CanteenDetailPage(controller: controller, itemId: 1),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('一食堂'), findsWidgets);
      expect(find.text('招牌菜分量很足，价格实惠。'), findsOneWidget);

      final fourStar = find.bySemanticsLabel('评 4 星');
      await tester.ensureVisible(fourStar);
      await tester.pumpAndSettle();
      await tester.tap(fourStar);
      await tester.pumpAndSettle();
      expect(gateway.rateRequests.last, {'id': 1, 'score': 4, 'previous': 3});
      expect(controller.ratingOf(1), 4);
      expect(find.text('已评 4 星'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '真的好吃');
      await tester.tap(find.byTooltip('发布评论'));
      await tester.pumpAndSettle();
      expect(gateway.commentRequests.last, {'id': 1, 'text': '真的好吃'});
      expect(controller.itemById(1)!.comments.first.text, '真的好吃');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        '',
      );

      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.text('真的好吃'), findsOneWidget);
      expect(find.text('以前的评论'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });

    testWidgets('推荐页校验空表单，并可在提交面板选择具体地点', (tester) async {
      final gateway = _FakeGateway();
      final controller = CanteenController(
        gateway: gateway,
        readSnapshot: () async => null,
        writeSnapshot: (meta, items, total) async {},
        readRatings: () async => {},
        writeRatings: (ratings) async {},
        readFlipQuota: () async => null,
        writeFlipQuota: (quota) async {},
        searchDebounce: Duration.zero,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: CanteenSubmitPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('推荐食堂'), findsOneWidget);
      expect(find.text('匿名提交'), findsOneWidget);

      await tester.tap(find.text('匿名提交'));
      await tester.pump();
      expect(find.text('请填写食堂名称'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(0), '校门口小吃');
      await tester.tap(find.text('请选择区域和具体地点'));
      await tester.pumpAndSettle();
      expect(find.text('选择食堂地点'), findsOneWidget);
      await tester.tap(find.text('气象谷 (1)'));
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      await tester.tap(find.text('气象谷').last);
      await tester.pumpAndSettle();
      expect(find.text('气象谷'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(1), '便宜又好吃');
      await tester.tap(find.text('匿名提交'));
      await tester.pumpAndSettle();
      expect(find.text('请至少上传 1 张照片'), findsOneWidget);
      expect(gateway.submitCalls, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });
  });
}
