import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

class EmergencyContact {
  const EmergencyContact({
    required this.name,
    required this.relationship,
    required this.phone,
    required this.isPrimary,
  });

  final String name;
  final String relationship;
  final String phone;
  final bool isPrimary;

  EmergencyContact copyWith({
    String? name,
    String? relationship,
    String? phone,
    bool? isPrimary,
  }) {
    return EmergencyContact(
      name: name ?? this.name,
      relationship: relationship ?? this.relationship,
      phone: phone ?? this.phone,
      isPrimary: isPrimary ?? this.isPrimary,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'relationship': relationship,
      'phone': phone,
      'isPrimary': isPrimary,
    };
  }

  factory EmergencyContact.fromJson(Map<String, dynamic> json) {
    return EmergencyContact(
      name: json['name'] as String? ?? '',
      relationship: json['relationship'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      isPrimary: json['isPrimary'] as bool? ?? false,
    );
  }
}

class EmergencyContactPage extends StatefulWidget {
  const EmergencyContactPage({super.key});

  @override
  State<EmergencyContactPage> createState() => _EmergencyContactPageState();
}

class _EmergencyContactPageState extends State<EmergencyContactPage> {
  static const String _storageKey = 'emergency_contacts';
  static const int _maximumContacts = 10;

  final List<EmergencyContact> _contacts = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  Future<void> _loadContacts() async {
    try {
      final SharedPreferences preferences =
      await SharedPreferences.getInstance();
      final String? savedData = preferences.getString(_storageKey);

      if (savedData != null && savedData.isNotEmpty) {
        final List<dynamic> decoded = jsonDecode(savedData) as List<dynamic>;

        _contacts
          ..clear()
          ..addAll(
            decoded.map(
                  (dynamic item) => EmergencyContact.fromJson(
                Map<String, dynamic>.from(item as Map),
              ),
            ),
          );

        _sortContacts();
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('讀取聯絡人失敗：$error'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _saveContacts() async {
    final SharedPreferences preferences =
    await SharedPreferences.getInstance();
    final String encoded = jsonEncode(
      _contacts.map((EmergencyContact contact) => contact.toJson()).toList(),
    );
    await preferences.setString(_storageKey, encoded);
  }

  void _sortContacts() {
    _contacts.sort((EmergencyContact a, EmergencyContact b) {
      if (a.isPrimary == b.isPrimary) return 0;
      return a.isPrimary ? -1 : 1;
    });
  }

  Future<void> _openAddPage() async {
    if (_contacts.length >= _maximumContacts) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('最多只能新增 10 位緊急聯絡人')),
      );
      return;
    }

    final EmergencyContact? result =
    await Navigator.of(context).push<EmergencyContact>(
      MaterialPageRoute<EmergencyContact>(
        builder: (_) => ContactFormPage(
          initialIsPrimary: _contacts.isEmpty,
        ),
      ),
    );

    if (result == null || !mounted) return;

    setState(() {
      if (result.isPrimary) {
        for (int index = 0; index < _contacts.length; index++) {
          _contacts[index] = _contacts[index].copyWith(isPrimary: false);
        }
      }
      _contacts.add(result);
      _sortContacts();
    });

    await _saveContacts();
  }

  Future<void> _openEditPage(int index) async {
    final EmergencyContact originalContact = _contacts[index];

    final EmergencyContact? result =
    await Navigator.of(context).push<EmergencyContact>(
      MaterialPageRoute<EmergencyContact>(
        builder: (_) => ContactFormPage(
          contact: originalContact,
          initialIsPrimary: originalContact.isPrimary,
        ),
      ),
    );

    if (result == null || !mounted) return;

    setState(() {
      if (result.isPrimary) {
        for (int itemIndex = 0; itemIndex < _contacts.length; itemIndex++) {
          _contacts[itemIndex] =
              _contacts[itemIndex].copyWith(isPrimary: false);
        }
      }
      _contacts[index] = result;
      _sortContacts();
    });

    await _saveContacts();
  }

  Future<void> _setPrimaryContact(int selectedIndex) async {
    setState(() {
      for (int index = 0; index < _contacts.length; index++) {
        _contacts[index] = _contacts[index].copyWith(
          isPrimary: index == selectedIndex,
        );
      }
      _sortContacts();
    });

    await _saveContacts();
  }

  Future<void> _deleteContact(int index) async {
    setState(() {
      final bool removedPrimary = _contacts[index].isPrimary;

      _contacts.removeAt(index);

      if (removedPrimary && _contacts.isNotEmpty) {
        _contacts[0] = _contacts[0].copyWith(
          isPrimary: true,
        );
      }

      _sortContacts();
    });

    await _saveContacts();
  }

  Future<void> _callPhone(String phone) async {
    final String normalizedPhone =
    phone.replaceAll(RegExp(r'[\s\-()]'), '');

    final Uri phoneUri = Uri(
      scheme: 'tel',
      path: normalizedPhone,
    );

    try {
      final bool launched = await launchUrl(
        phoneUri,
        mode: LaunchMode.externalApplication,
      );

      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('無法開啟手機撥號功能'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('撥號失敗：$error'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  String _firstCharacter(String value) {
    final String trimmed = value.trim();
    if (trimmed.isEmpty) return '?';
    return trimmed.substring(0, 1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('緊急聯絡人'),
        centerTitle: true,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAddPage,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('新增聯絡人'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _contacts.isEmpty
          ? _buildEmptyState()
          : _buildContactList(),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.contact_phone_outlined,
              size: 82,
              color: Colors.grey.shade500,
            ),
            const SizedBox(height: 18),
            const Text(
              '尚未設定緊急聯絡人',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '新增家屬、老師、教官或校園管理人員，\n之後可在跌倒事件發生時通知他們。',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: _openAddPage,
              icon: const Icon(Icons.person_add),
              label: const Text('新增聯絡人'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContactList() {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      itemCount: _contacts.length,
      separatorBuilder: (BuildContext context, int index) =>
      const SizedBox(height: 10),
      itemBuilder: (BuildContext context, int index) {
        final EmergencyContact contact = _contacts[index];

        return Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: ListTile(
              contentPadding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
              leading: CircleAvatar(
                child: Text(_firstCharacter(contact.name)),
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      contact.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (contact.isPrimary)
                    const Padding(
                      padding: EdgeInsets.only(left: 8),
                      child: Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(Icons.star, size: 16),
                        label: Text('主要'),
                      ),
                    ),
                ],
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${contact.relationship}\n${contact.phone}'),
              ),
              isThreeLine: true,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: '撥打 ${contact.phone}',
                    icon: const Icon(
                      Icons.phone,
                      color: Colors.green,
                    ),
                    onPressed: () => _callPhone(contact.phone),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (String value) async {
                      switch (value) {
                        case 'primary':
                          await _setPrimaryContact(index);
                          break;
                        case 'edit':
                          await _openEditPage(index);
                          break;
                        case 'delete':
                          await _deleteContact(index);
                          break;
                      }
                    },
                    itemBuilder: (BuildContext context) => [
                      if (!contact.isPrimary)
                        const PopupMenuItem<String>(
                          value: 'primary',
                          child: Text('設為主要聯絡人'),
                        ),
                      const PopupMenuItem<String>(
                        value: 'edit',
                        child: Text('編輯'),
                      ),
                      const PopupMenuItem<String>(
                        value: 'delete',
                        child: Text(
                          '刪除',
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class ContactFormPage extends StatefulWidget {
  const ContactFormPage({
    super.key,
    this.contact,
    required this.initialIsPrimary,
  });

  final EmergencyContact? contact;
  final bool initialIsPrimary;

  @override
  State<ContactFormPage> createState() => _ContactFormPageState();
}

class _ContactFormPageState extends State<ContactFormPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _relationshipController;
  late final TextEditingController _phoneController;

  late bool _isPrimary;
  bool _isSaving = false;

  bool get _isEditing => widget.contact != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.contact?.name ?? '');
    _relationshipController =
        TextEditingController(text: widget.contact?.relationship ?? '');
    _phoneController = TextEditingController(text: widget.contact?.phone ?? '');
    _isPrimary = widget.contact?.isPrimary ?? widget.initialIsPrimary;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _relationshipController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  static String _normalizePhone(String value) {
    return value.replaceAll(RegExp(r'[\s\-()]'), '');
  }

  static String? _validatePhone(String? value) {
    final String phone = _normalizePhone(value ?? '');

    if (phone.isEmpty) {
      return '請輸入電話號碼';
    }

    if (!RegExp(r'^\+?\d{8,15}$').hasMatch(phone)) {
      return '請輸入 8～15 位有效電話號碼';
    }

    return null;
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isSaving = true;
    });

    final EmergencyContact result = EmergencyContact(
      name: _nameController.text.trim(),
      relationship: _relationshipController.text.trim(),
      phone: _normalizePhone(_phoneController.text),
      isPrimary: _isPrimary,
    );

    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '編輯緊急聯絡人' : '新增緊急聯絡人'),
        centerTitle: true,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextFormField(
              controller: _nameController,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: '姓名',
                hintText: '例如：王小明',
                prefixIcon: Icon(Icons.person_outline),
                border: OutlineInputBorder(),
              ),
              validator: (String? value) {
                if (value == null || value.trim().isEmpty) {
                  return '請輸入姓名';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _relationshipController,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: '關係或職稱',
                hintText: '例如：父親、老師、教官',
                prefixIcon: Icon(Icons.badge_outlined),
                border: OutlineInputBorder(),
              ),
              validator: (String? value) {
                if (value == null || value.trim().isEmpty) {
                  return '請輸入關係或職稱';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _save(),
              decoration: const InputDecoration(
                labelText: '電話號碼',
                hintText: '例如：0912345678',
                prefixIcon: Icon(Icons.phone_outlined),
                border: OutlineInputBorder(),
              ),
              validator: _validatePhone,
            ),
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              child: SwitchListTile(
                secondary: const Icon(Icons.star_outline),
                title: const Text('設為主要聯絡人'),
                subtitle: const Text('跌倒事件發生時優先通知'),
                value: _isPrimary,
                onChanged: (bool value) {
                  setState(() {
                    _isPrimary = value;
                  });
                },
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: _isSaving ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(_isSaving ? '儲存中...' : '儲存聯絡人'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
