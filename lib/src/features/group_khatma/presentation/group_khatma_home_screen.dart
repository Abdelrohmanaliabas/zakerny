import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/arabic_text_utils.dart';
import '../../../core/widgets/fatimid_decorations.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/zekrni_header.dart';
import '../data/group_khatma_repository.dart';
import '../data/group_khatma_store.dart';
import '../data/khatma_backend.dart';
import '../domain/group_khatma_models.dart';

/// مدخل الختمة الجماعية: إنشاء ختمة بكود، الانضمام بكود، وقائمة ختماتي.
class GroupKhatmaHomeScreen extends StatefulWidget {
  const GroupKhatmaHomeScreen({
    super.key,
    required this.repository,
    required this.store,
  });

  final GroupKhatmaRepository repository;
  final GroupKhatmaStore store;

  @override
  State<GroupKhatmaHomeScreen> createState() => _GroupKhatmaHomeScreenState();
}

class _GroupKhatmaHomeScreenState extends State<GroupKhatmaHomeScreen> {
  bool _loading = true;
  bool _busy = false;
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

  Future<void> _openBoard(String code) async {
    await context.push('/group-khatma/$code');
    if (mounted) setState(() {});
  }

  Future<void> _createKhatma() async {
    final request = await showModalBottomSheet<_KhatmaFormResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CreateKhatmaSheet(initialName: widget.store.displayName),
    );
    if (request == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final khatma = await widget.repository.createKhatma(
        title: request.title,
        dedication: request.dedication,
        ownerName: request.name,
      );
      await widget.store.setDisplayName(request.name);
      await widget.store.rememberCode(khatma.code);
      if (!mounted) return;
      setState(() => _busy = false);
      await _openBoard(khatma.code);
    } on KhatmaException catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('تعذر إنشاء الختمة. تأكد من الاتصال بالإنترنت.');
    }
  }

  Future<void> _joinKhatma() async {
    final request = await showModalBottomSheet<_JoinResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _JoinKhatmaSheet(initialName: widget.store.displayName),
    );
    if (request == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final khatma = await widget.repository.joinByCode(
        code: request.code,
        name: request.name,
      );
      await widget.store.setDisplayName(request.name);
      await widget.store.rememberCode(khatma.code);
      if (!mounted) return;
      setState(() => _busy = false);
      await _openBoard(khatma.code);
    } on KhatmaException catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('تعذر الانضمام. تأكد من الاتصال بالإنترنت.');
    }
  }

  Future<void> _editName() async {
    final controller = TextEditingController(text: widget.store.displayName);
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
    if (name == null || name.isEmpty) return;
    await widget.store.setDisplayName(name);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            const ZekrniHeader(
              title: 'الختمة الجماعية',
              subtitle: 'نكمل القرآن مع بعض · كل واحد ياخد أجزاء',
            ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: LoadingView(),
                        )
                      else if (_setupError != null)
                        _SetupNeededCard(message: _setupError!, isDark: isDark)
                      else ...[
                        _NameCard(
                          name: widget.store.displayName,
                          isDark: isDark,
                          onEdit: _editName,
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: _ActionCard(
                                title: 'اعمل ختمة',
                                subtitle: 'كود يتشارك مع الناس',
                                icon: Icons.add_circle_outline_rounded,
                                isDark: isDark,
                                onTap: _busy ? null : _createKhatma,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _ActionCard(
                                title: 'انضم بكود',
                                subtitle: 'دخلت عليك دعوة؟',
                                icon: Icons.qr_code_rounded,
                                isDark: isDark,
                                onTap: _busy ? null : _joinKhatma,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),
                        _MyKhatmasList(
                          codes: widget.store.joinedCodes,
                          store: widget.store,
                          isDark: isDark,
                          onOpen: _openBoard,
                          onForget: (code) async {
                            await widget.store.forgetCode(code);
                            if (mounted) setState(() {});
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KhatmaFormResult {
  const _KhatmaFormResult({
    required this.title,
    required this.dedication,
    required this.name,
  });

  final String title;
  final String dedication;
  final String name;
}

class _JoinResult {
  const _JoinResult({required this.code, required this.name});

  final String code;
  final String name;
}

class _NameCard extends StatelessWidget {
  const _NameCard({
    required this.name,
    required this.isDark,
    required this.onEdit,
  });

  final String name;
  final bool isDark;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final hasName = name.isNotEmpty;
    return FatimidCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      onTap: onEdit,
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              gradient: FatimidColors.goldGradient,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.person_rounded,
              color: Color(0xFF332000),
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasName ? 'اسمك: $name' : 'اكتب اسمك مرة واحدة',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : const Color(0xFF0F2C22),
                  ),
                ),
                Text(
                  hasName
                      ? 'ده اللي هيظهر لأعضاء الختمة'
                      : 'التسجيل مجهول، فالاسم بيفضل على الجهاز',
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
          Icon(
            Icons.edit_rounded,
            size: 18,
            color: FatimidColors.goldPrimary.withValues(alpha: 0.8),
          ),
        ],
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isDark,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool isDark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return FatimidCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: FatimidColors.emeraldLight.withValues(
                alpha: isDark ? 0.28 : 0.14,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              icon,
              size: 20,
              color: isDark
                  ? const Color(0xFF6EE7B7)
                  : FatimidColors.emeraldPrimary,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: isDark ? Colors.white : const Color(0xFF0F2C22),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11,
              color: isDark ? const Color(0xFFA5C4B8) : const Color(0xFF5B7A6F),
            ),
          ),
        ],
      ),
    );
  }
}

