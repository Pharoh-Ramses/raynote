import 'dart:async';

import 'package:flutter/services.dart';
import 'package:glasses_recorder/models/app_settings.dart';
import 'package:glasses_recorder/models/recording.dart';
import 'package:glasses_recorder/services/transcription_service.dart';
import 'package:glasses_recorder/theme.dart';
import 'package:glasses_recorder/widgets/waveform_view.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

class NoteDetailScreen extends StatefulWidget {
  const NoteDetailScreen({
    super.key,
    required this.note,
    required this.settings,
    required this.transcriptionService,
    required this.onNoteUpdated,
    required this.onDelete,
    required this.onOpenSettings,
  });

  final RecordingNote note;
  final AppSettings settings;
  final TranscriptionService transcriptionService;
  final Future<void> Function(RecordingNote updated) onNoteUpdated;
  final Future<void> Function(RecordingNote note) onDelete;
  final Future<AppSettings?> Function() onOpenSettings;

  @override
  State<NoteDetailScreen> createState() => _NoteDetailScreenState();
}

class _NoteDetailScreenState extends State<NoteDetailScreen> {
  static const _speeds = [1.0, 1.25, 1.5, 2.0];

  late RecordingNote _note;
  late AppSettings _settings;
  late AudioPlayer _player;
  late TextEditingController _userNotesController;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<PlayerState>? _playerStateSub;
  Timer? _notesDebounce;

  int _tabIndex = 0; // 0: Summary, 1: Transcript, 2: Notes
  Duration _position = Duration.zero;
  Duration _totalDuration = Duration.zero;
  bool _playing = false;
  bool _audioLoaded = false;
  int _speedIndex = 0;
  late SummaryTemplate _selectedTemplate;

  @override
  void initState() {
    super.initState();
    _note = widget.note;
    _settings = widget.settings;
    _selectedTemplate = _note.summary?.template ?? _settings.defaultTemplate;
    _totalDuration = _note.duration;
    _userNotesController = TextEditingController(text: _note.userNotes);
    if (!_note.hasSummary && _note.hasTranscript) {
      _tabIndex = 1;
    }

    _player = AudioPlayer();
    _positionSub = _player.positionStream.listen((pos) {
      if (!mounted) return;
      setState(() => _position = pos);
    });
    _playerStateSub = _player.playerStateStream.listen((state) {
      if (!mounted) return;
      final completed = state.processingState == ProcessingState.completed;
      setState(() {
        _playing = state.playing && !completed;
        if (completed) _position = Duration.zero;
      });
      if (completed) {
        unawaited(_player.pause());
        unawaited(_player.seek(Duration.zero));
      }
    });
  }

