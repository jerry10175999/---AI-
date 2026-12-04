import 'package:flutter/material.dart';

class ContactPage extends StatelessWidget {
  const ContactPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('緊急聯絡人'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Card(
            child: ListTile(
              leading: CircleAvatar(
                child: Icon(Icons.family_restroom),
              ),
              title: Text('家屬聯絡人'),
              subtitle: Text('尚未設定電話'),
              trailing: Icon(Icons.edit),
            ),
          ),
          const Card(
            child: ListTile(
              leading: CircleAvatar(
                child: Icon(Icons.school),
              ),
              title: Text('校園管理人員'),
              subtitle: Text('尚未設定電話'),
              trailing: Icon(Icons.edit),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('新增聯絡人表單將在下一階段加入'),
                ),
              );
            },
            icon: const Icon(Icons.person_add),
            label: const Text('新增緊急聯絡人'),
          ),
        ],
      ),
    );
  }
}
