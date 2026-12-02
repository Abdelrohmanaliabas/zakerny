enum LockScreenItemType { quran, hadith }

class LockScreenItem {
  final LockScreenItemType type;
  final String title;
  final String text;
  final String source;
  final String? surahName;
  final int? surahId;
  final int? ayahNumber;
  final int? hadithId;

  const LockScreenItem({
    required this.type,
    required this.title,
    required this.text,
    required this.source,
    this.surahName,
    this.surahId,
    this.ayahNumber,
    this.hadithId,
  });

  String get referenceText {
    if (type == LockScreenItemType.quran) {
      return 'سورة $surahName • آية $ayahNumber';
    } else {
      return source;
    }
  }

  String get lockHeader {
    if (type == LockScreenItemType.quran) {
      return 'سورة $surahName $surahId:$ayahNumber';
    } else {
      return source;
    }
  }

  Map<String, dynamic> toNativeJson() => {
    'type': type == LockScreenItemType.quran ? 'quran' : 'hadith',
    'title': title,
    'text': text,
    'source': source,
    if (surahName != null) 'surahName': surahName,
    if (surahId != null) 'surahId': surahId,
    if (ayahNumber != null) 'ayahNumber': ayahNumber,
  };

  String get notificationTitle {
    if (type == LockScreenItemType.quran) {
      return '📖 آية وتدبر • سورة $surahName [$ayahNumber]';
    } else {
      return '📜 حديث نبوي شريف • $source';
    }
  }

  String get notificationBody {
    if (type == LockScreenItemType.quran) {
      return '﴿ $text ﴾\n\n[سورة $surahName • الآية رقم $ayahNumber]';
    } else {
      return 'قال رسول الله ﷺ:\n«$text»\n\n[$source]';
    }
  }

  String get payload {
    if (type == LockScreenItemType.quran) {
      return 'lockscreen:quran:$surahId:$ayahNumber';
    } else {
      return 'lockscreen:hadith:$hadithId';
    }
  }
}