  @override
  void dispose() {
    _notesDebounce?.cancel();
    _userNotesController.dispose();
    unawaited(_positionSub?.cancel());
    unawaited(_playerStateSub?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _ensureAudioLoaded() async {
    if (_audioLoaded) return;
    final duration = await _player.setAudioSource(
      AudioSource.file(_note.file.path),
    );
    _audioLoaded = true;
    if (duration != null && mounted) {
      setState(() => _totalDuration = duration);
    }
  }

  Future<void> _togglePlay() async {
    try {
      if (_playing) {
        await _player.pause();
        return;
      }
      await _ensureAudioLoaded();
      await _player.play();
    } catch (error) {
      _showToast('Playback failed: $error');
    }
  }

  Future<void> _seekTo(Duration target) async {
    final maxMs = _totalDuration.inMilliseconds;
    final clampedMs = target.inMilliseconds.clamp(0, maxMs > 0 ? maxMs : 0);
    final clamped = Duration(milliseconds: clampedMs);
    try {
      await _ensureAudioLoaded();
      await _player.seek(clamped);
      if (mounted) setState(() => _position = clamped);
    } catch (error) {
      _showToast('Seek failed: $error');
    }
  }

  Future<void> _seekToSegment(TranscriptSegment segment) async {
    await _seekTo(segment.start);
    if (!_playing) {
      await _togglePlay();
    }
  }

  Future<void> _cycleSpeed() async {
    final next = (_speedIndex + 1) % _speeds.length;
    setState(() => _speedIndex = next);
    try {
      await _player.setSpeed(_speeds[next]);
    } catch (_) {
      // Ignore if audio hasn't loaded yet; speed applies on next change.
    }
  }

  Future<void> _commitNote(RecordingNote updated) async {
    setState(() => _note = updated);
    await widget.onNoteUpdated(updated);
  }

  Future<void> _renameDialog() async {
    final controller = TextEditingController(text: _note.title);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Rename note'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Note title'),
            onSubmitted: (value) => Navigator.pop(context, value.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (newTitle == null || newTitle.isEmpty || newTitle == _note.title) return;
    await _commitNote(_note.copyWith(title: newTitle));
  }

  Future<void> _openSettings() async {
    final updated = await widget.onOpenSettings();
    if (updated != null && mounted) {
      setState(() => _settings = updated);
    }
  }

  Future<void> _runTranscribeAndSummarize() async {
    if (_note.isProcessing) return;
    if (!_settings.isConfigured) {
      _showToast('Add an API key in Settings to transcribe.');
      await _openSettings();
      if (!_settings.isConfigured) return;
    }

    await _commitNote(
      _note.copyWith(
        status: TranscriptionStatus.transcribing,
        clearError: true,
      ),
    );

    try {
      final result = await widget.transcriptionService.transcribeAndSummarize(
        audioFile: _note.file,
        settings: _settings,
        template: _selectedTemplate,
        onStageChanged: (stage) {
          if (!mounted) return;
          unawaited(_commitNote(_note.copyWith(status: stage)));
        },
      );
      if (!mounted) return;
      final isDefaultTitle =
          _note.title == RecordingNote.defaultTitleFor(_note.createdAt);
      final updated = _note.copyWith(
        title: (isDefaultTitle && result.suggestedTitle != null)
            ? result.suggestedTitle
            : _note.title,
        transcript: result.transcript,
        segments: result.segments,
        summary: result.summary,
        status: TranscriptionStatus.ready,
        clearError: true,
      );
      await _commitNote(updated);
      if (mounted && updated.hasSummary) {
        setState(() => _tabIndex = 0);
      }
    } catch (error) {
      if (!mounted) return;
      await _commitNote(
        _note.copyWith(
          status: TranscriptionStatus.error,
          errorMessage: error.toString(),
        ),
      );
    }
  }

  Future<void> _regenerateSummary(SummaryTemplate template) async {
    if (_note.isProcessing || !_note.hasTranscript) return;
    if (!_settings.isConfigured) {
      _showToast('Add an API key in Settings to regenerate summaries.');
      await _openSettings();
      if (!_settings.isConfigured) return;
    }

    setState(() => _selectedTemplate = template);
    await _commitNote(
      _note.copyWith(
        status: TranscriptionStatus.summarizing,
        clearError: true,
      ),
    );

    try {
      final result = await widget.transcriptionService.summarizeTranscript(
        transcript: _note.transcript!,
        settings: _settings,
        template: template,
      );
      if (!mounted) return;
      await _commitNote(
        _note.copyWith(
          summary: result.summary,
          status: TranscriptionStatus.ready,
          clearError: true,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      await _commitNote(
        _note.copyWith(
          status: TranscriptionStatus.error,
          errorMessage: error.toString(),
        ),
      );
    }
  }

  Future<void> _toggleActionItem(int index) async {
    final summary = _note.summary;
    if (summary == null || index < 0 || index >= summary.actionItems.length) {
      return;
    }
    final items = [...summary.actionItems];
    items[index] = items[index].copyWith(completed: !items[index].completed);
    await _commitNote(
      _note.copyWith(summary: summary.copyWith(actionItems: items)),
    );
  }

  void _onUserNotesChanged(String value) {
    _notesDebounce?.cancel();
    _notesDebounce = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      unawaited(_commitNote(_note.copyWith(userNotes: value)));
    });
  }

  Future<void> _copyText(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    _showToast('$label copied to clipboard.');
  }

  Future<void> _confirmDelete() async {
    final p = context.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete recording?'),
        content: Text(
          'This removes "${_note.title}" along with its audio file and transcript.',
          style: TextStyle(color: p.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Delete', style: TextStyle(color: p.recordRed)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _player.stop();
    await widget.onDelete(_note);
    if (mounted) Navigator.pop(context);
  }

  void _showToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final totalMs = _totalDuration.inMilliseconds;
    final progress = totalMs > 0
        ? (_position.inMilliseconds / totalMs).clamp(0.0, 1.0)
        : 0.0;

    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: 'Copy note as Markdown',
            onPressed: () => _copyText(_note.toMarkdown(), 'Note'),
            icon: const Icon(Icons.copy_all_outlined, size: 21),
          ),
          PopupMenuButton<String>(
            color: p.surface,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: p.border),
            ),
            onSelected: (value) {
              switch (value) {
                case 'rename':
                  unawaited(_renameDialog());
                case 'retranscribe':
                  unawaited(_runTranscribeAndSummarize());
                case 'copy_transcript':
                  if (_note.hasTranscript) {
                    unawaited(_copyText(_note.transcript!, 'Transcript'));
                  }
                case 'delete':
                  unawaited(_confirmDelete());
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'rename', child: Text('Rename note')),
              const PopupMenuItem(
                value: 'retranscribe',
                child: Text('Transcribe / refresh AI'),
              ),
              if (_note.hasTranscript)
                const PopupMenuItem(
                  value: 'copy_transcript',
                  child: Text('Copy transcript'),
                ),
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'delete',
                child: Text(
                  'Delete recording',
                  style: TextStyle(color: p.recordRed),
                ),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 40),
        children: [
          // Title & metadata header
          InkWell(
            onTap: _renameDialog,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      _note.title,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 8, top: 6),
                    child: Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: p.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                formatShortDateTime(_note.createdAt),
                style: TextStyle(color: p.textSecondary, fontSize: 13),
              ),
              Text('·', style: TextStyle(color: p.textTertiary)),
              Text(
                formatClock(_totalDuration),
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 13,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text('·', style: TextStyle(color: p.textTertiary)),
              Text(
                formatFileSize(_note.bytes),
                style: TextStyle(color: p.textTertiary, fontSize: 12.5),
              ),
              if (_note.isSample)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.sky.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Sample',
                    style: TextStyle(
                      color: p.sky,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),

          // Audio player card with real WAV waveform scrubber
          Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: p.borderSubtle),
            ),
            child: Column(
              children: [
                PlaybackWaveformScrubber(
                  bars: _note.waveform,
                  progress: progress,
                  isPlaying: _playing,
                  height: 54,
                  onSeekFraction: (fraction) {
                    final targetMs = (_totalDuration.inMilliseconds * fraction)
                        .round();
                    unawaited(_seekTo(Duration(milliseconds: targetMs)));
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      formatClock(_position),
                      style: TextStyle(
                        color: p.textSecondary,
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      formatClock(_totalDuration),
                      style: TextStyle(
                        color: p.textTertiary,
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Material(
                      color: p.surfaceHigh,
                      borderRadius: BorderRadius.circular(999),
                      child: InkWell(
                        onTap: _cycleSpeed,
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          width: 52,
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          alignment: Alignment.center,
                          child: Text(
                            '${_speeds[_speedIndex]}x',
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Back 10 seconds',
                          onPressed: () =>
                              _seekTo(_position - const Duration(seconds: 10)),
                          icon: Icon(Icons.replay_10, color: p.textSecondary),
                        ),
                        const SizedBox(width: 8),
                        Material(
                          color: _playing ? p.recordRed : p.accent,
                          shape: const CircleBorder(),
                          child: InkWell(
                            onTap: _togglePlay,
                            customBorder: const CircleBorder(),
                            child: SizedBox(
                              width: 52,
                              height: 52,
                              child: Icon(
                                _playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 30,
                                color: _playing ? Colors.white : p.accentInk,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Forward 10 seconds',
                          onPressed: () =>
                              _seekTo(_position + const Duration(seconds: 10)),
                          icon: Icon(Icons.forward_10, color: p.textSecondary),
                        ),
                      ],
                    ),
                    const SizedBox(width: 52),
                  ],
                ),
              ],
            ),
          ),

          if (_note.isProcessing) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: p.surfaceHigh,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.border),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: p.accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _note.status == TranscriptionStatus.transcribing
                          ? 'Transcribing audio with ${_settings.provider.label}…'
                          : 'Generating ${_selectedTemplate.label}…',
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (_note.status == TranscriptionStatus.error &&
              _note.errorMessage != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.errorBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.errorBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _note.errorMessage!,
                    style: TextStyle(
                      color: p.errorText,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      OutlinedButton(
                        onPressed: _runTranscribeAndSummarize,
                        child: const Text('Retry'),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: _openSettings,
                        child: const Text('Settings'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 20),

          // Plaud-style segmented switcher
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: p.surfaceHigh,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.borderSubtle),
            ),
            child: Row(
              children: [
                _SegmentTab(
                  label: 'Summary',
                  selected: _tabIndex == 0,
                  onTap: () => setState(() => _tabIndex = 0),
                ),
                _SegmentTab(
                  label: 'Transcript',
                  selected: _tabIndex == 1,
                  onTap: () => setState(() => _tabIndex = 1),
                ),
                _SegmentTab(
                  label: 'Notes',
                  selected: _tabIndex == 2,
                  onTap: () => setState(() => _tabIndex = 2),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          if (_tabIndex == 0) _buildSummaryTab(p),
          if (_tabIndex == 1) _buildTranscriptTab(p),
          if (_tabIndex == 2) _buildNotesTab(p),
        ],
      ),
    );
  }

  Widget _buildSummaryTab(AppPalette p) {
    final summary = _note.summary;
    if (summary == null) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: p.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.auto_awesome_outlined,
                  color: p.textPrimary,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Text(
                  'AI Summary & Action Items',
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Turn this glasses recording into a crisp overview, key takeaways, and checkable action items.',
              style: TextStyle(
                color: p.textSecondary,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in SummaryTemplate.values)
                  _TemplateChip(
                    label: t.label,
                    selected: _selectedTemplate == t,
                    onTap: () => setState(() => _selectedTemplate = t),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _note.isProcessing
                    ? null
                    : () => _note.hasTranscript
                          ? _regenerateSummary(_selectedTemplate)
                          : _runTranscribeAndSummarize(),
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: Text(
                  _note.hasTranscript
                      ? 'Generate ${_selectedTemplate.label}'
                      : 'Transcribe & Summarize',
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final t in SummaryTemplate.values) ...[
                _TemplateChip(
                  label: t.label,
                  selected: summary.template == t,
                  onTap: _note.isProcessing
                      ? null
                      : () => _regenerateSummary(t),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        _ContentBlock(
          label: 'OVERVIEW',
          child: SelectableText(
            summary.overview,
            style: TextStyle(color: p.textPrimary, fontSize: 14.5, height: 1.55),
          ),
        ),

        if (summary.keyPoints.isNotEmpty) ...[
          const SizedBox(height: 14),
          _ContentBlock(
            label: 'KEY TAKEAWAYS',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < summary.keyPoints.length; i++) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 5,
                        height: 5,
                        margin: const EdgeInsets.only(top: 8, right: 12),
                        decoration: BoxDecoration(
                          color: p.textSecondary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          summary.keyPoints[i],
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 14.5,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (i < summary.keyPoints.length - 1)
                    const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ],

        if (summary.actionItems.isNotEmpty) ...[
          const SizedBox(height: 14),
          _ContentBlock(
            label: 'ACTION ITEMS',
            child: Column(
              children: [
                for (var i = 0; i < summary.actionItems.length; i++)
                  InkWell(
                    onTap: () => _toggleActionItem(i),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            summary.actionItems[i].completed
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked,
                            size: 20,
                            color: summary.actionItems[i].completed
                                ? p.emerald
                                : p.textSecondary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              summary.actionItems[i].text,
                              style: TextStyle(
                                color: summary.actionItems[i].completed
                                    ? p.textTertiary
                                    : p.textPrimary,
                                fontSize: 14.5,
                                height: 1.45,
                                decoration: summary.actionItems[i].completed
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTranscriptTab(AppPalette p) {
    if (!_note.hasTranscript) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: p.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'No transcript yet',
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Transcribe with OpenAI Whisper, Groq, or Gemini to read, search, and jump to moments in the audio.',
              style: TextStyle(
                color: p.textSecondary,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _note.isProcessing ? null : _runTranscribeAndSummarize,
                icon: const Icon(Icons.subtitles_outlined, size: 18),
                label: const Text('Transcribe audio'),
              ),
            ),
          ],
        ),
      );
    }

    final words = _note.transcript!
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '$words words',
              style: TextStyle(color: p.textTertiary, fontSize: 12.5),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () => _copyText(_note.transcript!, 'Transcript'),
              icon: const Icon(Icons.copy_outlined, size: 15),
              label: const Text('Copy'),
              style: TextButton.styleFrom(foregroundColor: p.textSecondary),
            ),
          ],
        ),
        if (_note.segments.isNotEmpty) ...[
          for (final seg in _note.segments) _buildSegmentTile(p, seg),
        ] else
          _ContentBlock(
            label: 'FULL TRANSCRIPT',
            child: SelectableText(
              _note.transcript!,
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 14.5,
                height: 1.65,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSegmentTile(AppPalette p, TranscriptSegment segment) {
    final posSeconds = _position.inMilliseconds / 1000.0;
    final active =
        _playing &&
        posSeconds >= segment.startSeconds &&
        (segment.endSeconds <= segment.startSeconds ||
            posSeconds < segment.endSeconds);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: active ? p.surfaceHigh : p.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () => _seekToSegment(segment),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: active
                    ? p.recordRed.withValues(alpha: 0.55)
                    : p.borderSubtle,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? p.recordRed.withValues(alpha: 0.14)
                            : p.surfaceHigh,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        formatClock(segment.start),
                        style: TextStyle(
                          color: active ? p.recordRed : p.textSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.play_arrow_rounded,
                      size: 16,
                      color: active ? p.recordRed : p.textTertiary,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  segment.text,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 14.5,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNotesTab(AppPalette p) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'PERSONAL NOTES',
            style: TextStyle(
              color: p.textTertiary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _userNotesController,
            onChanged: _onUserNotesChanged,
            minLines: 6,
            maxLines: 14,
            style: TextStyle(color: p.textPrimary, fontSize: 14.5, height: 1.55),
            decoration: const InputDecoration(
              hintText:
                  'Jot down context, names, links, or follow-ups for this recording…',
              fillColor: Colors.transparent,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentTab extends StatelessWidget {
  const _SegmentTab({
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
    return Expanded(
      child: Material(
        color: selected ? p.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: selected ? Border.all(color: p.border) : null,
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: selected ? p.textPrimary : p.textSecondary,
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TemplateChip extends StatelessWidget {
  const _TemplateChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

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
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? p.accent : p.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? p.accentInk : p.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _ContentBlock extends StatelessWidget {
  const _ContentBlock({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: p.textTertiary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
