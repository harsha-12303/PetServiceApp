import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_config.dart';
import '../../../domain/forms/form_rules.dart';
import '../../../domain/repositories/admin_module_repository.dart';
import 'record_form_layout.dart';

const _contentTypes = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'pdf': 'application/pdf',
};

/// A top-level `fileUpload` field: the record's server images (which the
/// user may delete) plus newly picked files. Its value is a list of kept
/// URLs (String) and picked files ([ModuleFormFile]).
class RecordFileField extends StatefulWidget {
  const RecordFileField({
    super.key,
    required this.field,
    required this.metrics,
    required this.enabled,
    required this.onSaved,
  });

  final ModuleFormField field;
  final FormMetrics metrics;
  final bool enabled;
  final ValueChanged<List<Object>> onSaved;

  @override
  State<RecordFileField> createState() => _RecordFileFieldState();
}

class _RecordFileFieldState extends State<RecordFileField> {
  late final List<String> _kept = List.of(widget.field.initialFiles);
  final List<ModuleFormFile> _picked = [];
  bool _picking = false;

  ModuleFormField get _field => widget.field;

  List<Object> get _value => [..._kept, ..._picked];

  Future<void> _pick(FormFieldState<List<Object>> state) async {
    final extensions = allowedExtensions(_field);
    setState(() => _picking = true);
    String? error;
    try {
      final List<PlatformFile> files;
      final type = extensions.isEmpty ? FileType.any : FileType.custom;
      final allowed = extensions.isEmpty ? null : extensions;
      if (_field.multipleFiles) {
        files =
            await FilePicker.pickFiles(type: type, allowedExtensions: allowed);
      } else {
        final file =
            await FilePicker.pickFile(type: type, allowedExtensions: allowed);
        files = [if (file != null) file];
      }
      final picked = <ModuleFormFile>[];
      for (final file in files) {
        final bytes = await file.readAsBytes();
        final ext = file.extension?.toLowerCase() ?? '';
        picked.add(ModuleFormFile(file.name, bytes,
            _contentTypes[ext] ?? 'application/octet-stream'));
      }
      error = validateFiles(_field, picked);
      if (error == null && picked.isNotEmpty && mounted) {
        setState(() {
          if (!_field.multipleFiles) {
            _picked.clear();
            _kept.clear();
          }
          _picked.addAll(picked);
        });
        state.didChange(_value);
      }
    } on Exception {
      error = 'Could not open the selected files.';
    } finally {
      if (mounted) {
        setState(() => _picking = false);
        if (error != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error)));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.metrics;
    final enabled = widget.enabled && !_picking;
    return FormField<List<Object>>(
      initialValue: _value,
      validator: (_) {
        if (_field.isRequired && _value.isEmpty) {
          return requiredMessage(_field.input.label);
        }
        return validateFiles(_field, _picked);
      },
      onSaved: (_) => widget.onSaved(_value),
      builder: (state) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: EdgeInsets.all(m.isPhone ? 12 : 14),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color:
                    state.hasError ? const Color(0xFFB3261E) : AppColors.border,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_value.isEmpty)
                  const Text('No file selected',
                      style: TextStyle(color: AppColors.primary))
                else
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    for (final url in _kept)
                      _Thumb(
                        size: m.thumbnail,
                        label:
                            Uri.tryParse(url)?.pathSegments.lastOrNull ?? url,
                        image: Image.network(
                          ApiConfig.resolveImageUrl(url) ?? url,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(
                              Icons.insert_drive_file_outlined,
                              color: AppColors.primary),
                        ),
                        onRemove: !enabled
                            ? null
                            : () {
                                setState(() => _kept.remove(url));
                                state.didChange(_value);
                              },
                      ),
                    for (final file in _picked)
                      _Thumb(
                        size: m.thumbnail,
                        label: file.name,
                        image: file.contentType.startsWith('image/')
                            ? Image.memory(file.bytes, fit: BoxFit.cover)
                            : const Icon(Icons.insert_drive_file_outlined,
                                color: AppColors.primary),
                        onRemove: !enabled
                            ? null
                            : () {
                                setState(() => _picked.remove(file));
                                state.didChange(_value);
                              },
                      ),
                  ]),
                const SizedBox(height: 12),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: AppColors.background,
                      minimumSize: const Size(0, 46),
                    ),
                    onPressed: enabled ? () => _pick(state) : null,
                    icon: _picking
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.upload_file_outlined),
                    label: Text(
                      _value.isEmpty
                          ? 'Choose ${_field.input.label}'
                          : _field.multipleFiles
                              ? 'Add more'
                              : 'Replace',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (state.errorText case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 2),
              child: Text(error,
                  style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFB3261E),
                      fontWeight: FontWeight.w600)),
            )
          else if (_field.helperText case final helper?)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 2),
              child: Text(helper,
                  style:
                      const TextStyle(fontSize: 12, color: AppColors.primary)),
            ),
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.size,
    required this.label,
    required this.image,
    this.onRemove,
  });

  final double size;
  final String label;
  final Widget image;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(clipBehavior: Clip.none, children: [
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: Center(child: image),
              ),
              if (onRemove != null)
                Positioned(
                  top: -8,
                  right: -8,
                  child: Material(
                    color: const Color(0xFFB3261E),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: onRemove,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.close,
                            size: 16,
                            color: Colors.white,
                            semanticLabel: 'Remove $label'),
                      ),
                    ),
                  ),
                ),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(fontSize: 11, color: AppColors.primary)),
            ),
          ],
        ),
      );
}
