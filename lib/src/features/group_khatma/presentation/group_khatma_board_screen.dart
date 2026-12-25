import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/utils/arabic_text_utils.dart';
import '../../../core/widgets/fatimid_decorations.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/zekrni_header.dart';
import '../data/group_khatma_repository.dart';
import '../data/group_khatma_store.dart';
import '../data/khatma_backend.dart';
import '../data/khatma_link_service.dart';
import '../domain/group_khatma_models.dart';

/// لوحة الختمة الجماعية: شبكة الثلاثين جزء، الحجز والإلغاء، والتقدم المشترك.
class GroupKhatmaBoardScreen extends StatefulWidget {
  const GroupKhatmaBoardScreen({
    super.key,
    required this.code,
    required this.repository,
    required this.store,
  });

  final String code;
  final GroupKhatmaRepository repository;
  final GroupKhatmaStore store;

  @override
  State<GroupKhatmaBoardScreen> createState() => _GroupKhatmaBoardScreenState();
}

class _GroupKhatmaBoardScreenState extends State<GroupKhatmaBoardScreen> {
  bool _busy = false;
  bool _loading = true;
  String? _setupError;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    final error = await widget.repository.ensureReady();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _setupError = error;
    });
  }

  String get _code => widget.code.toUpperCase();
  String? _savedSummary;

  /// نحفظ ملخص التقدم محليًا لشاشة القائمة، مرة واحدة لكل تغيير فعلي.
  void _maybeSaveSummary(GroupKhatma khatma, KhatmaProgress progress) {
    final key =
        '${khatma.code}|${khatma.title}|${progress.doneCount}|${progress.claimedCount}';
    if (key == _savedSummary) return;
    _savedSummary = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.store.saveSummary(
        code: khatma.code,
        title: khatma.title,
        doneCount: progress.doneCount,
        claimedCount: progress.claimedCount,
      );
    });
  }

  /// الاسم بيتسأل مرة واحدة؛ وممكن نوصل للوحة من لينك دعوة قبل ما نعرفه.
  Future<String?> _ensureName() async {
    final existing = widget.store.displayName;
    if (existing.isNotEmpty) return existing;
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(
          'اسمك في الختمة',
          style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(hintText: 'مثال: عبدالرحمن'),
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return null;
    await widget.store.setDisplayName(name);
    return name;
  }

  Future<void> _claim(int fromJuz, int toJuz) async {
    if (_busy) return;
    final name = await _ensureName();
    if (name == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.repository.claimRange(
        code: _code,
        fromJuz: fromJuz,
        toJuz: toJuz,
        name: name,
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      _snack('تم حجز ${_rangeText(fromJuz, toJuz)}. ربنا يتقبل.');
    } on KhatmaRangeTakenException catch (error) {
      if (!mounted) return;
      _snack(error.message);
    } on KhatmaException catch (error) {
      if (!mounted) return;
      _snack(error.message);
    } catch (_) {
      if (!mounted) return;
      _snack('تعذر الحجز. تأكد من الاتصال بالإنترنت.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setDone(KhatmaPart part, bool done) async {
    try {
      await widget.repository.setPartDone(
        code: _code,
        juz: part.juz,
        done: done,
      );
      if (!mounted) return;
      HapticFeedback.selectionClick();
      _snack(
        done
            ? 'تسلمت ${juzLabel(part.juz)} ✓'
            : 'رجعت ${juzLabel(part.juz)} لغير المقروء',
      );
    } on KhatmaException catch (error) {
      if (!mounted) return;
      _snack(error.message);
    } catch (_) {
      if (!mounted) return;
      _snack('تعذر التحديث. تأكد من الاتصال بالإنترنت.');
    }
  }

  Future<void> _release(KhatmaPart part) async {
    try {
      await widget.repository.releasePart(code: _code, juz: part.juz);
      if (!mounted) return;
      _snack('تم إلغاء حجز ${juzLabel(part.juz)}.');
    } on KhatmaException catch (error) {
      if (!mounted) return;
      _snack(error.message);
    } catch (_) {
      if (!mounted) return;
      _snack('تعذر إلغاء الحجز. تأكد من الاتصال بالإنترنت.');
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w600,
            ),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  String _rangeText(int from, int to) => from == to
      ? juzLabel(from)
      : 'الأجزاء من ${kJuzNames[from - 1]} إلى ${kJuzNames[to - 1]}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const LoadingView();
    }
    if (_setupError != null) {
      return _ErrorBody(
        message: _setupError!,
        onBack: () => Navigator.of(context).maybePop(),
      );
    }
    return StreamBuilder<GroupKhatma?>(
      stream: widget.repository.watchKhatma(_code),
      builder: (context, khatmaSnapshot) {
        if (khatmaSnapshot.hasError) {
          return _ErrorBody(
            message: _friendlyError(khatmaSnapshot.error),
            onBack: () => Navigator.of(context).maybePop(),
          );
        }
        if (!khatmaSnapshot.hasData && !khatmaSnapshot.hasError) {
          return const LoadingView();
        }
        final khatma = khatmaSnapshot.data;
        if (khatma == null) {
          return _ErrorBody(
            message: 'مفيش ختمة بالكود $_code.',
            onBack: () => Navigator.of(context).maybePop(),
          );
        }
        return StreamBuilder<Map<int, KhatmaPart>>(
          stream: widget.repository.watchParts(_code),
          builder: (context, partsSnapshot) {
            final parts = partsSnapshot.data ?? const <int, KhatmaPart>{};
            return StreamBuilder<List<KhatmaMember>>(
              stream: widget.repository.watchMembers(_code),
              builder: (context, membersSnapshot) {
                final members = membersSnapshot.data ?? const <KhatmaMember>[];
                final progress = KhatmaProgress(
                  parts: parts,
                  memberCount: members.isEmpty
                      ? (parts.values.map((p) => p.uid).toSet().length)
                      : members.length,
                );
                _maybeSaveSummary(khatma, progress);
                return _BoardBody(
                  khatma: khatma,
                  progress: progress,
                  members: members,
                  myUid: widget.repository.uid,
                  busy: _busy,
                  onClaim: (from, to) => _claim(from, to),
                  onToggleDone: _setDone,
                  onRelease: _release,
                  onShare: () => SharePlus.instance.share(
                    ShareParams(text: KhatmaLinkService.shareMessage(khatma)),
                  ),
                  onCopyCode: () async {
                    await Clipboard.setData(ClipboardData(text: khatma.code));
                    if (context.mounted) _snack('تم نسخ الكود ${khatma.code}');
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

String _friendlyError(Object? error) {
  if (error is KhatmaException) return error.message;
  return 'تعذر تحميل الختمة. تأكد من الاتصال بالإنترنت.';
}

class _BoardBody extends StatelessWidget {
  const _BoardBody({
    required this.khatma,
    required this.progress,
    required this.members,
    required this.myUid,
    required this.busy,
    required this.onClaim,
    required this.onToggleDone,
    required this.onRelease,
    required this.onShare,
    required this.onCopyCode,
  });

  final GroupKhatma khatma;
  final KhatmaProgress progress;
  final List<KhatmaMember> members;
  final String myUid;
  final bool busy;
  final void Function(int from, int to) onClaim;
  final void Function(KhatmaPart part, bool done) onToggleDone;
  final void Function(KhatmaPart part) onRelease;
  final VoidCallback onShare;
  final VoidCallback onCopyCode;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final myRanges = progress.rangesOf(myUid);

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        ZekrniHeader(
          title: khatma.title,
          subtitle: khatma.hasDedication
              ? khatma.dedication
              : 'ختمة جماعية · كود ${khatma.code}',
          trailing: IconButton.filledTonal(
            tooltip: 'رجوع',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_forward_rounded),
          ),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ProgressHero(progress: progress, isDark: isDark),
                  if (progress.isComplete) ...[
                    const SizedBox(height: 12),
                    _CompletedBanner(isDark: isDark),
                  ],
                  const SizedBox(height: 14),
                  _CodeCard(
                    code: khatma.code,
                    isDark: isDark,
                    onCopy: onCopyCode,
                    onShare: onShare,
                  ),
                  const SizedBox(height: 18),
                  _SectionTitle(
                    text: 'الأجزاء الثلاثون',
                    isDark: isDark,
                    trailing: Text(
                      '${ArabicTextUtils.toArabicDigits(progress.claimedCount)} محجوز · '
                      '${ArabicTextUtils.toArabicDigits(progress.freeJuz.length)} متاح',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? const Color(0xFFA5C4B8)
                            : const Color(0xFF4A6B5F),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _PartsGrid(
                    progress: progress,
                    myUid: myUid,
                    enabled: !busy,
                    onTapFree: (juz) => _showClaimSheet(context, juz),
                    onTapMine: (part) => _showMyPartSheet(context, part),
                    onTapOther: (part) => _showOtherPartSheet(context, part),
                  ),
                  const SizedBox(height: 10),
                  _Legend(isDark: isDark),
                  if (myRanges.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'نصيبك: ${myRanges.map((range) => _rangeLabel(range)).join('، ')}',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : const Color(0xFF0F2C22),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  _SectionTitle(
                    text: 'المشاركون',
                    isDark: isDark,
                    trailing: Text(
                      ArabicTextUtils.toArabicDigits(progress.memberCount),
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: FatimidColors.goldPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _MembersCard(
                    progress: progress,
                    members: members,
                    myUid: myUid,
                    isDark: isDark,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _showClaimSheet(BuildContext context, int juz) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          _ClaimSheet(progress: progress, initialJuz: juz, onConfirm: onClaim),
    );
  }

  void _showMyPartSheet(BuildContext context, KhatmaPart part) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _MyPartSheet(
        part: part,
        onToggleDone: onToggleDone,
        onRelease: onRelease,
      ),
    );
  }

  void _showOtherPartSheet(BuildContext context, KhatmaPart part) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _OtherPartSheet(part: part),
    );
  }
}

String _partsCountLabel(int count) {
  if (count == 1) return 'جزء واحد';
  if (count == 2) return 'جزأين';
  if (count <= 10) return '${ArabicTextUtils.toArabicDigits(count)} أجزاء';
  return '${ArabicTextUtils.toArabicDigits(count)} جزءًا';
}

String _rangeLabel(List<int> range) {
  final from = ArabicTextUtils.toArabicDigits(range.first);
  if (range.length == 1) return 'الجزء $from';
  return 'الأجزاء $from–${ArabicTextUtils.toArabicDigits(range.last)}';
}

class _ProgressHero extends StatelessWidget {
  const _ProgressHero({required this.progress, required this.isDark});

  final KhatmaProgress progress;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final digits = ArabicTextUtils.toArabicDigits;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: FatimidColors.emeraldGradient,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: FatimidColors.goldPrimary.withValues(alpha: 0.45),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.12),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          SizedBox(
            width: 76,
            height: 76,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: progress.fraction,
                    strokeWidth: 7,
                    backgroundColor: Colors.white.withValues(alpha: 0.18),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      FatimidColors.goldPrimary,
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      digits(progress.doneCount),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      'من ${digits(KhatmaProgress.total)}',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.75),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  progress.isComplete
                      ? 'تمت الختمة بحمد الله 🤲'
                      : 'تقدم الختمة',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${digits(progress.doneCount)} من ${digits(KhatmaProgress.total)} جزء تمت قراءته',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _HeroPill(text: '${digits(progress.claimedCount)} محجوز'),
                    _HeroPill(text: '${digits(progress.freeJuz.length)} متاح'),
                    _HeroPill(text: '${digits(progress.memberCount)} مشارك'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroPill extends StatelessWidget {
  const _HeroPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: FatimidColors.goldPrimary.withValues(alpha: 0.35),
        ),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _CompletedBanner extends StatelessWidget {
  const _CompletedBanner({required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: FatimidColors.goldPrimary.withValues(
          alpha: isDark ? 0.14 : 0.16,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: FatimidColors.goldPrimary.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.verified_rounded, color: FatimidColors.goldPrimary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'تمت الختمة بحمد الله: الثلاثين جزء كلهم مقروءين. '
              'الختمة بتفضل محفوظة في ختماتي. تقبل الله من الجميع.',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : const Color(0xFF4A3A0B),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CodeCard extends StatelessWidget {
  const _CodeCard({
    required this.code,
    required this.isDark,
    required this.onCopy,
    required this.onShare,
  });

  final String code;
  final bool isDark;
  final VoidCallback onCopy;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    return FatimidCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'كود الختمة',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: isDark
                      ? const Color(0xFFA5C4B8)
                      : const Color(0xFF5B7A6F),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                code,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 3,
                  color: isDark ? Colors.white : const Color(0xFF0F2C22),
                ),
              ),
            ],
          ),
          const Spacer(),
          IconButton(
            tooltip: 'نسخ الكود',
            onPressed: onCopy,
            icon: Icon(
              Icons.copy_rounded,
              color: FatimidColors.goldPrimary.withValues(alpha: 0.9),
            ),
          ),
          FilledButton.icon(
            onPressed: onShare,
            icon: const Icon(Icons.ios_share_rounded, size: 18),
            label: const Text(
              'شارك',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.text,
    required this.isDark,
    this.trailing,
  });

  final String text;
  final bool isDark;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 18,
          decoration: BoxDecoration(
            gradient: FatimidColors.goldGradient,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          text,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: isDark ? Colors.white : const Color(0xFF0F2C22),
          ),
        ),
        const Spacer(),
        ?trailing,
      ],
    );
  }
}

class _PartsGrid extends StatelessWidget {
  const _PartsGrid({
    required this.progress,
    required this.myUid,
    required this.enabled,
    required this.onTapFree,
    required this.onTapMine,
    required this.onTapOther,
  });

  final KhatmaProgress progress;
  final String myUid;
  final bool enabled;
  final ValueChanged<int> onTapFree;
  final ValueChanged<KhatmaPart> onTapMine;
  final ValueChanged<KhatmaPart> onTapOther;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return FatimidCard(
      padding: const EdgeInsets.all(10),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: KhatmaProgress.total,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 5,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1,
        ),
        itemBuilder: (context, index) {
          final juz = index + 1;
          final part = progress.parts[juz];
          return _PartCell(
            juz: juz,
            part: part,
            isMine: part != null && part.uid == myUid,
            isDark: isDark,
            onTap: !enabled
                ? null
                : () {
                    if (part == null) {
                      onTapFree(juz);
                    } else if (part.uid == myUid) {
                      onTapMine(part);
                    } else {
                      onTapOther(part);
                    }
                  },
          );
        },
      ),
    );
  }
}

class _PartCell extends StatelessWidget {
  const _PartCell({
    required this.juz,
    required this.part,
    required this.isMine,
    required this.isDark,
    required this.onTap,
  });

  final int juz;
  final KhatmaPart? part;
  final bool isMine;
  final bool isDark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Color background;
    Color border;
    Color foreground;
    IconData? badge;

    if (part == null) {
      background = isDark ? const Color(0xFF13251F) : Colors.white;
      border = FatimidColors.goldPrimary.withValues(alpha: 0.35);
      foreground = isDark ? const Color(0xFFEAF5F0) : const Color(0xFF0F2C22);
      badge = null;
    } else if (part!.done) {
      // مقروء، لك أو لغيرك: أخضر ممتلئ وعلامة صح، عشان "تمت القراءة" تبان من
      // نظرة واحدة على الشبكة. صاحب الجزء في قائمة المشاركين تحت.
      background = FatimidColors.emeraldMedium;
      border = FatimidColors.goldPrimary.withValues(
        alpha: isMine ? 0.75 : 0.45,
      );
      foreground = Colors.white;
      badge = Icons.check_rounded;
    } else if (isMine) {
      background = FatimidColors.emeraldLight.withValues(
        alpha: isDark ? 0.32 : 0.16,
      );
      border = FatimidColors.emeraldLight.withValues(alpha: 0.8);
      foreground = isDark
          ? const Color(0xFF6EE7B7)
          : FatimidColors.emeraldPrimary;
      badge = Icons.person_rounded;
    } else {
      background = FatimidColors.goldPrimary.withValues(
        alpha: isDark ? 0.14 : 0.18,
      );
      border = FatimidColors.goldPrimary.withValues(alpha: 0.55);
      foreground = isDark ? FatimidColors.goldLight : const Color(0xFF7A5B0B);
      badge = Icons.lock_rounded;
    }

    final Widget? badgeWidget = badge == null
        ? null
        : Icon(badge, size: 11, color: foreground.withValues(alpha: 0.9));

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border, width: 1.1),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              ArabicTextUtils.toArabicDigits(juz),
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: foreground,
              ),
            ),
            ?badgeWidget,
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final muted = isDark ? const Color(0xFFA5C4B8) : const Color(0xFF4A6B5F);
    return Wrap(
      spacing: 12,
      runSpacing: 6,
      children: [
        _legendItem(
          muted,
          isDark ? const Color(0xFF13251F) : Colors.white,
          'متاح',
        ),
        _legendItem(
          muted,
          FatimidColors.emeraldLight.withValues(alpha: 0.4),
          'محجوز لك',
        ),
        _legendItem(
          muted,
          FatimidColors.goldPrimary.withValues(alpha: 0.35),
          'محجوز لغيرك',
        ),
        _legendItem(muted, FatimidColors.emeraldMedium, 'تمت قراءته'),
      ],
    );
  }

  Widget _legendItem(Color textColor, Color dotColor, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: dotColor,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(
              color: FatimidColors.goldPrimary.withValues(alpha: 0.45),
              width: 0.8,
            ),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
      ],
    );
  }
}

