import 'package:flutter/material.dart';

import '../../app.dart';
import '../../data/models.dart';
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
  late final TextEditingController _name;
  final TextEditingController _clientId = TextEditingController();
  final TextEditingController _clientSecret = TextEditingController();

  DriveTokens? _tokens;
  String _email = '';
  late List<DriveFolderRef> _selectedFolders;

  bool _signingIn = false;
  bool _loadingFolders = false;
  bool _showCustomOAuth = !DriveClientCredentials.hasBuiltIn;
  String? _error;

  // Trạng thái trình duyệt thư mục Drive
  bool _sharedWithMe = false;
  final List<DriveFolderRef> _breadcrumb = [
    const DriveFolderRef(id: 'root', name: 'Drive của tôi'),
  ];
  List<DriveFolderRef> _currentFolders = [];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? 'Google Drive cá nhân');
    _email = e?.accountEmail ?? '';
    _selectedFolders = List<DriveFolderRef>.from(e?.driveFolders ?? const []);
    _init();
  }

  DriveClientCredentials get _effectiveCreds {
    final customId = _clientId.text.trim();
    if (customId.isNotEmpty) {
      return DriveClientCredentials(customId, _clientSecret.text.trim());
    }
    return DriveClientCredentials.builtIn;
  }

  Future<void> _init() async {
    final custom = await DriveClientCredentials.loadCustom();
    if (!mounted) return;
    if (custom != null) {
      _clientId.text = custom.clientId;
      _clientSecret.text = custom.clientSecret;
      setState(() => _showCustomOAuth = true);
    }

    if (widget.existing != null) {
      final tok = await DriveAuth.loadTokens(widget.existing!.id);
      if (tok != null && mounted) {
        setState(() => _tokens = tok);
        await _loadFolder('root');
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _clientId.dispose();
    _clientSecret.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final creds = _effectiveCreds;
    if (!creds.isValid) {
      setState(() {
        _showCustomOAuth = true;
        _error = 'Vui lòng nhập OAuth Client ID trước khi đăng nhập.';
      });
      return;
    }
    setState(() {
      _signingIn = true;
      _error = null;
    });
    try {
      if (_showCustomOAuth) {
        await DriveClientCredentials.save(_clientId.text, _clientSecret.text);
      } else {
        await DriveClientCredentials.clearCustom();
      }
      final auth = DriveAuth(creds);
      final tokens = await auth.signIn();
      final email = await DriveAuth.fetchEmail(tokens.accessToken);
      if (!mounted) return;
      setState(() {
        _tokens = tokens;
        _email = email;
        if (email.isNotEmpty && _name.text == 'Google Drive cá nhân') {
          _name.text = 'Drive ($email)';
        }
      });
      await _loadFolder('root');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  Future<void> _loadFolder(String folderId, {bool? shared}) async {
    if (_tokens == null) return;
    setState(() {
      _loadingFolders = true;
      _error = null;
      if (shared != null) _sharedWithMe = shared;
    });
    try {
      final creds = _effectiveCreds;
      final dummy = SourceConfig(
        id: widget.existing?.id ?? 'tmp',
        type: SourceType.gdrive,
        name: _name.text,
      );
      final src = GDriveSource(dummy, DriveAuth(creds), _tokens!);
      try {
        final raw = await src.listRaw(
          folderId,
          foldersOnly: true,
          sharedWithMe: _sharedWithMe && folderId == 'shared',
        );
        if (!mounted) return;
        setState(() {
          _currentFolders = [
            for (final f in raw)
              DriveFolderRef(
                id: f['id'] as String,
                name: f['name'] as String,
              ),
          ];
        });
      } finally {
        await src.dispose();
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loadingFolders = false);
    }
  }

  void _toggleSelected(DriveFolderRef folder) {
    setState(() {
      final idx = _selectedFolders.indexWhere((f) => f.id == folder.id);
      if (idx >= 0) {
        _selectedFolders.removeAt(idx);
      } else {
        _selectedFolders.add(folder);
      }
    });
  }

  Future<void> _save() async {
    if (_tokens == null) {
      setState(() => _error = 'Hãy đăng nhập Google trước khi lưu.');
      return;
    }
    if (_selectedFolders.isEmpty) {
      setState(() => _error = 'Hãy chọn ít nhất 1 thư mục nhạc trên Google Drive.');
      return;
    }
    if (_showCustomOAuth) {
      await DriveClientCredentials.save(_clientId.text, _clientSecret.text);
    } else {
      await DriveClientCredentials.clearCustom();
    }
    final cfg = SourceConfig(
      id: widget.existing?.id ?? SourceManager.newId(),
      type: SourceType.gdrive,
      name: _name.text.trim().isEmpty ? 'Google Drive' : _name.text.trim(),
      driveFolders: _selectedFolders,
      accountEmail: _email,
      enabled: widget.existing?.enabled ?? true,
      lastScan: widget.existing?.lastScan,
    );
    await AppScope.of(context).sources.addOrUpdateDrive(cfg, _tokens);
    if (mounted) Navigator.pop(context, cfg);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.existing == null
          ? 'Thêm Google Drive cá nhân'
          : 'Sửa Google Drive cá nhân'),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Tên hiển thị',
                  hintText: 'Google Drive cá nhân',
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: _signingIn ? null : _signIn,
                    icon: _signingIn
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.login_rounded),
                    label: Text(_tokens == null
                        ? 'Đăng nhập Google'
                        : 'Đăng nhập lại'),
                  ),
                  const SizedBox(width: 12),
                  if (_tokens != null)
                    Expanded(
                      child: Text(
                        _email.isNotEmpty ? 'Đã đăng nhập: $_email' : 'Đã kết nối',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.green.shade300,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
              if (!_showCustomOAuth) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _showCustomOAuth = true),
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: const Text('Tuỳ chỉnh OAuth Client (nâng cao)'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      textStyle: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 12),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  initiallyExpanded: _tokens == null || _clientId.text.isNotEmpty,
                  title: const Text('Cấu hình OAuth Client (Google Cloud)',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  subtitle: Text(
                    _clientId.text.isEmpty
                        ? 'Cần nhập Client ID loại "Desktop app"'
                        : 'Đang dùng Client ID tuỳ chỉnh',
                    style:
                        TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                  ),
                  children: [
                    TextField(
                      controller: _clientId,
                      decoration: const InputDecoration(
                        labelText: 'OAuth Client ID *',
                        hintText: 'xxxx.apps.googleusercontent.com',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _clientSecret,
                      decoration: const InputDecoration(
                        labelText: 'Client Secret (nếu Google cấp)',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Cách lấy cho tài khoản cá nhân: Vào console.cloud.google.com -> Tạo Project -> Bật "Google Drive API" -> OAuth consent screen (External, thêm Gmail của bạn vào Test users) -> Credentials -> Create OAuth client ID (chọn Desktop app).',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                    if (DriveClientCredentials.hasBuiltIn) ...[
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () {
                            _clientId.clear();
                            _clientSecret.clear();
                            setState(() => _showCustomOAuth = false);
                          },
                          child: const Text('Dùng cấu hình mặc định'),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                  ],
                ),
              ],

              if (_tokens != null) ...[
                const Divider(height: 24),
                Row(
                  children: [
                    const Text('Chọn thư mục chứa nhạc',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    const Spacer(),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                            value: false, label: Text('Drive của tôi')),
                        ButtonSegment(
                            value: true, label: Text('Được chia sẻ')),
                      ],
                      selected: {_sharedWithMe},
                      onSelectionChanged: (s) {
                        final shared = s.first;
                        _breadcrumb
                          ..clear()
                          ..add(shared
                              ? const DriveFolderRef(
                                  id: 'shared', name: 'Được chia sẻ')
                              : const DriveFolderRef(
                                  id: 'root', name: 'Drive của tôi'));
                        _loadFolder(_breadcrumb.first.id, shared: shared);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < _breadcrumb.length; i++) ...[
                        if (i > 0)
                          const Icon(Icons.chevron_right_rounded, size: 18),
                        ActionChip(
                          label: Text(_breadcrumb[i].name),
                          onPressed: () {
                            _breadcrumb.removeRange(i + 1, _breadcrumb.length);
                            _loadFolder(_breadcrumb.last.id);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  height: 210,
                  decoration: BoxDecoration(
                    border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.3)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: _loadingFolders
                      ? const Center(child: CircularProgressIndicator())
                      : _currentFolders.isEmpty
                          ? const Center(
                              child: Text('Không có thư mục con nào'))
                          : ListView.builder(
                              itemCount: _currentFolders.length,
                              itemBuilder: (_, i) {
                                final f = _currentFolders[i];
                                final picked = _selectedFolders
                                    .any((e) => e.id == f.id);
                                return ListTile(
                                  dense: true,
                                  leading: Checkbox(
                                    value: picked,
                                    onChanged: (_) => _toggleSelected(f),
                                  ),
                                  title: Text(f.name),
                                  trailing: IconButton(
                                    tooltip: 'Mở thư mục con',
                                    icon: const Icon(
                                        Icons.chevron_right_rounded),
                                    onPressed: () {
                                      _breadcrumb.add(f);
                                      _loadFolder(f.id);
                                    },
                                  ),
                                  onTap: () => _toggleSelected(f),
                                );
                              },
                            ),
                ),
                if (_selectedFolders.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final f in _selectedFolders)
                        InputChip(
                          label: Text(f.name),
                          onDeleted: () => _toggleSelected(f),
                        ),
                    ],
                  ),
                ],
              ],

              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!,
                    style: TextStyle(color: scheme.error, fontSize: 12.5)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Huỷ'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('Lưu'),
        ),
      ],
    );
  }
}
