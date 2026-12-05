import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:glasses_recorder/models/app_settings.dart';
import 'package:glasses_recorder/models/recording.dart';
import 'package:glasses_recorder/theme.dart';
import 'package:material_ui/material_ui.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.initialSettings,
    required this.onSave,
    this.onThemeModeChanged,
    this.onCreateSample,
  });

  final AppSettings initialSettings;
  final Future<void> Function(AppSettings settings) onSave;
  final ValueChanged<AppThemeMode>? onThemeModeChanged;
  final Future<void> Function()? onCreateSample;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late AiProvider _provider;
  late TextEditingController _apiKeyController;
  late TextEditingController _baseUrlController;
  late TextEditingController _transcriptionModelController;
  late TextEditingController _summaryModelController;
  late SummaryTemplate _defaultTemplate;
  late bool _autoTranscribe;
  late AppThemeMode _themeMode;
  bool _obscureKey = true;
  bool _showAdvanced = false;
  bool _saving = false;
  bool _creatingSample = false;

  @override
  void initState() {
    super.initState();
    final s = widget.initialSettings;
    _provider = s.provider;
    _apiKeyController = TextEditingController(text: s.apiKey);
    _baseUrlController = TextEditingController(text: s.customBaseUrl);
    _transcriptionModelController = TextEditingController(
      text: s.transcriptionModel,
    );
    _summaryModelController = TextEditingController(text: s.summaryModel);
    _defaultTemplate = s.defaultTemplate;
    _autoTranscribe = s.autoTranscribe;
    _themeMode = s.themeMode;
    _showAdvanced =
        s.transcriptionModel.trim().isNotEmpty ||
        s.summaryModel.trim().isNotEmpty;
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    _baseUrlController.dispose();
    _transcriptionModelController.dispose();
    _summaryModelController.dispose();
    super.dispose();
  }

  AppSettings _collectSettings() {
    return AppSettings(
      provider: _provider,
      apiKey: _apiKeyController.text.trim(),
      customBaseUrl: _baseUrlController.text.trim(),
      transcriptionModel: _transcriptionModelController.text.trim(),
      summaryModel: _summaryModelController.text.trim(),
      defaultTemplate: _defaultTemplate,
      autoTranscribe: _autoTranscribe,
      themeMode: _themeMode,
    );
  }

  void _selectThemeMode(AppThemeMode mode) {
    if (_themeMode == mode) return;
    setState(() => _themeMode = mode);
    widget.onThemeModeChanged?.call(mode);
    unawaited(widget.onSave(_collectSettings()));
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final updated = _collectSettings();
      await widget.onSave(updated);
      widget.onThemeModeChanged?.call(updated.themeMode);
      if (!mounted) return;
      Navigator.pop(context, updated);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _handleCreateSample() async {
    final handler = widget.onCreateSample;
    if (handler == null || _creatingSample) return;
    setState(() => _creatingSample = true);
    try {
      await handler();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Added sample note to library.')),
      );
      Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _creatingSample = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton(
              onPressed: _saving ? null : _save,
              child: Text(
                _saving ? 'Saving…' : 'Save',
                style: TextStyle(
                  color: p.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          const _SectionHeader('APPEARANCE'),
          const SizedBox(height: 10),
          _SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Theme',
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: p.surfaceHigh,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      _ThemeOption(
                        icon: Icons.brightness_auto_outlined,
                        label: AppThemeMode.system.label,
                        selected: _themeMode == AppThemeMode.system,
                        onTap: () => _selectThemeMode(AppThemeMode.system),
                      ),
                      _ThemeOption(
                        icon: Icons.light_mode_outlined,
                        label: AppThemeMode.light.label,
                        selected: _themeMode == AppThemeMode.light,
                        onTap: () => _selectThemeMode(AppThemeMode.light),
                      ),
                      _ThemeOption(
                        icon: Icons.dark_mode_outlined,
                        label: AppThemeMode.dark.label,
                        selected: _themeMode == AppThemeMode.dark,
                        onTap: () => _selectThemeMode(AppThemeMode.dark),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const _SectionHeader('AI TRANSCRIPTION & SUMMARY'),
          const SizedBox(height: 10),
          _SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Provider',
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final provider in AiProvider.values)
                      _ChoicePill(
                        label: provider.label,
                        selected: _provider == provider,
                        onTap: () => setState(() => _provider = provider),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _provider.subtitle,
                  style: TextStyle(color: p.textTertiary, fontSize: 12.5),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: _apiKeyController,
                  obscureText: _obscureKey,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: _provider == AiProvider.custom
                        ? 'API key (optional)'
                        : '${_provider.label} API key',
                    hintText: _provider.keyHint,
                    suffixIcon: IconButton(
                      tooltip: _obscureKey ? 'Show key' : 'Hide key',
                      onPressed: () =>
                          setState(() => _obscureKey = !_obscureKey),
                      icon: Icon(
                        _obscureKey
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 20,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                ),
                if (_provider == AiProvider.custom) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _baseUrlController,
                    autocorrect: false,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: 'Base URL (OpenAI-compatible)',
                      hintText: _provider.defaultBaseUrl,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  'Stored locally on this device only. Sent directly to your chosen provider when transcribing.',
                  style: TextStyle(
                    color: p.textTertiary,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () => setState(() => _showAdvanced = !_showAdvanced),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Text(
                          'Model overrides',
                          style: TextStyle(
                            color: p.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const Spacer(),
                        Icon(
                          _showAdvanced
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          size: 18,
                          color: p.textTertiary,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_showAdvanced) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _transcriptionModelController,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'Transcription model',
                      hintText: _provider.defaultTranscriptionModel,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _summaryModelController,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'Summary model',
                      hintText: _provider.defaultSummaryModel,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 24),
          const _SectionHeader('WORKFLOW'),
          const SizedBox(height: 10),
          _SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _autoTranscribe,
                  activeThumbColor: p.accentInk,
                  activeTrackColor: p.accent,
                  onChanged: (value) => setState(() => _autoTranscribe = value),
                  title: Text(
                    'Auto-transcribe after stop',
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(
                    'Automatically transcribe and generate a note when recording finishes.',
                    style: TextStyle(color: p.textTertiary, fontSize: 12.5),
                  ),
                ),
                const Divider(height: 24),
                Text(
                  'Default note template',
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final template in SummaryTemplate.values)
                      _ChoicePill(
                        label: template.label,
                        selected: _defaultTemplate == template,
                        onTap: () =>
                            setState(() => _defaultTemplate = template),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _defaultTemplate.description,
                  style: TextStyle(color: p.textTertiary, fontSize: 12.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const _SectionHeader('RAY-BAN META HARDWARE'),
          const SizedBox(height: 10),
          const _SettingsCard(
            child: Column(
              children: [
                _InfoRow(label: 'Audio format', value: 'PCM16 · 16 kHz Mono'),
                Divider(height: 20),
                _InfoRow(label: 'Source', value: 'Meta Wearables DAT'),
                Divider(height: 20),
                _InfoRow(label: 'Callback scheme', value: 'raynote://'),
                Divider(height: 20),
                _InfoRow(label: 'DAT analytics', value: 'Opted out'),
              ],
            ),
          ),
          if (kDebugMode && widget.onCreateSample != null) ...[
            const SizedBox(height: 24),
            const _SectionHeader('DEVELOPER PREVIEW'),
            const SizedBox(height: 10),
            _SettingsCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Emulator sample note',
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Creates a playable 22-second WAV clip with a sample transcript, timestamps, and summary so you can inspect the full player and note UI without physical glasses.',
                    style: TextStyle(
                      color: p.textTertiary,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _creatingSample ? null : _handleCreateSample,
                      icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                      label: Text(
                        _creatingSample ? 'Creating…' : 'Add sample recording',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save settings'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Expanded(
      child: Material(
        color: selected ? p.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        elevation: 0,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: selected ? Border.all(color: p.border) : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: selected ? p.textPrimary : p.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? p.textPrimary : p.textSecondary,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(text, style: Theme.of(context).textTheme.labelSmall),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.borderSubtle),
      ),
      child: child,
    );
  }
}

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: selected ? p.accent : p.surfaceHigh,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? p.accent : p.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? p.accentInk : p.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        Text(label, style: TextStyle(color: p.textSecondary, fontSize: 13.5)),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            color: p.textPrimary,
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
