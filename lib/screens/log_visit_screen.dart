import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../models/visit.dart';
import '../sync/sync_coordinator.dart';
import '../ui/visit_presentation.dart';
import '../widgets/visit_photo.dart';

/// Second screen: quick field form to record a shop visit locally.
class LogVisitScreen extends StatefulWidget {
  const LogVisitScreen({
    super.key,
    required this.coordinator,
    this.imagePicker,
  });

  final SyncCoordinator coordinator;
  final ImagePicker? imagePicker;

  @override
  State<LogVisitScreen> createState() => _LogVisitScreenState();
}

class _LogVisitScreenState extends State<LogVisitScreen> {
  final _formKey = GlobalKey<FormState>();
  final _shopNameController = TextEditingController();
  final _noteController = TextEditingController();

  VisitOutcome _selectedOutcome = VisitOutcome.orderPlaced;
  String? _tempPhotoPath;
  bool _isSaving = false;

  late final ImagePicker _picker = widget.imagePicker ?? ImagePicker();

  @override
  void dispose() {
    _shopNameController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1280,
        imageQuality: 80,
      );
      if (picked == null || !mounted) return;
      setState(() => _tempPhotoPath = picked.path);
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message ?? 'Camera or gallery unavailable on this device.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not attach photo on this device.'),
        ),
      );
    }
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _isSaving = true);
    try {
      await widget.coordinator.logVisit(
        shopName: _shopNameController.text,
        outcome: _selectedOutcome,
        note: _noteController.text,
        tempPhotoPath: _tempPhotoPath,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save locally: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final offline = !widget.coordinator.hasUsableSignal;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Log Shop Visit'),
        actions: [
          if (offline)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Chip(
                avatar: const Icon(Icons.cloud_off, size: 16),
                label: const Text('Offline Safe'),
                backgroundColor: const Color(0xFFFFF4E5),
                side: BorderSide.none,
                labelStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF9A3412),
                ),
              ),
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              key: const Key('shop_name_field'),
              controller: _shopNameController,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Shop name *',
                hintText: 'e.g. Patel Kirana Store',
                prefixIcon: Icon(Icons.storefront_outlined),
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Enter the shop name';
                }
                return null;
              },
            ),
            const SizedBox(height: 18),
            Text(
              'Outcome',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: VisitOutcome.values.map((outcome) {
                final selected = _selectedOutcome == outcome;
                final accent = outcome.color(scheme);
                return ChoiceChip(
                  key: Key('outcome_${outcome.name}'),
                  showCheckmark: false,
                  avatar: Icon(
                    outcome.icon,
                    size: 18,
                    color: selected ? accent : scheme.onSurfaceVariant,
                  ),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(outcome.label),
                      if (selected) ...[
                        const SizedBox(width: 6),
                        Icon(
                          Icons.check_circle,
                          size: 15,
                          color: accent,
                        ),
                      ],
                    ],
                  ),
                  labelStyle: TextStyle(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? accent : scheme.onSurface,
                  ),
                  selectedColor: accent.withValues(alpha: 0.14),
                  backgroundColor: scheme.surfaceContainerLow,
                  side: BorderSide(
                    color: selected
                        ? accent
                        : scheme.outlineVariant.withValues(alpha: 0.8),
                    width: selected ? 1.6 : 1.0,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  selected: selected,
                  onSelected: (_) =>
                      setState(() => _selectedOutcome = outcome),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),
            TextFormField(
              key: const Key('note_field'),
              controller: _noteController,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Visit note',
                hintText: 'Stock status, owner request, or next follow-up…',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Shop-front photo (optional)',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Stored on phone alongside the visit record.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 12),
                  if (_tempPhotoPath != null) ...[
                    Stack(
                      alignment: Alignment.topRight,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: VisitPhotoImage(
                            path: _tempPhotoPath!,
                            width: double.infinity,
                            height: 160,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: IconButton.filledTonal(
                            onPressed: () =>
                                setState(() => _tempPhotoPath = null),
                            icon: const Icon(Icons.delete_outline),
                            tooltip: 'Remove photo',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _pickPhoto(ImageSource.camera),
                          icon: const Icon(Icons.photo_camera_outlined),
                          label: const Text('Camera'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _pickPhoto(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library_outlined),
                          label: const Text('Gallery'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              key: const Key('save_visit_button'),
              onPressed: _isSaving ? null : _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(_isSaving ? 'Saving…' : 'Save Visit'),
            ),
          ],
        ),
      ),
    );
  }
}

