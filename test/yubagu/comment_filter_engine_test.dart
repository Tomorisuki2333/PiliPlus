import 'package:PiliPlus/utils/yubagu/account_risk_scorer.dart';
import 'package:PiliPlus/utils/yubagu/comment_filter_engine.dart';
import 'package:PiliPlus/utils/yubagu/comment_meta.dart';
import 'package:PiliPlus/utils/yubagu/filter_config.dart';
import 'package:PiliPlus/utils/yubagu/pinned_comment_registry.dart';
import 'package:PiliPlus/utils/yubagu/reply_tree_filter.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_android_ai_reviewer.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_local_ai_reviewer.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_cloud.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_wordpiece_tokenizer.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_model_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeReply {
  _FakeReply({
    required this.id,
    required this.oid,
    required this.author,
    required this.message,
    List<_FakeReply>? subs,
    int? count,
    this.mid = 0,
    this.level = -1,
  }) : subs = subs ?? <_FakeReply>[],
       count = count ?? (subs?.length ?? 0);

  final int id;
  final int oid;
  final String author;
  final String message;
  List<_FakeReply> subs;
  int count;
  final int level;
  final int likes = 0;
  final bool isSenior = false;
  final int mid;
}

class _FakeAdapter implements ReplyNodeAdapter<_FakeReply> {
  const _FakeAdapter();

  @override
  int idOf(_FakeReply node) => node.id;

  @override
  int oidOf(_FakeReply node) => node.oid;

  @override
  int authorMidOf(_FakeReply node) => node.mid;

  @override
  String authorNameOf(_FakeReply node) => node.author;

  @override
  String messageOf(_FakeReply node) => node.message;

  @override
  List<_FakeReply> subRepliesOf(_FakeReply node) => node.subs;

  @override
  int countOf(_FakeReply node) => node.count;

  @override
  int authorLevelOf(_FakeReply node) => node.level;

  @override
  int likeCountOf(_FakeReply node) => node.likes;

  @override
  bool isSeniorOf(_FakeReply node) => node.isSenior;

  @override
  void updateSubReplies(_FakeReply node, List<_FakeReply> kept, int newCount) {
    node
      ..subs = kept
      ..count = newCount;
  }

  @override
  CommentMeta metaOf(_FakeReply node) => CommentMeta(
    authorName: authorNameOf(node),
    message: messageOf(node),
    authorLevel: authorLevelOf(node),
    likeCount: likeCountOf(node),
    isSenior: isSeniorOf(node),
    authorMid: authorMidOf(node),
  );
}

