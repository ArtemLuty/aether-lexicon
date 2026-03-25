import 'package:aether_lexicon/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Aether Lexicon menu renders', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      const AetherLexiconApp(
        initialSave: SaveBundle(
          settings: AppSettings(
            soundOn: true,
            musicOn: true,
            animationsOn: true,
            intenseTheme: true,
            hardMode: false,
          ),
          unlockedLevelCount: 1,
          lastLevelIndex: 0,
          levelProgress: {},
        ),
      ),
    );

    await tester.pump();

    expect(find.text('LEXICON'), findsWidgets);
    expect(find.textContaining('booting'), findsOneWidget);
  });
}