/// مجموعة مختارة من الآيات القرآنية الكريمة المؤثرة مع اسم السورة ورقم الآية
const List<LockScreenItem> curatedQuranVerses = [
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'آية الكرسي',
    surahName: 'البقرة',
    surahId: 2,
    ayahNumber: 255,
    text: 'اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ ۚ لَا تَأْخُذُهُ سِنَةٌ وَلَا نَوْمٌ ۚ لَّهُ مَا فِي السَّمَاوَاتِ وَمَا فِي الْأَرْضِ',
    source: 'سورة البقرة : الآية 255',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'قرب الله وإجابة الدعاء',
    surahName: 'البقرة',
    surahId: 2,
    ayahNumber: 186,
    text: 'وَإِذَا سَأَلَكَ عِبَادِي عَنِّي فَإِنِّي قَرِيبٌ ۖ أُجِيبُ دَعْوَةَ الدَّاعِ إِذَا دَعَانِ ۖ فَلْيَسْتَجِيبُوا لِي وَلْيُؤْمِنُوا بِي لَعَلَّهُمْ يَرْشُدُونَ',
    source: 'سورة البقرة : الآية 186',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'طمأنينة القلوب بذكر الله',
    surahName: 'الرعد',
    surahId: 13,
    ayahNumber: 28,
    text: 'الَّذِينَ آمَنُوا وَتَطْمَئِنُّ قُلُوبُهُم بِذِكْرِ اللَّهِ ۗ أَلَا بِذِكْرِ اللَّهِ تَطْمَئِنُّ الْقُلُوبُ',
    source: 'سورة الرعد : الآية 28',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'اليسر بعد العسر',
    surahName: 'الشرح',
    surahId: 94,
    ayahNumber: 5,
    text: 'فَإِنَّ مَعَ الْعُسْرِ يُسْرًا * إِنَّ مَعَ الْعُسْرِ يُسْرًا',
    source: 'سورة الشرح : الآية 5-6',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'تقوى الله وتفريج الكروب',
    surahName: 'الطلاق',
    surahId: 65,
    ayahNumber: 2,
    text: 'وَمَن يَتَّقِ اللَّهَ يَجْعَل لَّهُ مَخْرَجًا * وَيَرْزُقْهُ مِنْ حَيْثُ لَا يَحْتَسِبُ ۚ وَمَن يَتَوَكَّلْ عَلَى اللَّهِ فَهُوَ حَسْبُهُ',
    source: 'سورة الطلاق : الآية 2-3',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'رحمة الله ومغفرة الذنوب',
    surahName: 'الزمر',
    surahId: 39,
    ayahNumber: 53,
    text: 'قُلْ يَا عِبَادِيَ الَّذِينَ أَسْرَفُوا عَلَىٰ أَنفُسِهِمْ لَا تَقْنَطُوا مِن رَّحْمَةِ اللَّهِ ۚ إِنَّ اللَّهَ يَغْفِرُ الذُّنُوبَ جَمِيعًا ۚ إِنَّهُ هُوَ الْغَفُورُ الرَّحِيمُ',
    source: 'سورة الزمر : الآية 53',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'حسبنا الله ونعم الوكيل',
    surahName: 'آل عمران',
    surahId: 3,
    ayahNumber: 173,
    text: 'الَّذِينَ قَالَ لَهُمُ النَّاسُ إِنَّ النَّاسَ قَدْ جَمَعُوا لَكُمْ فَاخْشَوْهُمْ فَزَادَهُمْ إِيمَانًا وَقَالُوا حَسْبُنَا اللَّهُ وَنِعْمَ الْوَكِيلُ',
    source: 'سورة آل عمران : الآية 173',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'التوكل على الحي القيوم',
    surahName: 'الفرقان',
    surahId: 25,
    ayahNumber: 58,
    text: 'وَتَوَكَّلْ عَلَى الْحَيِّ الَّذِي لَا يَمُوتُ وَسَبِّحْ بِحَمْدِهِ ۚ وَكَفَىٰ بِهِ بِذُنُوبِ عِبَادِهِ خَبِيرًا',
    source: 'سورة الفرقان : الآية 58',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'الدعاء المستجاب',
    surahName: 'غافر',
    surahId: 40,
    ayahNumber: 60,
    text: 'وَقَالَ رَبُّكُمُ ادْعُونِي أَسْتَجِبْ لَكُمْ',
    source: 'سورة غافر : الآية 60',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'الصلاة على النبي ﷺ',
    surahName: 'الأحزاب',
    surahId: 33,
    ayahNumber: 56,
    text: 'إِنَّ اللَّهَ وَمَلَائِكَتَهُ يُصَلُّونَ عَلَى النَّبِيِّ ۚ يَا أَيُّهَا الَّذِينَ آمَنُوا صَلُّوا عَلَيْهِ وَسَلِّمُوا تَسْلِيمًا',
    source: 'سورة الأحزاب : الآية 56',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'ذكر الله وشكره',
    surahName: 'البقرة',
    surahId: 2,
    ayahNumber: 152,
    text: 'فَاذْكُرُونِي أَذْكُرْكُمْ وَاشْكُرُوا لِي وَلَا تَكْفُرُونِ',
    source: 'سورة البقرة : الآية 152',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'دعاء ذي النون في الكرب',
    surahName: 'الأنبياء',
    surahId: 21,
    ayahNumber: 87,
    text: 'لَّا إِلَٰهَ إِلَّا أَنتَ سُبْحَانَكَ إِنِّي كُنتُ مِنَ الظَّالِمِينَ',
    source: 'سورة الأنبياء : الآية 87',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'عطاء الله ورضاه',
    surahName: 'الضحى',
    surahId: 93,
    ayahNumber: 5,
    text: 'وَلَسَوْفَ يُعْطِيكَ رَبُّكَ فَتَرْضَىٰ',
    source: 'سورة الضحى : الآية 5',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'أجر الصابرين بغير حساب',
    surahName: 'الزمر',
    surahId: 39,
    ayahNumber: 10,
    text: 'إِنَّمَا يُوَفَّى الصَّابِرُونَ أَجْرَهُم بِغَيْرِ حِسَابٍ',
    source: 'سورة الزمر : الآية 10',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'شكر النعم والزيادة',
    surahName: 'إبراهيم',
    surahId: 14,
    ayahNumber: 7,
    text: 'وَإِذْ تَأَذَّنَ رَبُّكُمْ لَئِن شَكَرْتُمْ لَأَزِيدَنَّكُمْ ۖ وَلَئِن كَفَرْتُمْ إِنَّ عَذَابِي لَشَدِيدٌ',
    source: 'سورة إبراهيم : الآية 7',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'بر الوالدين والدعاء لهما',
    surahName: 'الإسراء',
    surahId: 17,
    ayahNumber: 24,
    text: 'وَاخْفِضْ لَهُمَا جَنَاحَ الذُّلِّ مِنَ الرَّحْمَةِ وَقُل رَّبِّ ارْحَمْهُمَا كَمَا رَبَّيَانِي صَغِيرًا',
    source: 'سورة الإسراء : الآية 24',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'معية الله للمتقين والمحسنين',
    surahName: 'النحل',
    surahId: 16,
    ayahNumber: 128,
    text: 'إِنَّ اللَّهَ مَعَ الَّذِينَ اتَّقَوا وَّالَّذِينَ هُم مُّحْسِنُونَ',
    source: 'سورة النحل : الآية 128',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'دعاء شرح الصدر وتيسير الأمر',
    surahName: 'طه',
    surahId: 20,
    ayahNumber: 25,
    text: 'قَالَ رَبِّ اشْرَحْ لِي صَدْرِي * وَيَسِّرْ لِي أَمْرِي * وَاحْلُلْ عُقْدَةً مِّن لِّسَانِي * يَفْقَهُوا قَوْلِي',
    source: 'سورة طه : الآية 25-28',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'أمان الاستغفار',
    surahName: 'الأنفال',
    surahId: 8,
    ayahNumber: 33,
    text: 'وَمَا كَانَ اللَّهُ مُعَذِّبَهُمْ وَهُمْ يَسْتَغْفِرُونَ',
    source: 'سورة الأنفال : الآية 33',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'معية الله في كل مكان',
    surahName: 'الحديد',
    surahId: 57,
    ayahNumber: 4,
    text: 'وَهُوَ مَعَكُمْ أَيْنَ مَا كُنتُمْ ۚ وَاللَّهُ بِمَا تَعْمَلُونَ بَصِيرٌ',
    source: 'سورة الحديد : الآية 4',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'الخيرة فيما اختاره الله',
    surahName: 'البقرة',
    surahId: 2,
    ayahNumber: 216,
    text: 'وَعَسَىٰ أَن تَكْرَهُوا شَيْئًا وَهُوَ خَيْرٌ لَّكُمْ ۖ وَعَسَىٰ أَن تُحِبُّوا شَيْئًا وَهُوَ شَرٌّ لَّكُمْ ۗ وَاللَّهُ يَعْلَمُ وَأَنتُمْ لَا تَعْلَمُونَ',
    source: 'سورة البقرة : الآية 216',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'لطف الله بعباده ورزقه',
    surahName: 'الشورى',
    surahId: 42,
    ayahNumber: 19,
    text: 'اللَّهُ لَطِيفٌ بِعِبَادِهِ يَرْزُقُ مَن يَشَاءُ ۖ وَهُوَ الْقَوِيُّ الْعَزِيزُ',
    source: 'سورة الشورى : الآية 19',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'الدفع بالتي هي أحسن',
    surahName: 'فصلت',
    surahId: 41,
    ayahNumber: 34,
    text: 'ادْفَعْ بِالَّتِي هِيَ أَحْسَنُ فَإِذَا الَّذِي بَيْنَكَ وَبَيْنَهُ عَدَاوَةٌ كَأَنَّهُ وَلِيٌّ حَمِيمٌ',
    source: 'سورة فصلت : الآية 34',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'قرب الله من العبد',
    surahName: 'ق',
    surahId: 50,
    ayahNumber: 16,
    text: 'وَلَقَدْ خَلَقْنَا الْإِنسَانَ وَنَعْلَمُ مَا تُوَسْوِسُ بِهِ نَفْسُهُ ۖ وَنَحْنُ أَقْرَبُ إِلَيْهِ مِنْ حَبْلِ الْوَرِيدِ',
    source: 'سورة ق : الآية 16',
  ),
  LockScreenItem(
    type: LockScreenItemType.quran,
    title: 'النفس المطمئنة',
    surahName: 'الفجر',
    surahId: 89,
    ayahNumber: 27,
    text: 'يَا أَيَّتُهَا النَّفْسُ الْمُطْمَئِنَّةُ * ارْجِعِي إِلَىٰ رَبِّكِ رَاضِيَةً مَّرْضِيَّةً * فَادْخُلِي فِي عِبَادِي * وَادْخُلِي جَنَّتِي',
    source: 'سورة الفجر : الآية 27-30',
  ),
];

