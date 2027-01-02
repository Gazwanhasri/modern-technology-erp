import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../animations/erp_animations.dart';

class _OnboardingSlideData {
  const _OnboardingSlideData({
    required this.title,
    required this.description,
    required this.icon,
    required this.highlights,
    required this.accent,
  });

  final String title;
  final String description;
  final IconData icon;
  final List<String> highlights;
  final Color accent;
}

/// شاشة تعريفية متحركة من 3 شرائح مخصّصة لتركيب الطاقة الشمسية والكهرباء المنزلية.
class ErpOnboardingScreen extends StatefulWidget {
  const ErpOnboardingScreen({
    super.key,
    required this.nextPage,
    this.prefsKey = 'erp_onboarding_completed',
  });

  final Widget nextPage;
  final String prefsKey;

  static Future<bool> isCompleted([
    String prefsKey = 'erp_onboarding_completed',
  ]) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(prefsKey) ?? false;
  }

  @override
  State<ErpOnboardingScreen> createState() => _ErpOnboardingScreenState();
}

class _ErpOnboardingScreenState extends State<ErpOnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentIndex = 0;
  double _pageOffset = 0;

  static const _slides = <_OnboardingSlideData>[
    _OnboardingSlideData(
      title: 'مشاريع الطاقة الشمسية والكهرباء',
      description: 'أدر باقاتك الجاهزة، عروض الأسعار، وتكاليف الألواح والإنفرتر والبطاريات مع حساب صافي الربح لكل ورشة.',
      icon: Icons.solar_power_rounded,
      highlights: ['باقات جاهزة', 'عروض أسعار سريعة', 'تقسيط مراحل الدفع'],
      accent: Color(0xFF0F766E),
    ),
    _OnboardingSlideData(
      title: 'بطاقات الكفالة والصيانة MNT',
      description: 'سجّل الرقم التسلسلي وتاريخ انتهاء الكفالة لكل إنفرتر وبطارية، وتابع أعطال الكهرباء المنزلية بسهولة.',
      icon: Icons.verified_user_rounded,
      highlights: ['سيريال الأجهزة', 'تنبيه انتهاء الكفالة', 'تذاكر صيانة MNT'],
      accent: Color(0xFF1D4ED8),
    ),
    _OnboardingSlideData(
      title: 'فواتير واتساب ومزامنة بكبسة زر',
      description: 'أرسل عروض الأسعار وبطاقات الكفالة عبر واتساب فوراً، واحفظ عملك بدون إنترنت مع مزامنة آمنة.',
      icon: Icons.sync_lock_rounded,
      highlights: ['USD + LBP', 'قوالب WhatsApp', 'مزامنة بكبسة زر'],
      accent: Color(0xFF7C3AED),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _pageController.addListener(() {
      if (!mounted) return;
      setState(() => _pageOffset = _pageController.page ?? 0);
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _complete() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(widget.prefsKey, true);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(buildErpRoute(widget.nextPage));
  }

  void _next() {
    if (_currentIndex < _slides.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
      );
    } else {
      _complete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final activeColor = _slides[_currentIndex].accent;
    final isLast = _currentIndex == _slides.length - 1;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: AnimatedContainer(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 400),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [scheme.surface, activeColor.withValues(alpha: 0.14)],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'التقنية الحديثة ERP',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      TextButton(
                        onPressed: _complete,
                        child: const Text('تخطي'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: _slides.length,
                    onPageChanged: (index) =>
                        setState(() => _currentIndex = index),
                    itemBuilder: (context, index) {
                      final slide = _slides[index];
                      final distance = (index - _pageOffset).abs().clamp(
                        0.0,
                        1.0,
                      );
                      final scale = reduceMotion
                          ? 1.0
                          : 1.0 - (distance * 0.12);
                      final opacity = reduceMotion
                          ? 1.0
                          : 1.0 - (distance * 0.45);
                      final shiftY = reduceMotion ? 0.0 : distance * 22.0;

                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Opacity(
                          opacity: opacity,
                          child: Transform.translate(
                            offset: Offset(0, shiftY),
                            child: Transform.scale(
                              scale: scale,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 128,
                                    height: 128,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: slide.accent.withValues(
                                        alpha: 0.14,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: slide.accent.withValues(
                                            alpha: 0.22,
                                          ),
                                          blurRadius: 28,
                                          offset: const Offset(0, 12),
                                        ),
                                      ],
                                    ),
                                    child: Center(
                                      child: Container(
                                        width: 88,
                                        height: 88,
                                        decoration: BoxDecoration(
                                          color: slide.accent,
                                          borderRadius: BorderRadius.circular(
                                            26,
                                          ),
                                        ),
                                        child: Icon(
                                          slide.icon,
                                          color: Colors.white,
                                          size: 46,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 32),
                                  Text(
                                    slide.title,
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    slide.description,
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context).textTheme.bodyLarge
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                          height: 1.6,
                                        ),
                                  ),
                                  const SizedBox(height: 24),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      for (final tag in slide.highlights)
                                        Chip(
                                          label: Text(tag),
                                          side: BorderSide(
                                            color: slide.accent.withValues(
                                              alpha: 0.35,
                                            ),
                                          ),
                                          backgroundColor: slide.accent
                                              .withValues(alpha: 0.08),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(_slides.length, (index) {
                          final active = index == _currentIndex;
                          return AnimatedContainer(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: active ? 28 : 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: active
                                  ? activeColor
                                  : scheme.outlineVariant,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton.icon(
                          onPressed: _next,
                          style: FilledButton.styleFrom(
                            backgroundColor: activeColor,
                          ),
                          icon: Icon(
                            isLast
                                ? Icons.check_circle_outline_rounded
                                : Icons.arrow_back_rounded,
                          ),
                          label: Text(isLast ? 'ابدأ الآن' : 'التالي'),
                        ),
                      ),
                    ],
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
