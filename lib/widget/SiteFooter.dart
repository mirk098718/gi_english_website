import 'package:flutter/material.dart';
import 'package:gi_english_website/class/BusinessInfo.dart';
import 'package:gi_english_website/util/AppLanguage.dart';
import 'package:gi_english_website/util/AppRoutes.dart';
import 'package:gi_english_website/util/MenuUtil.dart';
import 'package:gi_english_website/util/Palette.dart';
import 'package:gi_english_website/widget/GleamMark.dart';
import 'package:go_router/go_router.dart';

/// PC와 모바일 하단에 사업자 정보와 약관 링크를 같이 보여 준다.
class SiteFooter extends StatelessWidget {
  final bool compact;

  const SiteFooter({Key? key, this.compact = false}) : super(key: key);

  BusinessListing _listing(BuildContext context) {
    final path = GoRouter.maybeOf(context)?.state.uri.path ?? '/';
    return BusinessInfo.forPath(path);
  }

  @override
  Widget build(BuildContext context) {
    if (compact) return _compact(context);
    return _wide(context);
  }

  Widget _wide(BuildContext context) {
    final listing = _listing(context);
    return Container(
      width: double.infinity,
      color: Palette.grey900,
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 2,
            color: Palette.secondary,
            margin: const EdgeInsets.only(bottom: 20),
          ),
          const GleamMark(height: 36, lightPlate: true),
          const SizedBox(height: 16),
          Text(
            tr(context, '글림교육'),
            style: const TextStyle(
              color: Palette.white,
              fontFamily: 'NotoSansKR',
              fontWeight: FontWeight.w600,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Gleam Education',
            style: TextStyle(
              color: Palette.grey400,
              fontFamily: 'NotoSansKR',
              fontWeight: FontWeight.w500,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            tr(context, listing.footerBlock),
            style: const TextStyle(
              color: Palette.grey400,
              fontFamily: 'NotoSansKR',
              fontWeight: FontWeight.normal,
              fontSize: 13,
              height: 1.7,
            ),
          ),
          const SizedBox(height: 16),
          const PolicyLinks(compact: false),
          const SizedBox(height: 20),
          Text(
            tr(context, 'Copyright ⓒ 글림교육'),
            style: const TextStyle(
              color: Palette.grey500,
              fontFamily: 'NotoSansKR',
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _compact(BuildContext context) {
    final listing = _listing(context);
    return Container(
      width: double.infinity,
      color: Palette.grey900,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        children: [
          Text(
            tr(context, listing.compactBlock),
            textAlign: TextAlign.center,
            softWrap: true,
            style: const TextStyle(
              color: Palette.grey300,
              fontFamily: 'NotoSansKR',
              fontWeight: FontWeight.w400,
              fontSize: 11,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 6),
          const PolicyLinks(compact: true),
        ],
      ),
    );
  }
}

class PolicyLinks extends StatelessWidget {
  final bool compact;
  final Color? color;

  const PolicyLinks({Key? key, this.compact = false, this.color})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final linkColor = color ?? (compact ? Palette.grey300 : Palette.grey300);
    final style = TextStyle(
      color: linkColor,
      fontFamily: 'NotoSansKR',
      fontSize: compact ? 11 : 13,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
      decorationColor: linkColor,
    );
    return Wrap(
      alignment: compact ? WrapAlignment.center : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      runSpacing: 4,
      children: [
        _link(context, '이용약관', AppRoutes.terms, style),
        Text('·', style: style.copyWith(decoration: TextDecoration.none)),
        _link(context, '개인정보처리방침', AppRoutes.privacy, style),
        Text('·', style: style.copyWith(decoration: TextDecoration.none)),
        _link(context, '취소·환불 규정', AppRoutes.refund, style),
      ],
    );
  }

  Widget _link(
    BuildContext context,
    String label,
    String route,
    TextStyle style,
  ) {
    return InkWell(
      onTap: () => MenuUtil.go(context, route),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(tr(context, label), style: style),
      ),
    );
  }
}
