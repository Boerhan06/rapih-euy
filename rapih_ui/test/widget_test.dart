import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rapih_ui/main.dart';
import 'package:rapih_ui/models/engine_models.dart';
import 'package:rapih_ui/providers/app_state.dart';
import 'package:rapih_ui/widgets/file_candidate_card.dart';

void main() {
  testWidgets('Rapih Euy renders all tabs cleanly without overflow', (WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AppState(autoInit: false)),
        ],
        child: const RapihEuyApp(),
      ),
    );

    expect(find.byType(RapihEuyApp), findsOneWidget);
    expect(find.text('Pembersih'), findsOneWidget);
    expect(find.text('Auto-Rapih'), findsWidgets);
    expect(find.text('Pindah D:'), findsOneWidget);
    expect(find.text('Karantina'), findsWidgets);

    // Check new Pembersih filter chips
    expect(find.text('Cache App'), findsOneWidget);
    expect(find.text('Cache Dev'), findsOneWidget);
    expect(find.text('Runtime AI'), findsOneWidget);
    expect(find.text('Arsip'), findsOneWidget);
    expect(find.text('Media'), findsOneWidget);

    // Switch to Auto-Rapih tab
    await tester.tap(find.text('Auto-Rapih').first);
    await tester.pumpAndSettle();
    expect(find.text('Siap Merapikan'), findsOneWidget);

    // Switch to Pindah D: tab
    await tester.tap(find.text('Pindah D:').first);
    await tester.pumpAndSettle();
    expect(find.text('Pindah ke D:'), findsOneWidget);

    // Switch to Karantina tab
    await tester.tap(find.text('Karantina').first);
    await tester.pumpAndSettle();
    expect(find.text('Karantina Kosong'), findsOneWidget);
  });

  testWidgets('Media FileCandidateCard renders thumbnail widget cleanly', (WidgetTester tester) async {
    final videoFile = ScannedFile(
      id: 'm1',
      path: r'C:\Users\Test\Videos\clip.mp4',
      filename: 'clip.mp4',
      sizeBytes: 12000000,
      humanSize: '11.4 MB',
      category: FileCategory.media,
      reason: 'Video · 10 hari',
      recommendedForDeletion: false,
      mediaType: 'video',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FileCandidateCard(file: videoFile, onToggle: () {}),
        ),
      ),
    );

    expect(find.text('clip.mp4'), findsOneWidget);
    expect(find.text('Media'), findsOneWidget);
  });
}