class _SetupNeededCard extends StatelessWidget {
  const _SetupNeededCard({required this.message, required this.isDark});

  final String message;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return FatimidCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                color: FatimidColors.goldPrimary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'الختمة الجماعية محتاجة إعداد Firebase',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: isDark ? Colors.white : const Color(0xFF0F2C22),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12.5,
              height: 1.6,
              color: isDark ? const Color(0xFFA5C4B8) : const Color(0xFF4A6B5F),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'الخطوات في ملف docs/GROUP_KHATMA_SETUP_AR.md داخل المشروع.',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: FatimidColors.goldPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _MyKhatmasList extends StatelessWidget {
  const _MyKhatmasList({
    required this.codes,
    required this.store,
    required this.isDark,
    required this.onOpen,
    required this.onForget,
  });

  final List<String> codes;
  final GroupKhatmaStore store;
  final bool isDark;
  final ValueChanged<String> onOpen;
  final ValueChanged<String> onForget;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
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
              'ختماتي',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: isDark ? Colors.white : const Color(0xFF0F2C22),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (codes.isEmpty)
          FatimidCard(
            padding: const EdgeInsets.all(16),
            child: Text(
              'مفيش ختمات بعد. اعمل ختمة جديدة وابعت الكود لأصحابك، أو انضم بكود وصل لك.',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12.5,
                height: 1.6,
                color: isDark
                    ? const Color(0xFFA5C4B8)
                    : const Color(0xFF4A6B5F),
              ),
            ),
          )
        else
          ...codes.map((code) {
            final summary = store.summaryFor(code);
            final title = (summary?['title'] as String?) ?? 'ختمة $code';
            final done = (summary?['done'] as num?)?.toInt();
            final claimed = (summary?['claimed'] as num?)?.toInt();
            final digits = ArabicTextUtils.toArabicDigits;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FatimidCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                onTap: () => onOpen(code),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: FatimidColors.emeraldLight.withValues(
                          alpha: isDark ? 0.28 : 0.14,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.auto_stories_rounded,
                        size: 18,
                        color: isDark
                            ? const Color(0xFF6EE7B7)
                            : FatimidColors.emeraldPrimary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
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
                            done == null
                                ? 'كود $code · افتحها عشان تشوف التقدم'
                                : 'كود $code · آخر مرة: ${digits(done)} من ${digits(KhatmaProgress.total)} '
                                      'خلصوا (${digits(claimed ?? 0)} محجوز)',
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
                    IconButton(
                      tooltip: 'شيلها من القائمة',
                      onPressed: () => onForget(code),
                      icon: Icon(
                        Icons.remove_circle_outline_rounded,
                        size: 18,
                        color: isDark
                            ? const Color(0xFF7E9C91)
                            : const Color(0xFF8AA398),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _CreateKhatmaSheet extends StatefulWidget {
  const _CreateKhatmaSheet({required this.initialName});

  final String initialName;

  @override
  State<_CreateKhatmaSheet> createState() => _CreateKhatmaSheetState();
}

class _CreateKhatmaSheetState extends State<_CreateKhatmaSheet> {
  late final TextEditingController _title = TextEditingController(
    text: 'ختمة القرآن الكريم',
  );
  late final TextEditingController _dedication = TextEditingController();
  late final TextEditingController _name = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _title.dispose();
    _dedication.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canSubmit = _name.text.trim().isNotEmpty;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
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
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ختمة جديدة',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: isDark ? Colors.white : const Color(0xFF0F2C22),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'هيتولّد كود قصير تبعته لأصحابك، وكل واحد يحجز أجزاءه.',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11.5,
                    color: isDark
                        ? const Color(0xFFA5C4B8)
                        : const Color(0xFF5B7A6F),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _title,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'اسم الختمة'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _dedication,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'على روح حد؟ (اختياري)',
                    hintText: 'مثال: على روح الحاج محمد',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _name,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'اسمك',
                    hintText: 'الاسم اللي هيظهر للأعضاء',
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: canSubmit
                        ? () => Navigator.of(context).pop(
                            _KhatmaFormResult(
                              title: _title.text.trim(),
                              dedication: _dedication.text.trim(),
                              name: _name.text.trim(),
                            ),
                          )
                        : null,
                    child: const Text(
                      'اعمل الختمة',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _JoinKhatmaSheet extends StatefulWidget {
  const _JoinKhatmaSheet({required this.initialName});

  final String initialName;

  @override
  State<_JoinKhatmaSheet> createState() => _JoinKhatmaSheetState();
}

class _JoinKhatmaSheetState extends State<_JoinKhatmaSheet> {
  late final TextEditingController _code = TextEditingController();
  late final TextEditingController _name = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      _name.text.trim().isNotEmpty && _code.text.trim().length == 6;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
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
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'انضم لختمة بكود',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: isDark ? Colors.white : const Color(0xFF0F2C22),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  textAlign: TextAlign.center,
                  maxLength: 6,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 6,
                  ),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'الكود',
                    hintText: 'ABC123',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _name,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'اسمك',
                    hintText: 'الاسم اللي هيظهر للأعضاء',
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _canSubmit
                        ? () => Navigator.of(context).pop(
                            _JoinResult(
                              code: _code.text.trim().toUpperCase(),
                              name: _name.text.trim(),
                            ),
                          )
                        : null,
                    child: const Text(
                      'انضم',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
