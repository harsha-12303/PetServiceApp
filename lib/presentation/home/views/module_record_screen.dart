import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_exception.dart';
import '../../../domain/repositories/admin_module_repository.dart';
import '../../shared/widgets/blueprint_dropdown.dart';
import '../../shared/widgets/searchable_option_field.dart';
import 'module_record_group.dart';
import '../../../domain/forms/form_rules.dart';
import 'record_file_field.dart';
import 'record_form_layout.dart';

class ModuleRecordScreen extends StatefulWidget {
  const ModuleRecordScreen({
    super.key,
    required this.load,
    required this.submit,
    required this.title,
    required this.sectionName,
  });

  final Future<ModuleRecordForm> Function() load;
  final Future<void> Function(ModuleRecordForm, Map<String, Object?>) submit;
  final String title;
  final String sectionName;

  @override
  State<ModuleRecordScreen> createState() => _ModuleRecordScreenState();
}

class _ModuleRecordScreenState extends State<ModuleRecordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _values = <String, Object?>{};
  final _draft = <String, String>{};
  late Future<ModuleRecordForm> _form = _loadForm();
  int _resetGeneration = 0;
  bool _saving = false;
  String? _error;

  Future<ModuleRecordForm> _loadForm() async {
    final form = await widget.load();
    _restoreDefaults(form);
    return form;
  }

  void _restoreDefaults(ModuleRecordForm form) {
    _draft
      ..clear()
      ..addEntries(
        form.fields
            .where((field) => field.initialValue?.isNotEmpty == true)
            .map((field) => MapEntry(field.input.field, field.initialValue!)),
      );
  }

  void _reset(ModuleRecordForm form) {
    setState(() {
      _restoreDefaults(form);
      _resetGeneration++;
      _error = null;
    });
  }

  void _changeValue(ModuleRecordForm form, String field, String? value) {
    if (_draft[field] == value) return;
    setState(() {
      if (value == null || value.isEmpty) {
        _draft.remove(field);
      } else {
        _draft[field] = value;
      }
      clearDependentFilterValues(
        _draft,
        field,
        form.fields.map((field) => field.input),
      );
    });
  }

  Future<void> _save(ModuleRecordForm form) async {
    if (_saving) return;
    final formState = _formKey.currentState!;
    final invalidFields = formState.validateGranularly();
    if (invalidFields.isNotEmpty) {
      FocusScope.of(context).unfocus();
      setState(() => _error = null);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final first = invalidFields.first;
        if (!mounted || !first.mounted) return;
        Scrollable.ensureVisible(first.context,
            duration: const Duration(milliseconds: 250), alignment: 0.15);
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      _values.clear();
      formState.save();
      await widget.submit(form, Map.of(_values));
      if (mounted) Navigator.of(context).pop(true);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is AppException
            ? error.message
            : 'Could not save the record.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final metrics = FormMetrics.of(context);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: AppColors.primarySoft,
        appBar: AppBar(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.onPrimary,
          surfaceTintColor: AppColors.primary,
          toolbarHeight: metrics.appBarHeight,
          titleSpacing: metrics.isPhone ? 4 : 8,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: metrics.appBarTitleSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                widget.sectionName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: metrics.isPhone ? 12 : 13.5,
                  color: AppColors.primaryTint,
                ),
              ),
            ],
          ),
        ),
        // In the bottom bar slot, Save stays in reach, snack bars appear
        // above it, and the keyboard covers it while typing.
        bottomNavigationBar: FutureBuilder<ModuleRecordForm>(
          future: _form,
          builder: (context, snapshot) =>
              snapshot.connectionState == ConnectionState.done &&
                      snapshot.hasData
                  ? LayoutBuilder(
                      builder: (context, constraints) => _actionBar(
                          context, snapshot.requireData, constraints.maxWidth),
                    )
                  : const SizedBox.shrink(),
        ),
        body: FutureBuilder<ModuleRecordForm>(
          future: _form,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              final error = snapshot.error;
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.error_outline,
                        size: 40, color: AppColors.primary),
                    const SizedBox(height: 12),
                    Text(
                      error is AppException
                          ? error.message
                          : 'Could not load the record form.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () {
                        final form = _loadForm();
                        setState(() {
                          _form = form;
                        });
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ]),
                ),
              );
            }
            return _buildForm(context, snapshot.requireData);
          },
        ),
      ),
    );
  }

  /// Landscape tablets and desktops put Organize beside the main fields.
  bool _sideBySide(ModuleRecordForm form, double width) {
    if (width < 900) return false;
    final visible = form.fields.where((field) => field.input.isVisible(_draft));
    return visible.any((field) => field.isRadio) &&
        visible.any((field) => !field.isRadio);
  }

  /// The width the form content and its action bar are both capped at.
  double _contentWidth(ModuleRecordForm form, double width) =>
      _sideBySide(form, width)
          ? FormMetrics.desktop.maxContentWidth
          : FormMetrics.forWidth(width).maxContentWidth;

  Widget _buildForm(BuildContext context, ModuleRecordForm form) {
    final visible = form.fields.where((field) => field.input.isVisible(_draft));
    final general = visible.where((field) => !field.isRadio).toList();
    final organize = visible.where((field) => field.isRadio).toList();
    return Form(
      key: _formKey,
      child: LayoutBuilder(builder: (context, constraints) {
        final m = FormMetrics.forWidth(constraints.maxWidth);
        final sideBySide = _sideBySide(form, constraints.maxWidth);
        final maxWidth = _contentWidth(form, constraints.maxWidth);
        return Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                    m.gutter, m.isPhone ? 12 : 24, m.gutter, m.gutter),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (form.details.isNotEmpty) ...[
                          _panel(
                            m,
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                FormSectionHeader(
                                  title: form.detailsTitle,
                                  icon: Icons.info_outline,
                                  metrics: m,
                                ),
                                SizedBox(height: m.isPhone ? 12 : 16),
                                ModuleRecordDetails(
                                  details: form.details,
                                  maxColumns: m.detailColumns,
                                ),
                              ],
                            ),
                          ),
                          SizedBox(height: m.panelGap),
                        ],
                        if (sideBySide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                  flex: 3,
                                  child: _section(
                                      m,
                                      form,
                                      'General Information',
                                      general,
                                      Icons.description_outlined)),
                              SizedBox(width: m.panelGap),
                              Expanded(
                                  flex: 2,
                                  child: _section(m, form, 'Organize', organize,
                                      Icons.category_outlined)),
                            ],
                          )
                        else ...[
                          if (general.isNotEmpty)
                            _section(m, form, 'General Information', general,
                                Icons.description_outlined),
                          if (general.isNotEmpty && organize.isNotEmpty)
                            SizedBox(height: m.panelGap),
                          if (organize.isNotEmpty)
                            _section(m, form, 'Organize', organize,
                                Icons.category_outlined),
                        ],
                        for (final group in form.groups)
                          if (group.input.isVisible(_draft)) ...[
                            SizedBox(height: m.panelGap),
                            _panel(
                              m,
                              ModuleRecordGroup(
                                key: ValueKey((group, _resetGeneration)),
                                group: group,
                                metrics: m,
                                enabled: !_saving && !form.readOnly,
                                canUpload: form.multipart || form.hasFiles,
                                onDeleteRow: form.deleteRow,
                                onSaved: (rows) =>
                                    _values[group.input.field] = rows,
                              ),
                            ),
                          ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      }),
    );
  }

  /// Save / Back stay pinned to the bottom so they are always in reach.
  Widget _actionBar(BuildContext context, ModuleRecordForm form, double width) {
    final m = FormMetrics.forWidth(width);
    final message = _error ??
        (form.createApi == null && !form.readOnly
            ? 'This form has no usable Save endpoint in its blueprint.'
            : null);
    final canReset = form.showResetButton && !form.readOnly;
    final back = OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: Size(m.isPhone ? 0 : 128, m.buttonHeight),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
      onPressed: _saving ? null : () => Navigator.of(context).pop(),
      child: Text(form.readOnly ? 'Close' : 'Back'),
    );
    final save = FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: Size(m.isPhone ? 0 : 168, m.buttonHeight),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
      ),
      onPressed: _saving || form.createApi == null ? null : () => _save(form),
      icon: _saving
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.check_rounded),
      label: Text(_saving ? 'Saving…' : 'Save'),
    );
    final reset = m.isPhone
        ? IconButton.outlined(
            tooltip: 'Reset',
            style: IconButton.styleFrom(
              minimumSize: Size.square(m.buttonHeight),
              side: const BorderSide(color: AppColors.border),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _saving ? null : () => _reset(form),
            icon: const Icon(Icons.restart_alt),
          )
        : TextButton.icon(
            onPressed: _saving ? null : () => _reset(form),
            icon: const Icon(Icons.restart_alt),
            label: const Text('Reset'),
          );

    final Widget buttons;
    if (m.isPhone) {
      buttons = Row(children: [
        if (canReset) ...[reset, const SizedBox(width: 10)],
        Expanded(flex: 2, child: back),
        if (!form.readOnly) ...[
          const SizedBox(width: 10),
          Expanded(flex: 3, child: save),
        ],
      ]);
    } else {
      buttons = Row(children: [
        if (canReset) reset,
        const Spacer(),
        back,
        if (!form.readOnly) ...[const SizedBox(width: 12), save],
      ]);
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.background,
        border: const Border(top: BorderSide(color: AppColors.border)),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: m.gutter, vertical: m.isPhone ? 10 : 14),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: _contentWidth(form, width)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (message != null) ...[
                    _messageBanner(message),
                    const SizedBox(height: 10),
                  ],
                  if (_saving && _generatesCsv) ...[
                    const _LineLoader(label: 'Generating CSV file…'),
                    const SizedBox(height: 12),
                  ],
                  buttons,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A form named for CSV (e.g. "Generate CSV") replies with a file.
  bool get _generatesCsv =>
      '${widget.title} ${widget.sectionName}'.toLowerCase().contains('csv');

  Widget _messageBanner(String message) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFDECEC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFF2B8B5)),
        ),
        child: Row(children: [
          const Icon(Icons.error_outline, size: 20, color: Color(0xFFB3261E)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xFF8C1D18),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ]),
      );

  String _summary(List<ModuleFormField> fields) {
    final required = fields.where((field) => field.isRequired).length;
    final count = '${fields.length} field${fields.length == 1 ? '' : 's'}';
    return required == 0 ? count : '$count · $required required';
  }

  Widget _section(FormMetrics m, ModuleRecordForm form, String title,
          List<ModuleFormField> fields, IconData icon) =>
      _panel(
        m,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FormSectionHeader(
              title: title,
              icon: icon,
              metrics: m,
              subtitle: form.readOnly ? null : _summary(fields),
            ),
            Padding(
              padding: EdgeInsets.symmetric(vertical: m.isPhone ? 14 : 18),
              child: const Divider(height: 1, color: AppColors.border),
            ),
            FormFieldGrid(
              maxColumns: m.fieldColumns,
              minColumnWidth: m.minColumnWidth,
              rowGap: m.fieldGap,
              columnGap: m.columnGap,
              items: [
                for (final field in fields)
                  FormGridItem(
                    _buildField(m, form, field),
                    key: ValueKey((field, _resetGeneration)),
                    fullWidth: field.isRadio ||
                        field.isFile ||
                        field.isCheckbox ||
                        field.input.field == 'productDetails',
                  ),
              ],
            ),
          ],
        ),
      );

  Widget _panel(FormMetrics m, Widget child) => Container(
        padding: EdgeInsets.all(m.panelPadding),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(m.panelRadius),
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: 0.07),
              blurRadius: 16,
              offset: const Offset(0, 5),
            )
          ],
        ),
        child: child,
      );

  Widget _buildField(
      FormMetrics m, ModuleRecordForm form, ModuleFormField field) {
    final input = field.input;
    final editable = !_saving && !form.readOnly;
    // `editable: false`: shown with its value, not editable.
    final enabled = editable && !field.readOnly;
    final decoration =
        m.decoration(hint: input.placeholder, helper: field.helperText);
    String? validate(String? value) {
      // A read-only value cannot be corrected by the user.
      if (field.readOnly) return null;
      final text = value?.trim() ?? '';
      // mandatory, minSize / maxSize, allowValues, pattern, maxValueField.
      final error = validateFormText(
        field,
        text,
        sibling: (name) => _draft[name],
        labelOf: (name) =>
            form.fields
                .where((other) => other.input.field == name)
                .firstOrNull
                ?.input
                .label ??
            name,
      );
      if (error != null || text.isEmpty) return error;
      if (field.isPercentage) {
        final percent = num.tryParse(text);
        if (percent == null ||
            percent <= 0 ||
            percent > 100 ||
            !RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(text)) {
          return 'Enter a percentage above 0 and up to 100 with up to 2 decimals.';
        }
      }
      return null;
    }

    // Every field is sent, empty ones included.
    void save(String? value) => _values[input.field] = value?.trim() ?? '';

    Widget shell(Widget child) => FormFieldShell(
          label: input.label,
          isRequired: field.isRequired,
          metrics: m,
          child: child,
        );

    final options = input.options;
    if (field.isCheckbox) {
      return FormField<bool>(
        initialValue: isChecked(_draft[input.field]),
        onSaved: (value) => _values[input.field] = value == true,
        builder: (state) => Material(
          color: AppColors.primarySoft,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: CheckboxListTile(
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: const EdgeInsets.symmetric(horizontal: 6),
            title: Text(input.label,
                style: TextStyle(
                  fontSize: m.labelSize + 0.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                )),
            subtitle: field.helperText == null ? null : Text(field.helperText!),
            value: state.value == true,
            onChanged: !enabled
                ? null
                : (value) {
                    state.didChange(value == true);
                    _changeValue(form, input.field, '${value == true}');
                  },
          ),
        ),
      );
    }
    if (field.isFile) {
      return shell(RecordFileField(
        field: field,
        metrics: m,
        enabled: enabled,
        onSaved: (files) => _values[input.field] = files,
      ));
    }
    if (input.searchOptions case final search?) {
      return shell(SearchableOptionField(
        key: ValueKey((input.field, _resetGeneration)),
        search: search,
        initialOptions: options ?? const {},
        initialValue: _draft[input.field],
        decoration: decoration,
        style: m.inputStyle,
        enabled: enabled,
        validator: validate,
        onSaved: save,
        onChanged: (value) => _changeValue(form, input.field, value),
      ));
    }
    if (input.loadOptions != null) {
      return shell(BlueprintDropdown(
        key: ValueKey((input.optionsKey(_draft), _resetGeneration)),
        field: input,
        values: _draft,
        decoration: decoration,
        style: m.inputStyle,
        emptyLabel: 'Select',
        enabled: enabled,
        onChanged: (value) => _changeValue(form, input.field, value),
        validator: validate,
        onSaved: save,
      ));
    }
    if (field.isRadio && options != null) {
      return shell(FormField<String>(
        initialValue: _draft[input.field],
        validator: validate,
        onSaved: save,
        builder: (state) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: m.isPhone ? 8 : 10,
              runSpacing: m.isPhone ? 8 : 10,
              children: [
                for (final option in options.entries)
                  ChoiceChip(
                    label: Text(option.value),
                    selected: state.value == option.key,
                    showCheckmark: false,
                    padding: EdgeInsets.symmetric(
                        horizontal: m.isPhone ? 8 : 12,
                        vertical: m.isPhone ? 6 : 8),
                    side: BorderSide(
                      color: state.value == option.key
                          ? AppColors.primary
                          : AppColors.border,
                    ),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                    labelStyle: TextStyle(
                      fontSize: m.isPhone ? 13.5 : 14.5,
                      color: state.value == option.key
                          ? AppColors.onPrimary
                          : AppColors.text,
                      fontWeight: FontWeight.w700,
                    ),
                    onSelected: !enabled
                        ? null
                        : (_) {
                            state.didChange(option.key);
                            _changeValue(form, input.field, option.key);
                          },
                  ),
              ],
            ),
            if (state.errorText case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 2),
                child: Text(error,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.error,
                      fontWeight: FontWeight.w600,
                    )),
              )
            else if (field.helperText case final helper?)
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 2),
                child: Text(helper,
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.primary)),
              ),
          ],
        ),
      ));
    }
    if (options == null) {
      final multiline = input.field == 'productDetails';
      return shell(TextFormField(
        initialValue: _draft[input.field],
        enabled: editable,
        readOnly: field.readOnly,
        // maxSize limits typing too (no counter).
        inputFormatters: [
          if (field.maxLength case final max? when max > 0)
            LengthLimitingTextInputFormatter(max),
        ],
        style: m.inputStyle,
        keyboardType: field.isPercentage
            ? const TextInputType.numberWithOptions(decimal: true)
            : multiline
                ? TextInputType.multiline
                : null,
        textInputAction:
            multiline ? TextInputAction.newline : TextInputAction.next,
        minLines: multiline ? (m.isPhone ? 3 : 4) : 1,
        maxLines: multiline ? 8 : 1,
        decoration: decoration,
        validator: validate,
        onSaved: save,
        onChanged: (value) => _changeValue(form, input.field, value),
      ));
    }
    return shell(DropdownButtonFormField<String>(
      isExpanded: true,
      initialValue: _draft[input.field] ?? '',
      decoration: decoration,
      style: m.inputStyle,
      borderRadius: BorderRadius.circular(12),
      items: [
        const DropdownMenuItem(value: '', child: Text('Select')),
        for (final option in options.entries)
          DropdownMenuItem(
              value: option.key,
              child: Text(option.value, overflow: TextOverflow.ellipsis)),
      ],
      onChanged:
          enabled ? (value) => _changeValue(form, input.field, value) : null,
      validator: validate,
      onSaved: save,
    ));
  }
}

/// One thin track with a short blue bar gliding left and right, and a
/// caption below.
class _LineLoader extends StatefulWidget {
  const _LineLoader({required this.label});

  final String label;

  @override
  State<_LineLoader> createState() => _LineLoaderState();
}

class _LineLoaderState extends State<_LineLoader>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);
  late final _position =
      CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RepaintBoundary(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: SizedBox(
                height: 3,
                child: ColoredBox(
                  color: AppColors.primaryTint,
                  child: AnimatedBuilder(
                    animation: _position,
                    builder: (context, child) => Align(
                      alignment: Alignment(_position.value * 2 - 1, 0),
                      child: child,
                    ),
                    child: const FractionallySizedBox(
                      widthFactor: 0.3,
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.all(Radius.circular(2)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.label,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );
}
