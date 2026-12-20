import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import 'theme.dart';

/// Pick photos and videos to send (newest first). Returns the chosen assets.
class PickerScreen extends StatefulWidget {
  const PickerScreen({super.key});
  @override
  State<PickerScreen> createState() => _PickerScreenState();
}

class _PickerScreenState extends State<PickerScreen> {
  static const _page = 120;
  AssetPathEntity? _all;
  final List<AssetEntity> _assets = [];
  final Set<String> _picked = {};
  int _count = 0;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final paths = await PhotoManager.getAssetPathList(onlyAll: true, type: RequestType.common);
    if (paths.isEmpty) return;
    _all = paths.first;
    _count = await _all!.assetCountAsync;
    await _more();
  }

  Future<void> _more() async {
    if (_loading || _all == null || _assets.length >= _count) return;
    _loading = true;
    final page = await _all!.getAssetListPaged(page: _assets.length ~/ _page, size: _page);
    if (mounted) setState(() => _assets.addAll(page));
    _loading = false;
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final allPicked = _assets.isNotEmpty && _picked.length == _assets.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(_picked.isEmpty ? 'Choose photos' : '${withCommas(_picked.length)} chosen',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          TextButton(
            onPressed: () => setState(() => allPicked ? _picked.clear() : _picked.addAll(_assets.map((a) => a.id))),
            child: Text(allPicked ? 'None' : 'All loaded'),
          ),
        ],
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.pixels > n.metrics.maxScrollExtent - 900) _more();
          return false;
        },
        child: GridView.builder(
          padding: const EdgeInsets.fromLTRB(3, 3, 3, 100),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 3, crossAxisSpacing: 3),
          itemCount: _assets.length,
          itemBuilder: (_, i) {
            final a = _assets[i];
            final on = _picked.contains(a.id);
            return GestureDetector(
              onTap: () => setState(() => on ? _picked.remove(a.id) : _picked.add(a.id)),
              child: Stack(fit: StackFit.expand, children: [
                _Thumb(a),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  decoration: BoxDecoration(
                    color: on ? Colors.black.withValues(alpha: 0.25) : Colors.transparent,
                    border: on ? Border.all(color: Palette.accent, width: 3) : null,
                  ),
                ),
                if (a.type == AssetType.video)
                  const Positioned(left: 4, bottom: 4, child: Icon(Icons.videocam_rounded, color: Colors.white, size: 18)),
                Positioned(
                  right: 5,
                  top: 5,
                  child: AnimatedScale(
                    scale: on ? 1 : 0.85,
                    duration: const Duration(milliseconds: 150),
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: on ? Palette.accent : Colors.black26,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: on ? const Icon(Icons.check, size: 14, color: Palette.onAccent) : null,
                    ),
                  ),
                ),
              ]),
            );
          },
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: AnimatedSlide(
        offset: _picked.isEmpty ? const Offset(0, 2) : Offset.zero,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutBack,
        child: FilledButton.icon(
          onPressed: _picked.isEmpty
              ? null
              : () => Navigator.of(context).pop(_assets.where((a) => _picked.contains(a.id)).toList()),
          icon: const Icon(Icons.send_rounded),
          label: Text('Send ${withCommas(_picked.length)} to PC'),
          style: FilledButton.styleFrom(elevation: 4, shadowColor: p.ink.withValues(alpha: 0.3)),
        ),
      ),
    );
  }
}

class _Thumb extends StatefulWidget {
  const _Thumb(this.asset);
  final AssetEntity asset;
  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    widget.asset.thumbnailDataWithSize(const ThumbnailSize.square(240)).then((b) {
      if (mounted) setState(() => _bytes = b);
    });
  }

  @override
  Widget build(BuildContext context) => _bytes == null
      ? ColoredBox(color: Palette.of(context).track)
      : Image.memory(_bytes!, fit: BoxFit.cover, gaplessPlayback: true);
}
