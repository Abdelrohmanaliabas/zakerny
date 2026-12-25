import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zakerny/src/features/company/data/models/company_info_model.dart';
import 'package:zakerny/src/features/company/presentation/screens/company_screen.dart';

void main() {
  test('CompanyInfoModel fallback in Zakerny has COMMIT_ studio details', () {
    final model = CompanyInfoModel.fallback();
    expect(model.companyName, 'كوميت');
    expect(model.companyNameEn, 'COMMIT_');
    expect(model.developers.isNotEmpty, true);
    expect(model.projects.isNotEmpty, true);
    expect(model.socialLinks.hasWebsite, true);
  });

  testWidgets('CompanyScreen renders correctly without crashing', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: CompanyScreen(),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(CompanyScreen), findsOneWidget);
    expect(find.text('COMMIT_'), findsAtLeastNWidgets(1));
    expect(find.text('معرض المشاريع والأنظمة الحية'), findsOneWidget);
  });
}
