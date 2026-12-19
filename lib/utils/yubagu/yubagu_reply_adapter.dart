import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/utils/yubagu/comment_meta.dart';
import 'package:PiliPlus/utils/yubagu/reply_tree_filter.dart';
import 'package:fixnum/fixnum.dart';

final class YubaguReplyAdapter implements ReplyNodeAdapter<ReplyInfo> {
  const YubaguReplyAdapter();

  @override
  int idOf(ReplyInfo node) => node.id.toInt();

  @override
  int oidOf(ReplyInfo node) => node.oid.toInt();

  @override
  int authorMidOf(ReplyInfo node) => node.mid.toInt();

  @override
  String authorNameOf(ReplyInfo node) {
    if (node.hasMemberV2() && node.memberV2.basic.name.isNotEmpty) {
      return node.memberV2.basic.name;
    }
    return node.member.name;
  }

  @override
  int authorLevelOf(ReplyInfo node) {
    if (node.hasMemberV2() && node.memberV2.basic.hasLevel()) {
      return node.memberV2.basic.level.toInt();
    }
    if (node.hasMember() && node.member.hasLevel()) {
      return node.member.level.toInt();
    }
    return -1;
  }

  @override
  int likeCountOf(ReplyInfo node) => node.like.toInt();

  @override
  bool isSeniorOf(ReplyInfo node) {
    if (node.hasMemberV2() && node.memberV2.senior.isSeniorMember == 1) {
      return true;
    }
    return node.hasMember() && node.member.isSeniorMember == 1;
  }

  @override
  String messageOf(ReplyInfo node) => node.content.message;

  @override
  List<ReplyInfo> subRepliesOf(ReplyInfo node) => node.replies;

  @override
  int countOf(ReplyInfo node) => node.count.toInt();

  @override
  void updateSubReplies(ReplyInfo node, List<ReplyInfo> kept, int newCount) {
    node.replies
      ..clear()
      ..addAll(kept);
    node.count = Int64(newCount);
  }

  @override
  CommentMeta metaOf(ReplyInfo node) => CommentMeta(
    authorName: authorNameOf(node),
    message: messageOf(node),
    authorLevel: authorLevelOf(node),
    likeCount: likeCountOf(node),
    isSenior: isSeniorOf(node),
    authorMid: authorMidOf(node),
  );
}
