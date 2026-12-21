import 'package:flutter/material.dart';

void main() {
  runApp(const SribeesWholesaleApp());
}

class SribeesWholesaleApp extends StatelessWidget {
  const SribeesWholesaleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Sribees Wholesale',
      home: Scaffold(body: Center(child: Text('Sribees Wholesale'))),
    );
  }
}
