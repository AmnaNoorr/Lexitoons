// import 'package:flutter/material.dart';
// import 'screens/lexitoons_game_screen.dart';

// void main() {
//   WidgetsFlutterBinding.ensureInitialized();
//   runApp(const LexitoonsApp());
// }

// class LexitoonsApp extends StatelessWidget {
//   const LexitoonsApp({Key? key}) : super(key: key);

//   @override
//   Widget build(BuildContext context) {
//     return MaterialApp(
//       title: 'Lexitoons Screening',
//       debugShowCheckedModeBanner: false,
//       theme: ThemeData(
//         fontFamily: 'Arial', // You can add a custom Urdu font later
//         primarySwatch: Colors.amber,
//       ),
//       home: const ParkSceneScreen(),
//     );
//   }
// }

import 'package:flutter/material.dart';
import 'tracing/letter_trace_screen.dart';

void main() => runApp(const TraceDemoApp());

class TraceDemoApp extends StatelessWidget {
  const TraceDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Urdu Letter Tracing',
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.green),
      home: const LetterTraceScreen(
        svgAsset: 'dataset/urdu/family_of_bay/bay/bay.svg',
        traceJsonAsset: 'dataset/urdu/family_of_bay/bay/bay.trace.json',
      ),
    );
  }
}