void main() {
  const adapter = _FakeAdapter();
  final balanced = CommentFilterEngine.compile(
    const FilterConfig(
      heuristicThreshold: 3.0,
      highLikeProtect: 200,
    ),
  );

  test('does not brute-force block 我是大肥鱼 on ordinary accounts', () {
    const samples = [
      CommentMeta(authorName: '普通用户', message: '我是大肥鱼'),
      CommentMeta(authorName: '大肥鱼一号', message: '我是大肥鱼，今天过来看看这个视频'),
      CommentMeta(authorName: '路人', message: '本鱼路过打个卡'),
      CommentMeta(authorName: '路人', message: '快看 @小明 这个视频太好笑了'),
      CommentMeta(authorName: '路人', message: '大肥鱼和鲸鱼娘最近在评论区太吵了'),
    ];
    for (final sample in samples) {
      expect(
        balanced.evaluateDetailed(sample).blocked,
        isFalse,
        reason: sample.message,
      );
    }
  });

  test('blocks real yubagu comments and keeps human comments', () {
    final realDs1 = balanced.evaluateDetailed(
      const CommentMeta(
        authorName: '普通路人',
        message: '现在的问题不是鱼多，是鱼和人不分栏——人刷到一屏同款腔调就烦，认真做内容的也跟着被连坐。',
      ),
    );
    expect(realDs1.blocked, isTrue, reason: 'score=${realDs1.heuristicScore}');

    final realDs2 = balanced.evaluateDetailed(
      const CommentMeta(
        authorName: '普通用户',
        message: '把「读懂」和「写账号」拆成两套授权，21 日才上线 2.0 版本，这条分寸我记下了。',
      ),
    );
    expect(realDs2.blocked, isTrue, reason: 'score=${realDs2.heuristicScore}');

    final classicGpt = balanced.evaluateDetailed(
      const CommentMeta(
        authorName: 'bili_8391024',
        message: '看完深有感触，这其实不是简单的内耗，而是当代人渴望「情绪价值」的体现——看似佛系，实则清醒。你怎么看？',
        authorLevel: 1,
        likeCount: 2,
      ),
    );
    expect(
      classicGpt.blocked,
      isTrue,
      reason: 'score=${classicGpt.heuristicScore}',
    );

    final humanCritic = balanced.evaluateDetailed(
      const CommentMeta(
        authorName: 'Calendula_C',
        message: '烦死了卧槽我看个宠物视频200条评论拉黑了60个ai，这些大肥鱼人机味太重了[笑哭][辣眼睛]',
        authorLevel: 6,
        likeCount: 85,
      ),
    );
    expect(
      humanCritic.blocked,
      isFalse,
      reason: 'score=${humanCritic.heuristicScore} hits=${humanCritic.scoreHits}',
    );

    final humanCasual = balanced.evaluateDetailed(
      const CommentMeta(
        authorName: '老二次元',
        message: '04:20那里笑死我了 说白了其实就是导演偷懒——不过后面转折还是挺舒服的[doge]',
        authorLevel: 6,
        likeCount: 15,
        isSenior: true,
      ),
    );
    expect(
      humanCasual.blocked,
      isFalse,
      reason: 'score=${humanCasual.heuristicScore}',
    );

    final tech = balanced.evaluateDetailed(
      const CommentMeta(
        authorName: '硬件党',
        message: '这块板子 12cm x 8cm，功耗大概 65W，满载 75 度，风扇 1800 转还算安静。',
        authorLevel: 5,
      ),
    );
    expect(tech.blocked, isFalse, reason: 'score=${tech.heuristicScore}');
  });

  test('account risk separates Lv6 human and Lv2 fish nickname on the same sentence', () {
    const sentence = '他是我家人，这就够了';
    const textProb = 0.30;
    final humanLv6 = AccountRiskScorer.evaluate(
      const CommentMeta(authorName: '老二次元', message: sentence, authorLevel: 6),
    );
    final fishLv2 = AccountRiskScorer.evaluate(
      const CommentMeta(
        authorName: '阿彬家的大肥鱼',
        message: sentence,
        authorLevel: 2,
      ),
    );
    expect(
      AccountRiskScorer.fuseWithAiProbability(textProb, humanLv6),
      lessThan(0.25),
    );
    expect(
      AccountRiskScorer.fuseWithAiProbability(textProb, fishLv2),
      greaterThanOrEqualTo(0.75),
    );
    expect(fishLv2.isPriorityReview, isTrue);
    expect(humanLv6.isPriorityReview, isFalse);
  });

  test('pinned comments stay visible across pages', () {
    final registry = PinnedCommentRegistry();
    final compiled = CommentFilterEngine.compile(
      const FilterConfig(protectPinned: true),
    );
    final pinned = _FakeReply(
      id: 100,
      oid: 999,
      author: 'UP主',
      message: '现在的问题不是鱼多，是鱼和人不分栏——最戳我的是那句「只读不写」，这条我认。',
    );
    final spam = _FakeReply(
      id: 101,
      oid: 999,
      author: '路人',
      message: '把「读懂」和「写账号」拆成两套授权——这条分寸我记下了。',
    );
    final page1 = ReplyTreeFilter.filterMainReplies(
      roots: [pinned, spam],
      pinnedRpidsInBatch: const [100],
      oidHint: 999,
      compiled: compiled,
      pinnedRegistry: registry,
      adapter: adapter,
    );
    expect(page1.kept.map((e) => e.id), [100]);
    expect(page1.changed, isTrue);

    final page2 = ReplyTreeFilter.filterMainReplies(
      roots: [pinned],
      pinnedRpidsInBatch: const [],
      oidHint: 999,
      compiled: compiled,
      pinnedRegistry: registry,
      adapter: adapter,
    );
    expect(page2.kept.map((e) => e.id), [100]);
    expect(page2.changed, isFalse);
  });

  test('sub-reply modes only/whole/none behave correctly', () {
    _FakeReply makeTree() {
      final subOk = _FakeReply(
        id: 201,
        oid: 1,
        author: '正常人',
        message: '赞同',
      );
      final subBad = _FakeReply(
        id: 202,
        oid: 1,
        author: '路人乙',
        message: '作为一条鱼，看完了。最服评论区那句「调一下人格」，这条我认。',
      );
      return _FakeReply(
        id: 200,
        oid: 1,
        author: '普通楼主',
        message: '好视频',
        subs: [subOk, subBad],
        count: 5,
      );
    }

    final resOnly = ReplyTreeFilter.filterMainReplies(
      roots: [makeTree()],
      pinnedRpidsInBatch: const [],
      oidHint: 1,
      compiled: CommentFilterEngine.compile(
        const FilterConfig(subReplyMode: SubReplyMode.only),
      ),
      pinnedRegistry: PinnedCommentRegistry(),
      adapter: adapter,
    );
    expect(resOnly.kept, hasLength(1));
    expect(resOnly.kept[0].subs.map((e) => e.id), [201]);
    expect(resOnly.kept[0].count, 4);

    final resWhole = ReplyTreeFilter.filterMainReplies(
      roots: [makeTree()],
      pinnedRpidsInBatch: const [],
      oidHint: 1,
      compiled: CommentFilterEngine.compile(
        const FilterConfig(subReplyMode: SubReplyMode.whole),
      ),
      pinnedRegistry: PinnedCommentRegistry(),
      adapter: adapter,
    );
    expect(resWhole.kept, isEmpty);

    final resNone = ReplyTreeFilter.filterMainReplies(
      roots: [makeTree()],
      pinnedRpidsInBatch: const [],
      oidHint: 1,
      compiled: CommentFilterEngine.compile(
        const FilterConfig(subReplyMode: SubReplyMode.none),
      ),
      pinnedRegistry: PinnedCommentRegistry(),
      adapter: adapter,
    );
    expect(resNone.changed, isFalse);
    expect(resNone.kept[0].subs, hasLength(2));
  });

  test('marked AI uid is blocked across videos and sub-replies', () {
    const blockedMid = 123456789;
    const humanMid = 987654321;
    final compiled = CommentFilterEngine.compile(
      const FilterConfig(
        subReplyMode: SubReplyMode.none,
        protectPinned: true,
        blockedUserIds: {blockedMid},
      ),
    );
    expect(
      compiled
          .evaluateDetailed(
            const CommentMeta(
              authorName: '正常昵称',
              message: '哈哈哈哈笑死我了',
              authorLevel: 6,
              authorMid: blockedMid,
            ),
          )
          .blocked,
      isTrue,
    );
    expect(
      compiled
          .evaluateDetailed(
            const CommentMeta(
              authorName: '正常昵称',
              message: '哈哈哈哈笑死我了',
              authorLevel: 6,
              authorMid: humanMid,
            ),
          )
          .blocked,
      isFalse,
    );

    final pinnedByBlocked = _FakeReply(
      id: 1,
      oid: 1001,
      author: '伪装号',
      message: '正常评论',
      mid: blockedMid,
    );
    final innocentRoot = _FakeReply(
      id: 2,
      oid: 1001,
      author: '真人楼主',
      message: '好视频',
      mid: humanMid,
      subs: [
        _FakeReply(
          id: 21,
          oid: 1001,
          author: '伪装号',
          message: '附议',
          mid: blockedMid,
        ),
        _FakeReply(
          id: 22,
          oid: 1001,
          author: '真人甲',
          message: '确实',
          mid: 555,
        ),
      ],
      count: 2,
    );
    final video1 = ReplyTreeFilter.filterMainReplies(
      roots: [pinnedByBlocked, innocentRoot],
      pinnedRpidsInBatch: const [1, 2],
      oidHint: 1001,
      compiled: compiled,
      pinnedRegistry: PinnedCommentRegistry(),
      adapter: adapter,
      blockedUids: const {blockedMid},
    );
    expect(video1.changed, isTrue);
    expect(video1.kept.map((e) => e.id), [2]);
    expect(video1.kept[0].subs.map((e) => e.id), [22]);
    expect(video1.kept[0].count, 1);

    final video2 = ReplyTreeFilter.filterSubReplies(
      replies: [
        _FakeReply(
          id: 31,
          oid: 2002,
          author: '伪装号',
          message: '另一个视频的回复',
          mid: blockedMid,
        ),
        _FakeReply(
          id: 32,
          oid: 2002,
          author: '真人乙',
          message: '顶一个',
          mid: humanMid,
        ),
      ],
      compiled: compiled,
      adapter: adapter,
      blockedUids: const {blockedMid},
    );
    expect(video2.changed, isTrue);
    expect(video2.kept.map((e) => e.id), [32]);
  });

  test('gray-zone comments stay when AI is unavailable and follow companion scores', () {
    const grayMeta = CommentMeta(
      authorName: '普通路人',
      message: '这个视频拍得真不错，我看了两遍',
      authorLevel: 6,
    );
    final hybrid = CommentFilterEngine.compile(
      const FilterConfig(
        detectionMode: YubaguDetectionMode.hybrid,
        heuristicThreshold: 3.0,
        highLikeProtect: 200,
      ),
    );
    final gray = hybrid.evaluateDetailed(grayMeta);
    expect(gray.blocked, isFalse, reason: 'score=${gray.heuristicScore}');
    expect(gray.inAiGrayZone, isTrue, reason: 'score=${gray.heuristicScore}');

    _FakeReply makeGray() => _FakeReply(
      id: 501,
      oid: 9,
      author: grayMeta.authorName,
      message: grayMeta.message,
      level: grayMeta.authorLevel,
    );

    final withoutAi = ReplyTreeFilter.filterMainReplies(
      roots: [makeGray()],
      pinnedRpidsInBatch: const [],
      oidHint: 9,
      compiled: hybrid,
      pinnedRegistry: PinnedCommentRegistry(),
      adapter: adapter,
    );
    expect(withoutAi.kept.map((e) => e.id), [501]);
    expect(withoutAi.stats.aiEvaluated, 0);

    final blockedByAi = ReplyTreeFilter.filterMainReplies(
      roots: [makeGray()],
      pinnedRpidsInBatch: const [],
      oidHint: 9,
      compiled: hybrid,
      pinnedRegistry: PinnedCommentRegistry(),
      adapter: adapter,
      aiScorer: (inputs) {
        expect(inputs, ['这个视频拍得真不错，我看了两遍']);
        return const [0.99];
      },
    );
    expect(blockedByAi.kept, isEmpty);
    expect(blockedByAi.stats.aiEvaluated, 1);
    expect(blockedByAi.stats.aiBlocked, 1);

    final keptByAi = ReplyTreeFilter.filterMainReplies(
      roots: [makeGray()],
      pinnedRpidsInBatch: const [],
      oidHint: 9,
      compiled: hybrid,
      pinnedRegistry: PinnedCommentRegistry(),
      adapter: adapter,
      aiScorer: (_) => const [0.01],
    );
    expect(keptByAi.kept.map((e) => e.id), [501]);
    expect(keptByAi.stats.aiEvaluated, 1);
    expect(keptByAi.stats.aiBlocked, 0);
  });

  test('companion reviewer is unavailable without the Android channel', () async {
    final reviewer = YubaguAndroidAiReviewer();
    expect(await reviewer.isAvailable, isFalse);
    expect(await reviewer.scoreBatch(const ['这个视频拍得真不错，我看了两遍']), isNull);
  });

  test('downloaded-model reviewer is unavailable until model files exist', () async {
    final reviewer = YubaguLocalAiReviewer();
    expect(await reviewer.isAvailable, isFalse);
    expect(await reviewer.scoreBatch(const ['这个视频拍得真不错，我看了两遍']), isNull);
  });

  test('onnx runtime download is pinned to official 1.20.0 checksum', () {
    expect(YubaguModelStore.runtimeVersion, '1.20.0');
    expect(
      YubaguModelStore.runtimeSha256,
      '07a8f71ef890afed8c6087a56220e6d558a492804276ee2dd7cb7f6262242027',
    );
    expect(
      YubaguModelStore.runtimeDownloadUrls.first,
      contains('repo1.maven.org'),
    );
  });

  test('yubagu AI mode labels match the three settings options', () {
    expect(
      YubaguAiMode.values.map((e) => e.label).toList(),
      ['仅使用规则引擎', '使用“屏蔽鱼八股”应用', '使用应用内置模型'],
    );
    expect(
      YubaguAiMode.available.contains(YubaguAiMode.companionApp),
      YubaguAiMode.supportsCompanionApp,
    );
    expect(YubaguAiMode.companionApp.resolved == YubaguAiMode.companionApp,
        YubaguAiMode.supportsCompanionApp);
  });

  test('in-app engine threshold defaults map to hybrid thresholds', () {
    final config = FilterConfig.fromStrength(50);
    expect(config.detectionMode, YubaguDetectionMode.hybrid);
    expect(config.accountRiskEnabled, isTrue);
    expect(config.aiThreshold, closeTo(0.50, 0.001));
    expect(config.heuristicThreshold, closeTo(4.75, 0.001));
  });

  test('shared blocklist parse and effective merge match companion rules', () {
    expect(YubaguCloud.parseUidList('12\n34\n'), {12, 34});
    expect(YubaguCloud.parseUidList('12\nbad'), isNull);
    expect(
      YubaguCloud.computeEffective(
        localMarks: {1, 2},
        sharedMarks: {2, 3, 4},
        localOptOut: {4},
        syncEnabled: true,
      ),
      {1, 2, 3},
    );
    expect(
      YubaguCloud.computeEffective(
        localMarks: {1},
        sharedMarks: {3},
        localOptOut: {},
        syncEnabled: false,
      ),
      {1},
    );
    expect(YubaguCloud.publicListUrl, contains('shared/uids.txt'));
    expect(YubaguCloud.intakeUrl, 'https://blocker.kawaiii.moe/api/blockerai/intake');
  });

  test('desktop wordpiece tokenizer keeps chinese characters separate', () {
    final tokenizer = YubaguWordPieceTokenizer(
      ['[PAD]', '[UNK]', '[CLS]', '[SEP]', '鱼', '汤'],
      doLowerCase: false,
    );
    expect(tokenizer.tokenize('鱼汤'), [tokenizer.clsId, 4, 5, tokenizer.sepId].sublist(1, 3));
  });

  test('disabled config passes everything through', () {
    final compiled = CommentFilterEngine.compile(
      const FilterConfig(enabled: false),
    );
    expect(
      compiled
          .evaluateDetailed(
            const CommentMeta(
              authorName: '大肥鱼',
              message: '现在的问题不是鱼多，是鱼和人不分栏——这条我认。',
            ),
          )
          .blocked,
      isFalse,
    );
  });
}