/// مجموعة مختارة من الأحاديث النبوية الشريفة الصحيحة والمؤثرة
const List<LockScreenItem> curatedHadiths = [
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'فضل الصلاة على النبي ﷺ',
    hadithId: 101,
    text: 'مَن صَلَّى عَلَيَّ صَلَاةً صَلَّى اللَّهُ عليه بهَا عَشْرًا',
    source: 'رواه مسلم',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'كلمتان خفيفتان ثقيلتان',
    hadithId: 102,
    text: 'كَلِمَتَانِ خَفِيفَتَانِ عَلَى اللِّسَانِ، ثَقِيلَتَانِ فِي الْمِيزَانِ، حَبِيبَتَانِ إِلَى الرَّحْمَنِ: سُبْحَانَ اللهِ وَبِحَمْدِهِ، سُبْحَانَ اللهِ الْعَظِيمِ',
    source: 'متفق عليه',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'النية والعمل',
    hadithId: 103,
    text: 'إِنَّمَا الأَعْمَالُ بِالنِّيَّاتِ، وَإِنَّمَا لِكُلِّ امْرِئٍ مَا نَوَى',
    source: 'متفق عليه',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'أحب الأعمال إلى الله',
    hadithId: 104,
    text: 'أَحَبُّ الأَعْمَالِ إِلَى اللهِ أَدْوَمُهَا وَإِنْ قَلَّ',
    source: 'متفق عليه',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'عجبًا لأمر المؤمن',
    hadithId: 105,
    text: 'عَجَبًا لأَمْرِ المُؤْمِنِ، إنَّ أمْرَهُ كُلَّهُ خَيْرٌ، وليسَ ذاكَ لأَحَدٍ إلَّا لِلْمُؤْمِنِ، إنْ أصابَتْهُ سَرَّاءُ شَكَرَ، فَكانَ خَيْرًا له، وإنْ أصابَتْهُ ضَرَّاءُ صَبَرَ، فَكانَ خَيْرًا له',
    source: 'رواه مسلم',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'تقوى الله وحسن الخلق',
    hadithId: 106,
    text: 'اتَّقِ اللَّهَ حَيْثُمَا كُنْتَ، وَأَتْبِعِ السَّيِّئَةَ الحَسَنَةَ تَمْحُهَا، وَخَالِقِ النَّاسَ بِخُلُقٍ حَسَنٍ',
    source: 'رواه الترمذي وصححه',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'التيسير والتبشير',
    hadithId: 107,
    text: 'يَسِّرُوا وَلا تُعَسِّرُوا، وَبَشِّرُوا وَلا تُنَفِّرُوا',
    source: 'متفق عليه',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'قول الخير أو الصمت',
    hadithId: 108,
    text: 'مَن كانَ يُؤْمِنُ باللَّهِ واليَومِ الآخِرِ فَلْيَقُلْ خَيْرًا أوْ لِيَصْمُتْ',
    source: 'متفق عليه',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'سلامة المسلم والناس',
    hadithId: 109,
    text: 'المُسْلِمُ مَن سَلِمَ المُسْلِمُونَ مِن لِسانِهِ ويَدِهِ',
    source: 'متفق عليه',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'فضل تعلم القرآن وتعليمه',
    hadithId: 110,
    text: 'خَيْرُكُمْ مَنْ تَعَلَّمَ القُرْآنَ وَعَلَّمَهُ',
    source: 'رواه البخاري',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'طريق الجنة بالعلم',
    hadithId: 111,
    text: 'مَن سَلَكَ طَرِيقًا يَلْتَمِسُ فِيهِ عِلْمًا، سَهَّلَ اللَّهُ له به طَرِيقًا إلى الجَنَّةِ',
    source: 'رواه مسلم',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'البشاشة والوجه الطلق',
    hadithId: 112,
    text: 'لَا تَحْقِرَنَّ مِنَ المَعْرُوفِ شيئًا، ولو أنْ تَلْقَى أخَاكَ بوَجْهٍ طَلْقٍ',
    source: 'رواه مسلم',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'حفظ الله ورعايته',
    hadithId: 113,
    text: 'احْفَظِ اللَّهَ يَحْفَظْكَ، احْفَظِ اللَّهَ تَجِدْهُ تُجَاهَكَ، إِذَا سَأَلْتَ فَاسْأَلِ اللَّهَ، وَإِذَا اسْتَعَنْتَ فَاسْتَعِنْ بِاللَّهِ',
    source: 'رواه الترمذي وقال حسن صحيح',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'مغفرة الذنوب بالتسبيح',
    hadithId: 114,
    text: 'مَن قالَ: سُبْحَانَ اللهِ وَبِحَمْدِهِ، في يَومٍ مِئَةَ مَرَّةٍ، حُطَّتْ خَطَايَاهُ وإنْ كَانَتْ مِثْلَ زَبَدِ البَحْرِ',
    source: 'متفق عليه',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'الدال على الخير كفاعله',
    hadithId: 115,
    text: 'مَن دَلَّ عَلَى خَيْرٍ فَلَهُ مِثْلُ أَجْرِ فَاعِلِهِ',
    source: 'رواه مسلم',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'تبسمك صدقة',
    hadithId: 116,
    text: 'تَبَسُّمُكَ فِي وَجْهِ أَخِيكَ لَكَ صَدَقَةٌ',
    source: 'رواه الترمذي وصححه',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'رحمة أهل الأرض',
    hadithId: 117,
    text: 'الرَّاحِمُونَ يَرْحَمُهُمُ الرَّحْمَنُ، ارْحَمُوا مَن فِي الأَرْضِ يَرْحَمْكُمْ مَن فِي السَّمَاءِ',
    source: 'رواه أبو داود والترمذي',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'تفريج كرب المسلم',
    hadithId: 118,
    text: 'مَن نَفَّسَ عن مُؤْمِنٍ كُرْبَةً مِن كُرَبِ الدُّنْيَا، نَفَّسَ اللَّهُ عنْه كُرْبَةً مِن كُرَبِ يَومِ القِيَامَةِ، وَاللَّهُ فِي عَوْنِ العَبْدِ مَا كَانَ العَبْدُ فِي عَوْنِ أَخِيهِ',
    source: 'رواه مسلم',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'إفشاء السلام والمحبة',
    hadithId: 119,
    text: 'أَفْشُوا السَّلَامَ بَيْنَكُمْ تَحَابُّوا',
    source: 'رواه مسلم',
  ),
  LockScreenItem(
    type: LockScreenItemType.hadith,
    title: 'صدقة كل معروف',
    hadithId: 120,
    text: 'كُلُّ مَعْرُوفٍ صَدَقَةٌ',
    source: 'متفق عليه',
  ),
];

/// استرجاع آية أو حديث بناءً على الترتيب ونوع المحتوى المفضل
LockScreenItem getLockScreenItemForIndex(int index, {String contentType = 'both'}) {
  if (contentType == 'quran') {
    return curatedQuranVerses[index % curatedQuranVerses.length];
  } else if (contentType == 'hadith') {
    return curatedHadiths[index % curatedHadiths.length];
  } else {
    // Alternates between Quran and Hadith
    if (index % 2 == 0) {
      final qIndex = (index ~/ 2) % curatedQuranVerses.length;
      return curatedQuranVerses[qIndex];
    } else {
      final hIndex = (index ~/ 2) % curatedHadiths.length;
      return curatedHadiths[hIndex];
    }
  }
}

/// استرجاع آية أو حديث عشوائي للتجربة الفورية
LockScreenItem getRandomLockScreenItem({String contentType = 'both'}) {
  final now = DateTime.now();
  final seed = now.millisecondsSinceEpoch ~/ 1000;
  return getLockScreenItemForIndex(seed, contentType: contentType);
}