class _MembersCard extends StatelessWidget {
  const _MembersCard({
    required this.progress,
    required this.members,
    required this.myUid,
    required this.isDark,
  });

  final KhatmaProgress progress;
  final List<KhatmaMember> members;
  final String myUid;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final names = <String, String>{
      for (final member in members) member.uid: member.name,
    };
    for (final part in progress.parts.values) {
      names.putIfAbsent(part.uid, () => part.name);
    }
    final uids = names.keys.toList();
    if (uids.isEmpty) {
      return FatimidCard(
        padding: const EdgeInsets.all(16),
        child: Text(
          'لسه محدش حجز أجزاء. كن أول واحد يبدأ.',
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 12.5,
            color: isDark ? const Color(0xFFA5C4B8) : const Color(0xFF4A6B5F),
          ),
        ),
      );
    }

    final digits = ArabicTextUtils.toArabicDigits;
    return FatimidCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        children: [
          for (final uid in uids)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: uid == myUid
                          ? FatimidColors.goldGradient
                          : FatimidColors.emeraldGradient,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      names[uid]!.characters.first,
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          uid == myUid ? '${names[uid]} (أنت)' : names[uid]!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F2C22),
                          ),
                        ),
                        Text(
                          progress.partsOf(uid).isEmpty
                              ? 'لسه ما حجزش'
                              : progress
                                    .rangesOf(uid)
                                    .map(_rangeLabel)
                                    .join('، '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            color: isDark
                                ? const Color(0xFFA5C4B8)
                                : const Color(0xFF5B7A6F),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: FatimidColors.emeraldLight.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      '${digits(progress.partsOf(uid).where((p) => p.done).length)}'
                      '/${digits(progress.partsOf(uid).length)}',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: isDark
                            ? const Color(0xFF6EE7B7)
                            : FatimidColors.emeraldPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SheetShell extends StatelessWidget {
  const _SheetShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? FatimidColors.obsidianCard : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(
          top: BorderSide(
            color: FatimidColors.goldPrimary.withValues(alpha: 0.4),
            width: 1.2,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          child: child,
        ),
      ),
    );
  }
}

