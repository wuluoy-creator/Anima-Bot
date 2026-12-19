// ignore_for_file: file_names

import 'package:flutter/material.dart';

import '../runtime/RuntimeSettingsPanel.dart';

class AccessLinksSettingsPanel extends StatelessWidget {
  const AccessLinksSettingsPanel({super.key, required this.onOpenProfile});

  final VoidCallback onOpenProfile;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: <Widget>[
        RuntimeSettingsPanel(embedded: true, onOpenProfile: onOpenProfile),
      ],
    );
  }
}
