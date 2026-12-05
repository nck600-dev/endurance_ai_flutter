import 'package:flutter/material.dart';

class LiveCoachViewerPage extends StatefulWidget {
  const LiveCoachViewerPage({super.key});

  static String get prefKey => '';
  @override
  State<LiveCoachViewerPage> createState() => _LiveCoachViewerPageState();
}

class _LiveCoachViewerPageState extends State<LiveCoachViewerPage> {
  final TextEditingController _urlController = TextEditingController();

  @override
  void dispose() {
 _urlController.dispose();
 super.dispose();
  }

  @override
  Widget build(BuildContext context) {
 return Scaffold(
   appBar: AppBar(
     title: const Text('LiveCoach 即時監控'),
   ),
   body: Padding(
     padding: const EdgeInsets.all(16),
     child: Column(
       crossAxisAlignment: CrossAxisAlignment.stretch,
       children: [
         const Text(
           'LiveCoach 即時遙測檢視器',
           style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
         ),
         const SizedBox(height: 12),
         TextField(
           controller: _urlController,
           decoration: const InputDecoration(
             labelText: '遙測伺服器或 Tunnel 網址',
             hintText: 'https://...',
             border: OutlineInputBorder(),
           ),
         ),
         const SizedBox(height: 12),
         ElevatedButton.icon(
           onPressed: () {
             ScaffoldMessenger.of(context).showSnackBar(
               const SnackBar(content: Text('已儲存 LiveCoach 連線設定')),
             );
           },
           icon: const Icon(Icons.sensors),
           label: const Text('連線檢視'),
         ),
       ],
     ),
   ),
 );
  }
}