class _ClaimSheet extends StatefulWidget {
  const _ClaimSheet({
    required this.progress,
    required this.initialJuz,
    required this.onConfirm,
  });

  final KhatmaProgress progress;
  final int initialJuz;
  final void Function(int from, int to) onConfirm;

  @override
  State<_ClaimSheet> createState() => _ClaimSheetState();
}

class _ClaimSheetState extends State<_ClaimSheet> {
  late int _from;
  late int _to;

  @override
  void initState() {
    super.initState();
    _from = widget.initialJuz;
    _to = widget.initialJuz;
  }

  List<int> get _conflicts {
    final taken = <int>[];
    for (var juz = _from; juz <= _to; juz++) {
      if (widget.progress.parts.containsKey(juz)) taken.add(juz);
    }
    return taken;
  }

  bool get _canConfirm => _conflicts.isEmpty && _to >= _from;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final digits = ArabicTextUtils.toArabicDigits;
    final count = _to - _from + 1;

    return _SheetShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: FatimidColors.goldPrimary.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'احجز نطاقك من الأجزاء',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: isDark ? Colors.white : const Color(0xFF0F2C22),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _from == _to
                ? juzLabel(_from)
                : '${juzLabel(_from)} إلى ${juzLabel(_to)} · ${_partsCountLabel(count)}',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: FatimidColors.goldPrimary,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _JuzStepper(
                  label: 'من',
                  value: _from,
                  onChanged: (value) => setState(() {
                    _from = value;
                    if (_to < _from) _to = _from;
                  }),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _JuzStepper(
                  label: 'إلى',
                  value: _to,
                  onChanged: (value) => setState(() {
                    _to = value;
                    if (_from > _to) _from = _to;
                  }),
                ),
              ),
            ],
          ),
          if (_conflicts.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'الأجزاء ${_conflicts.map(digits).join('، ')} محجوزة بالفعل. '
              'غيّر النطاق أو اختار أجزاء تانية.',
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFFE11D48),
              ),
            ),
          ],
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _canConfirm
                  ? () {
                      Navigator.of(context).pop();
                      widget.onConfirm(_from, _to);
                    }
                  : null,
              child: Text(
                _canConfirm
                    ? 'احجز ${_partsCountLabel(count)}'
                    : 'النطاق مش متاح',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _JuzStepper extends StatelessWidget {
  const _JuzStepper({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF13251F) : const Color(0xFFF9F6EE),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: FatimidColors.goldPrimary.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: isDark ? const Color(0xFFA5C4B8) : const Color(0xFF5B7A6F),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: value > 1 ? () => onChanged(value - 1) : null,
                icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
              ),
              Text(
                ArabicTextUtils.toArabicDigits(value),
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: isDark ? Colors.white : const Color(0xFF0F2C22),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: value < KhatmaProgress.total
                    ? () => onChanged(value + 1)
                    : null,
                icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MyPartSheet extends StatelessWidget {
  const _MyPartSheet({
    required this.part,
    required this.onToggleDone,
    required this.onRelease,
  });

  final KhatmaPart part;
  final void Function(KhatmaPart part, bool done) onToggleDone;
  final void Function(KhatmaPart part) onRelease;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return _SheetShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            juzLabel(part.juz),
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: isDark ? Colors.white : const Color(0xFF0F2C22),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            part.done ? 'مسجّل إنك خلصته ✓' : 'محجوز عليك ولسه ما خلصتوش',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: isDark ? const Color(0xFFA5C4B8) : const Color(0xFF5B7A6F),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                onToggleDone(part, !part.done);
              },
              icon: Icon(part.done ? Icons.undo_rounded : Icons.check_rounded),
              label: Text(
                part.done ? 'رجّعه لغير المقروء' : 'خلصت القراءة',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                onRelease(part);
              },
              icon: const Icon(Icons.close_rounded, size: 18),
              label: const Text(
                'إلغاء حجز الجزء (يسيبه لحد تاني)',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OtherPartSheet extends StatelessWidget {
  const _OtherPartSheet({required this.part});

  final KhatmaPart part;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return _SheetShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            juzLabel(part.juz),
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: isDark ? Colors.white : const Color(0xFF0F2C22),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            part.done
                ? '${part.name} خلص الجزء ده ✓'
                : '${part.name} حاجزه ولسه ما خلصوش',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: isDark ? const Color(0xFFA5C4B8) : const Color(0xFF4A6B5F),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'تقدر تحجز أجزاء تانية فاضية، أو تسأله لو سابه.',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11.5,
              color: isDark ? const Color(0xFF7E9C91) : const Color(0xFF6B8579),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.message, required this.onBack});

  final String message;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ZekrniHeader(
          title: 'الختمة الجماعية',
          subtitle: 'متابعة الأجزاء والتقدم',
          trailing: IconButton.filledTonal(
            tooltip: 'رجوع',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_forward_rounded),
          ),
        ),
        Expanded(child: ErrorStateView(message: message)),
      ],
    );
  }
}
