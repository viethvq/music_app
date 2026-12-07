import 'package:flutter/material.dart';

import '../../app.dart';
import '../../data/models.dart';
import '../../services/secure_store.dart';
import '../../sources/smb_source.dart';
import '../../sources/source_manager.dart';

class SmbSourceDialog extends StatefulWidget {
  const SmbSourceDialog({super.key, this.existing});
  final SourceConfig? existing;

  @override
  State<SmbSourceDialog> createState() => _SmbSourceDialogState();
}

class _SmbSourceDialogState extends State<SmbSourceDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _share;
  late final TextEditingController _root;
  late final TextEditingController _user;
  late final TextEditingController _pass;
  late final TextEditingController _domain;

  late SmbVersionPref _versionPref;
  late bool _requireEncryption;
  bool _obscurePass = true;
  bool _busy = false;
  String? _statusMsg;
  bool _statusOk = false;
  List<String> _discoveredShares = [];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? 'NAS Nhạc');
    _host = TextEditingController(text: e?.host ?? '');
    _port = TextEditingController(text: '${e?.port ?? 445}');
    _share = TextEditingController(text: e?.share ?? '');
    _root = TextEditingController(text: e?.rootPath ?? '');
    _user = TextEditingController(text: e?.username ?? '');
    _pass = TextEditingController();
    _domain = TextEditingController(text: e?.domain ?? '');
    _versionPref = e?.versionPref ?? SmbVersionPref.auto;
    _requireEncryption = e?.requireEncryption ?? false;

    if (e != null) {
      SecureStore.instance
          .read(SecureStore.smbPasswordKey(e.id))
          .then((pw) {
        if (pw != null && mounted) _pass.text = pw;
      });
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _host.dispose();
    _port.dispose();
    _share.dispose();
    _root.dispose();
    _user.dispose();
    _pass.dispose();
    _domain.dispose();
    super.dispose();
  }

  bool get _looksLikePublicDomain {
    final h = _host.text.trim().toLowerCase();
    if (h.isEmpty || h.endsWith('.local')) return false;
    final isIpv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(h);
    if (isIpv4 || h.contains(':')) return false;
    return h.contains('.');
  }

  SourceConfig _buildConfig() {
    final port = int.tryParse(_port.text.trim()) ?? 445;
    return SourceConfig(
      id: widget.existing?.id ?? SourceManager.newId(),
      type: SourceType.smb,
      name: _name.text.trim().isEmpty ? _host.text.trim() : _name.text.trim(),
      host: _host.text.trim(),
      port: port.clamp(1, 65535),
      share: _share.text.trim(),
      rootPath: _root.text.trim().replaceAll('\\', '/'),
      username: _user.text.trim(),
      domain: _domain.text.trim(),
      requireEncryption: _requireEncryption,
      versionPref: _versionPref,
      enabled: widget.existing?.enabled ?? true,
      lastScan: widget.existing?.lastScan,
    );
  }

  Future<void> _fetchShares() async {
    if (_host.text.trim().isEmpty) {
      setState(() {
        _statusOk = false;
        _statusMsg = 'Nhập địa chỉ IP hoặc domain NAS trước khi tải danh sách share.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      final shares = await SmbSource.listShares(_buildConfig(), _pass.text);
      if (!mounted) return;
      setState(() {
        _discoveredShares = shares;
        if (shares.isNotEmpty && _share.text.trim().isEmpty) {
          _share.text = shares.first;
        }
        _statusOk = true;
        _statusMsg = shares.isEmpty
            ? 'Kết nối được NAS nhưng không thấy thư mục chia sẻ nào.'
            : 'Tìm thấy ${shares.length} share: ${shares.join(', ')}';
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

  Future<void> _test() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      final count = await SmbSource.testConnection(_buildConfig(), _pass.text);
      if (!mounted) return;
      setState(() {
        _statusOk = true;
        _statusMsg = 'Kết nối SMB2/3 thành công! Thấy $count mục trong thư mục gốc.';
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
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final cfg = _buildConfig();
      await AppScope.of(context).sources.addOrUpdateSmb(cfg, _pass.text);
      if (mounted) Navigator.pop(context, cfg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.existing == null
          ? 'Thêm nguồn NAS (SMB2/3)'
          : 'Sửa nguồn NAS (SMB2/3)'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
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
                    hintText: 'Ví dụ: NAS Nhà, Synology...',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        controller: _host,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Domain hoặc IP NAS *',
                          hintText: 'abc.name.vn hoặc 192.168.1.10',
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Bắt buộc nhập host/domain'
                            : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _port,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Cổng',
                          hintText: '445',
                        ),
                        validator: (v) {
                          final p = int.tryParse((v ?? '').trim());
                          if (p == null || p < 1 || p > 65535) {
                            return '1-65535';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                if (_looksLikePublicDomain) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.public_rounded,
                            size: 18, color: scheme.primary),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Đang dùng domain public qua Internet: hãy đảm bảo router đã port-forward cổng trên về cổng 445 của NAS và nên bật "Mã hoá SMB3" bên dưới để bảo mật.',
                            style: TextStyle(fontSize: 12.5, height: 1.35),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _share,
                        decoration: const InputDecoration(
                          labelText: 'Tên thư mục chia sẻ (Share) *',
                          hintText: 'Ví dụ: Music',
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Nhập tên share'
                            : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _fetchShares,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Tải Share'),
                      ),
                    ),
                  ],
                ),
                if (_discoveredShares.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final s in _discoveredShares)
                        ActionChip(
                          label: Text(s),
                          onPressed: () => setState(() => _share.text = s),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _root,
                  decoration: const InputDecoration(
                    labelText: 'Thư mục con (tuỳ chọn)',
                    hintText: 'Ví dụ: Lossless/NhacViet',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _user,
                        decoration: const InputDecoration(
                          labelText: 'Tài khoản NAS',
                          hintText: 'Để trống nếu khách',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _pass,
                        obscureText: _obscurePass,
                        decoration: InputDecoration(
                          labelText: 'Mật khẩu',
                          suffixIcon: IconButton(
                            icon: Icon(_obscurePass
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined),
                            onPressed: () =>
                                setState(() => _obscurePass = !_obscurePass),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _domain,
                  decoration: const InputDecoration(
                    labelText: 'Workgroup / Domain nội bộ (tuỳ chọn)',
                    hintText: 'WORKGROUP',
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Phiên bản giao thức (chỉ hỗ trợ SMB2 trở lên)',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                SegmentedButton<SmbVersionPref>(
                  segments: const [
                    ButtonSegment(
                        value: SmbVersionPref.auto, label: Text('SMB2/3')),
                    ButtonSegment(
                        value: SmbVersionPref.smb3Only, label: Text('Chỉ SMB3')),
                    ButtonSegment(
                        value: SmbVersionPref.smb2Only, label: Text('Chỉ SMB2')),
                  ],
                  selected: {_versionPref},
                  onSelectionChanged: (s) => setState(() {
                    _versionPref = s.first;
                    if (_versionPref == SmbVersionPref.smb2Only) {
                      _requireEncryption = false;
                    }
                  }),
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Bắt buộc mã hoá SMB3'),
                  subtitle: const Text(
                      'Chỉ bật khi NAS/Windows Share đã bật mã hoá (mặc định Windows share thường là tắt)'),
                  value: _requireEncryption,
                  onChanged: _versionPref == SmbVersionPref.smb2Only
                      ? null
                      : (v) => setState(() => _requireEncryption = v),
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
                color: _statusOk ? Colors.green.shade300 : scheme.error,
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
