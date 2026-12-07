import 'package:flutter/material.dart';

import '../../app.dart';
import '../../data/models.dart';
import '../../services/secure_store.dart';
import '../../sources/gdrive_auth.dart';
import '../../sources/gdrive_source.dart';
import '../../sources/source_manager.dart';

class GDriveSourceDialog extends StatefulWidget {
  const GDriveSourceDialog({super.key, this.existing});
  final SourceConfig? existing;

  @override
  State<GDriveSourceDialog> createState() => _GDriveSourceDialogState();
}

class _GDriveSourceDialogState extends State<GDriveSourceDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _folderInput;
  final TextEditingController _apiKey = TextEditingController();

  bool _hideKey = true;
  bool _busy = false;
  bool _statusOk = false;
  String? _statusMsg;

  static const _defaultName = 'Kho nhạc Google Drive';
  bool get _hasBuiltInKey => BuiltInPublicDrive.defaultApiKey.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? _defaultName);
    _folderInput = TextEditingController(
      text: (e != null && e.driveFolders.isNotEmpty)
          ? e.driveFolders.first.id
          : '',
    );
    if (e != null) {
      SecureStore.instance.read(SecureStore.driveApiKey(e.id)).then((v) {
        if (mounted && v != null && v.isNotEmpty) _apiKey.text = v;
      });
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _folderInput.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  String get _effectiveApiKey {
    final custom = _apiKey.text.trim();
    return custom.isNotEmpty ? custom : BuiltInPublicDrive.defaultApiKey;
  }

  Future<void> _test() async {
    if (!_form.currentState!.validate()) return;
    final folderId = GDriveSource.extractFolderId(_folderInput.text);
    final key = _effectiveApiKey;
    if (folderId.isEmpty) {
      setState(() {
        _statusOk = false;
        _statusMsg = 'Link hoặc Folder ID Google Drive không hợp lệ.';
      });
      return;
    }
    if (key.isEmpty) {
      setState(() {
        _statusOk = false;
        _statusMsg = 'Vui lòng nhập Google API Key.';
      });
      return;
    }

    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      final res = await GDriveSource.testPublicFolder(folderId, key);
      if (!mounted) return;
      if (_name.text.trim().isEmpty || _name.text.trim() == _defaultName) {
        _name.text = res.folderName;
      }
      setState(() {
        _statusOk = true;
        _statusMsg =
            'Kết nối thành công: "${res.folderName}" (${res.itemCount} mục ở thư mục gốc)';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusOk = false;
        _statusMsg = e.toString();
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final folderId = GDriveSource.extractFolderId(_folderInput.text);
    final key = _effectiveApiKey;
    if (folderId.isEmpty) {
      setState(() {
        _statusOk = false;
        _statusMsg = 'Link hoặc Folder ID Google Drive không hợp lệ.';
      });
      return;
    }
    if (key.isEmpty) {
      setState(() {
        _statusOk = false;
        _statusMsg = 'Vui lòng nhập Google API Key.';
      });
      return;
    }

    final displayName =
        _name.text.trim().isEmpty ? _defaultName : _name.text.trim();
    final cfg = SourceConfig(
      id: widget.existing?.id ?? SourceManager.newId(),
      type: SourceType.gdrive,
      name: displayName,
      driveFolders: [DriveFolderRef(id: folderId, name: displayName)],
      drivePublicApi: true,
      enabled: widget.existing?.enabled ?? true,
      lastScan: widget.existing?.lastScan,
    );
    await AppScope.of(context).sources.addOrUpdatePublicDrive(cfg, _apiKey.text);
    if (mounted) Navigator.pop(context, cfg);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.existing == null
          ? 'Thêm kho Google Drive'
          : 'Sửa kho Google Drive'),
      content: SizedBox(
        width: 500,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextFormField(
                        controller: _name,
                        decoration: const InputDecoration(
                          labelText: 'Tên hiển thị',
                          hintText: _defaultName,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _folderInput,
                        decoration: const InputDecoration(
                          labelText: 'Link hoặc Folder ID Google Drive *',
                          hintText:
                              'https://drive.google.com/drive/folders/...',
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'Nhập link hoặc Folder ID';
                          }
                          if (GDriveSource.extractFolderId(v).isEmpty) {
                            return 'Link hoặc Folder ID không hợp lệ';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _apiKey,
                        obscureText: _hideKey,
                        decoration: InputDecoration(
                          labelText: _hasBuiltInKey
                              ? 'Google API Key (tuỳ chọn)'
                              : 'Google API Key *',
                          helperText: _hasBuiltInKey
                              ? 'Để trống để dùng API Key mặc định của app, hoặc nhập API Key riêng'
                              : 'API Key đã bật Google Drive API',
                          helperMaxLines: 2,
                          suffixIcon: IconButton(
                            onPressed: () => setState(() => _hideKey = !_hideKey),
                            icon: Icon(_hideKey
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined),
                          ),
                        ),
                        validator: (v) {
                          if (!_hasBuiltInKey &&
                              (v == null || v.trim().isEmpty)) {
                            return 'Nhập Google API Key';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: scheme.primary.withValues(alpha: 0.25)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.info_outline_rounded,
                                size: 18, color: scheme.primary),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Thư mục Google Drive cần bật chia sẻ "Bất kỳ ai có đường liên kết -> Người xem". Không cần đăng nhập tài khoản Google.',
                                style: TextStyle(fontSize: 12.5, height: 1.35),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_statusMsg != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (_statusOk ? Colors.green : scheme.error)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    _statusMsg!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color:
                          _statusOk ? Colors.green.shade300 : scheme.error,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Huỷ'),
        ),
        OutlinedButton(
          onPressed: _busy ? null : _test,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Kiểm tra'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Lưu'),
        ),
      ],
    );
  }
}
