import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lostfound_caraiman/main.dart';
import 'package:lostfound_caraiman/data/repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('LostFound demo sign-in opens the board', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final state = LostState(MockLostRepository(), prefs);
    await state.load();
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: const LostFoundApp(),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Бюро находок'), findsOneWidget);
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(find.text('Находки кампуса'), findsOneWidget);
  });
}
